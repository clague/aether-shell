#!/usr/bin/env python3
"""Live voice typing backend for Aether.

Captures the default microphone at 16 kHz, detects speech segments, sends them
to a local whisper.cpp server and types the result into the focused Wayland
window with wtype. Spoken punctuation, newlines, sentence capitalization and
undo commands are supported. Silero VAD is used when sherpa-onnx and its model
are present; otherwise a small RMS segmenter keeps the feature usable.
"""

import io
import json
import math
import os
import queue
import re
import signal
import subprocess
import sys
import tempfile
import threading
import time
import urllib.request
import wave
from collections import deque
from pathlib import Path

VOICE_ENV_PYTHON = os.environ.get("AETHER_VOICE_PYTHON") or os.path.expanduser(
    "~/.local/share/aether/voice-env/bin/python"
)
if (
    os.path.exists(VOICE_ENV_PYTHON)
    and os.access(VOICE_ENV_PYTHON, os.X_OK)
    and sys.executable != VOICE_ENV_PYTHON
):
    os.execv(VOICE_ENV_PYTHON, [VOICE_ENV_PYTHON] + sys.argv)

try:
    import numpy as np
except ImportError:
    np = None

try:
    import sherpa_onnx
except ImportError:
    sherpa_onnx = None

if hasattr(sys.stdout, "reconfigure"):
    sys.stdout.reconfigure(line_buffering=True)

SERVER_BASE = os.environ.get("AETHER_VOICE_SERVER", "http://127.0.0.1:8089").rstrip("/")
SERVER_URL = f"{SERVER_BASE}/inference"
HEALTH_URL = f"{SERVER_BASE}/health"


def _runtime_dir() -> Path:
    xdg = os.environ.get("XDG_RUNTIME_DIR")
    if xdg and Path(xdg).is_dir():
        return Path(xdg)
    return Path(tempfile.gettempdir())


PID_FILE = _runtime_dir() / f"aether-voice-{os.getuid()}.pid"


def _vad_model_path() -> Path | None:
    candidates = []
    override = os.environ.get("AETHER_VOICE_VAD_MODEL")
    if override:
        candidates.append(Path(override).expanduser())
    data_home = Path(os.environ.get("XDG_DATA_HOME") or (Path.home() / ".local/share"))
    candidates.extend(
        [
            data_home / "aether" / "models" / "silero_vad.onnx",
            data_home / "caelestia" / "models" / "silero_vad.onnx",
        ]
    )
    for path in candidates:
        if path.is_file():
            return path
    return None


TERMINAL_CLASSES = {
    "kitty",
    "foot",
    "alacritty",
    "ghostty",
    "wezterm",
    "xterm",
    "org.wezfurlong.wezterm",
    "com.mitchellh.ghostty",
}

CHAT_AND_BROWSER_CLASSES = {
    "firefox",
    "google-chrome",
    "chromium",
    "brave-browser",
    "vivaldi-stable",
    "zen",
    "discord",
    "slack",
    "telegram-desktop",
    "webcord",
    "vesktop",
}

UNDO_COMMANDS = {
    "delete that",
    "undo that",
    "scratch that",
    "clear that",
    "cancel that",
}

# Process state
is_running = True
is_paused = False
is_cancelled = False


def fail(message: str) -> None:
    print(f"ERROR:{message}", flush=True)


def warn(message: str) -> None:
    print(f"WARN:{message}", flush=True)


def check_whisper_server() -> bool:
    try:
        req = urllib.request.Request(HEALTH_URL, method="GET")
        with urllib.request.urlopen(req, timeout=0.8) as resp:
            return resp.status == 200
    except Exception:
        return False


def get_wtype_path() -> str | None:
    local_bin = Path.home() / ".local/bin/wtype"
    if local_bin.exists() and os.access(local_bin, os.X_OK):
        return str(local_bin)
    for directory in os.environ.get("PATH", "").split(os.pathsep):
        candidate = Path(directory) / "wtype"
        if candidate.exists() and os.access(candidate, os.X_OK):
            return str(candidate)
    return None


def get_active_window_class() -> str:
    try:
        out = subprocess.check_output(
            ["hyprctl", "activewindow", "-j"], text=True, timeout=0.4
        )
        data = json.loads(out)
        return data.get("class", "").lower()
    except Exception:
        return ""


def execute_undo() -> None:
    win_class = get_active_window_class()
    is_terminal = win_class in TERMINAL_CLASSES
    wtype_bin = get_wtype_path()
    if not wtype_bin:
        return
    if is_terminal:
        subprocess.run(
            [wtype_bin, "-M", "ctrl", "-s", "10", "-k", "u", "-s", "10", "-m", "ctrl"]
        )
    else:
        subprocess.run(
            [wtype_bin, "-M", "ctrl", "-s", "10", "-k", "z", "-s", "10", "-m", "ctrl"]
        )


def type_text_chunk(text: str) -> None:
    if not text:
        return
    wtype_bin = get_wtype_path()
    if not wtype_bin:
        return

    win_class = get_active_window_class()
    is_chat_or_browser = win_class in CHAT_AND_BROWSER_CLASSES or win_class.startswith(
        "ffpwa-"
    )

    lines = text.split("\n")
    cmd = [wtype_bin]
    for i, line in enumerate(lines):
        if line:
            cmd.extend(["-d", "1", "--", line])
        if i < len(lines) - 1:
            if is_chat_or_browser:
                cmd.extend(["-M", "shift", "-k", "Return", "-m", "shift"])
            else:
                cmd.extend(["-k", "Return"])

    try:
        subprocess.run(cmd, timeout=3.0)
    except Exception:
        pass


def format_speech_text(raw: str) -> tuple[str, bool]:
    text = raw.strip()
    if not text:
        return "", False

    normalized = re.sub(r"[^\w\s]", "", text.lower()).strip()
    if normalized in UNDO_COMMANDS:
        return "Undo", True

    text = re.sub(r"\b(new paragraph)\b", "\n\n", text, flags=re.IGNORECASE)
    text = re.sub(r"\b(new line)\b", "\n", text, flags=re.IGNORECASE)
    text = re.sub(r"\b(question mark)\b", "?", text, flags=re.IGNORECASE)
    text = re.sub(r"\b(exclamation (point|mark))\b", "!", text, flags=re.IGNORECASE)
    text = re.sub(r"\b(period|full stop)\b", ".", text, flags=re.IGNORECASE)
    text = re.sub(r"\b(comma)\b", ",", text, flags=re.IGNORECASE)
    text = re.sub(r"\b(colon)\b", ":", text, flags=re.IGNORECASE)
    text = re.sub(r"\b(semicolon)\b", ";", text, flags=re.IGNORECASE)
    text = re.sub(r"\b(hyphen|dash)\b", "-", text, flags=re.IGNORECASE)
    text = re.sub(r"\b(open quote)\b", '"', text, flags=re.IGNORECASE)
    text = re.sub(r"\b(close quote)\b", '"', text, flags=re.IGNORECASE)
    text = re.sub(r"\b(open paren|open parenthesis)\b", "(", text, flags=re.IGNORECASE)
    text = re.sub(
        r"\b(close paren|close parenthesis)\b", ")", text, flags=re.IGNORECASE
    )

    text = re.sub(r"\s+([,.:;?!])", r"\1", text)
    text = re.sub(r"([,.:;?!])([A-Za-z0-9])", r"\1 \2", text)
    text = re.sub(r"[ \t]*\n[ \t]*", "\n", text)
    text = re.sub(
        r"(^|[\.\?!]\s+|\n+)([a-z])", lambda m: m.group(1) + m.group(2).upper(), text
    )
    return text.strip(), False


def is_noise_or_blank(text: str) -> bool:
    stripped = text.strip()
    if not stripped:
        return True
    if (
        (stripped.startswith("[") and stripped.endswith("]"))
        or (stripped.startswith("(") and stripped.endswith(")"))
        or (stripped.startswith("*") and stripped.endswith("*"))
    ):
        return True

    cleaned = re.sub(r"[♪♫\*\#\_\~]+", "", stripped).strip()
    if not cleaned:
        return True

    normalized = re.sub(r"[^\w\s]", "", cleaned.lower()).strip()
    if not normalized:
        return True

    hallucinations = {
        "the",
        "a",
        "i",
        "you",
        "so",
        "bam",
        "bye",
        "okay",
        "thank you",
        "thanks for watching",
        "subtitles by",
        "transcription by",
        "amara.org",
        "rock and healthy",
        "thank you very much",
        "thank you for watching",
        "i love you",
        "love you",
    }
    return normalized in hallucinations


def samples_to_wav_bytes(samples: np.ndarray) -> bytes:
    pcm_data = (np.clip(samples, -1.0, 1.0) * 32767.0).astype(np.int16).tobytes()
    buf = io.BytesIO()
    with wave.open(buf, "wb") as wav:
        wav.setnchannels(1)
        wav.setsampwidth(2)
        wav.setframerate(16000)
        wav.writeframes(pcm_data)
    return buf.getvalue()


def query_whisper(wav_bytes: bytes) -> str:
    try:
        boundary = "----AetherVoiceTypeBoundary"
        body = (
            (
                f"--{boundary}\r\n"
                f'Content-Disposition: form-data; name="file"; filename="audio.wav"\r\n'
                f"Content-Type: audio/wav\r\n\r\n"
            ).encode("utf-8")
            + wav_bytes
            + (
                f"\r\n--{boundary}\r\n"
                f'Content-Disposition: form-data; name="language"\r\n\r\n'
                f"en\r\n"
                f"--{boundary}\r\n"
                f'Content-Disposition: form-data; name="response_format"\r\n\r\n'
                f"json\r\n"
                f"--{boundary}--\r\n"
            ).encode("utf-8")
        )

        req = urllib.request.Request(
            SERVER_URL,
            data=body,
            headers={"Content-Type": f"multipart/form-data; boundary={boundary}"},
            method="POST",
        )
        with urllib.request.urlopen(req, timeout=4.0) as resp:
            data = json.loads(resp.read().decode("utf-8"))
            return data.get("text", "").strip()
    except Exception:
        return ""


class AudioMeter:
    """Four-band envelope follower for the voice waveform bars."""

    def __init__(self):
        self.noise_floor = 180.0
        self.levels = [0.0, 0.0, 0.0, 0.0]
        self.last_time = time.monotonic()
        self.attack = [0.030, 0.045, 0.060, 0.040]
        self.release = [0.140, 0.180, 0.160, 0.120]
        self.bar_mod = [0.85, 1.25, 1.10, 0.75]

    def process(
        self, samples_f32: np.ndarray, is_speech: bool = False
    ) -> tuple[list[float], float]:
        if len(samples_f32) == 0:
            return [0.0, 0.0, 0.0, 0.0], 0.0

        samples_16 = samples_f32 * 32768.0
        rms = float(np.sqrt(np.mean(samples_16 * samples_16)))
        now = time.monotonic()
        dt = max(0.005, min(now - self.last_time, 0.1))
        self.last_time = now

        if rms < self.noise_floor:
            self.noise_floor = self.noise_floor * 0.90 + rms * 0.10
        else:
            self.noise_floor = self.noise_floor * 0.995 + rms * 0.005

        if is_speech:
            speech_thresh = max(self.noise_floor * 1.20, 200.0)
            diff = max(0.0, rms - speech_thresh)
            norm = min(1.0, max(0.08, (diff / 1100.0) ** 0.75))
        else:
            norm = 0.0

        for i in range(4):
            target = min(1.0, max(0.0, norm * self.bar_mod[i]))
            if target > self.levels[i]:
                coeff = 1.0 - math.exp(-dt / self.attack[i])
            else:
                coeff = 1.0 - math.exp(-dt / self.release[i])
            self.levels[i] += (target - self.levels[i]) * coeff
            if self.levels[i] < 0.015:
                self.levels[i] = 0.0

        return self.levels, rms


class EnergySegment:
    def __init__(self, samples: np.ndarray):
        self.samples = samples


class EnergyVad:
    """Small RMS VAD fallback with the subset of the sherpa-onnx API we use."""

    sample_rate = 16000
    min_speech_samples = int(0.20 * sample_rate)
    min_silence_samples = int(0.32 * sample_rate)
    max_speech_samples = int(2.40 * sample_rate)

    def __init__(self):
        self._segments: deque[EnergySegment] = deque()
        self._buffer: list[np.ndarray] = []
        self._buffer_len = 0
        self._speech = False
        self._silence_len = 0
        self._noise_floor = 180.0

    def _buffered(self) -> np.ndarray:
        return (
            np.concatenate(self._buffer)
            if self._buffer
            else np.zeros(0, dtype=np.float32)
        )

    def _emit(self) -> None:
        if self._buffer_len >= self.min_speech_samples:
            self._segments.append(EnergySegment(self._buffered()))
        self._buffer = []
        self._buffer_len = 0
        self._silence_len = 0

    def accept_waveform(self, samples: np.ndarray) -> None:
        if len(samples) == 0:
            return
        samples_16 = samples * 32768.0
        rms = float(np.sqrt(np.mean(samples_16 * samples_16)))
        threshold = max(self._noise_floor * 1.25, 200.0)
        active = rms >= threshold

        if active:
            self._speech = True
            self._silence_len = 0
            self._noise_floor = self._noise_floor * 0.995 + rms * 0.005
            self._buffer.append(samples.copy())
            self._buffer_len += len(samples)
            if self._buffer_len >= self.max_speech_samples:
                self._emit()
        else:
            self._noise_floor = self._noise_floor * 0.90 + rms * 0.10
            if self._speech:
                self._silence_len += len(samples)
                if self._silence_len >= self.min_silence_samples:
                    self._emit()
                    self._speech = False

    def is_speech_detected(self) -> bool:
        return self._speech

    def empty(self) -> bool:
        return not self._segments

    @property
    def front(self) -> EnergySegment:
        return self._segments[0]

    def pop(self) -> None:
        self._segments.popleft()

    def flush(self) -> None:
        if self._buffer_len > 0:
            self._emit()
        self._speech = False


def create_vad():
    model_path = _vad_model_path()
    if sherpa_onnx is not None and model_path is not None:
        try:
            vad_config = sherpa_onnx.VadModelConfig()
            vad_config.silero_vad.model = str(model_path)
            vad_config.silero_vad.threshold = 0.50
            vad_config.silero_vad.min_speech_duration = 0.20
            vad_config.silero_vad.min_silence_duration = 0.32
            vad_config.silero_vad.max_speech_duration = 2.40
            vad_config.sample_rate = 16000
            return sherpa_onnx.VoiceActivityDetector(
                vad_config, buffer_size_in_seconds=12
            ), "silero"
        except Exception as exc:
            warn(f"Silero VAD failed to initialise ({exc}); using energy VAD")
    elif sherpa_onnx is None:
        warn("sherpa-onnx is not installed; using energy VAD")
    elif model_path is None:
        warn("silero_vad.onnx not found; using energy VAD")
    return EnergyVad(), "energy"


def handle_sigint(sig, frame) -> None:
    global is_running
    is_running = False


def handle_sigusr1(sig, frame) -> None:
    global is_paused
    is_paused = True


def handle_sigusr2(sig, frame) -> None:
    global is_paused
    is_paused = False


def handle_sigterm(sig, frame) -> None:
    global is_running, is_cancelled
    is_cancelled = True
    is_running = False


AUDIO_COMMANDS = [
    [
        "pw-record",
        "--raw",
        "--rate",
        "16000",
        "--channels",
        "1",
        "--format",
        "s16",
        "-",
    ],
    [
        "parec",
        "--raw",
        "--rate=16000",
        "--channels=1",
        "--format=s16le",
        "--latency-msec=20",
    ],
    ["arecord", "-r", "16000", "-c", "1", "-f", "S16_LE", "-t", "raw"],
]


def start_audio_capture() -> subprocess.Popen:
    last_error = None
    for command in AUDIO_COMMANDS:
        try:
            return subprocess.Popen(
                command, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL
            )
        except Exception as exc:
            last_error = exc
    raise RuntimeError(f"no microphone capture tool available ({last_error})")


def _read_pid() -> int | None:
    try:
        pid = int(PID_FILE.read_text(encoding="utf-8").strip())
    except Exception:
        return None
    return pid if pid > 1 else None


def _is_our_process(pid: int) -> bool:
    try:
        cmdline = (
            Path(f"/proc/{pid}/cmdline")
            .read_bytes()
            .replace(b"\0", b" ")
            .decode("utf-8", "replace")
        )
        return "voice-type.py" in cmdline
    except Exception:
        return False


def run_recorder() -> int:
    global is_running, is_paused, is_cancelled

    if np is None:
        fail("python3-numpy is required for voice typing")
        return 1
    if get_wtype_path() is None:
        fail("wtype is required to type into the focused window")
        return 1
    if not check_whisper_server():
        fail(f"Whisper server is not reachable at {SERVER_BASE}")
        return 1

    existing = _read_pid()
    if existing and _is_our_process(existing):
        try:
            os.kill(existing, signal.SIGTERM)
        except Exception:
            pass
    PID_FILE.unlink(missing_ok=True)
    try:
        PID_FILE.write_text(str(os.getpid()), encoding="utf-8")
    except OSError as exc:
        fail(f"could not write voice PID file: {exc}")
        return 1

    signal.signal(signal.SIGINT, handle_sigint)
    signal.signal(signal.SIGUSR1, handle_sigusr1)
    signal.signal(signal.SIGUSR2, handle_sigusr2)
    signal.signal(signal.SIGTERM, handle_sigterm)

    try:
        vad, _vad_name = create_vad()
        proc = start_audio_capture()
    except Exception as exc:
        PID_FILE.unlink(missing_ok=True)
        fail(str(exc))
        return 1

    chunk_samples = 320  # 20 ms at 16 kHz
    chunk_bytes = chunk_samples * 2
    transcribe_queue: queue.Queue = queue.Queue()

    def transcribe_worker() -> None:
        while True:
            try:
                wav_bytes = transcribe_queue.get(timeout=0.2)
            except queue.Empty:
                if not is_running:
                    break
                continue

            if wav_bytes is None:
                transcribe_queue.task_done()
                break

            try:
                raw_text = query_whisper(wav_bytes)
                if raw_text and not is_noise_or_blank(raw_text):
                    cleaned, is_undo = format_speech_text(raw_text)
                    if is_undo:
                        execute_undo()
                        print("COMMIT_UNDO:Undo", flush=True)
                    else:
                        type_text_chunk(cleaned + " ")
                        print(f"COMMIT_TEXT:{cleaned}", flush=True)
            except Exception:
                pass
            finally:
                transcribe_queue.task_done()

    transcribe_thread = threading.Thread(target=transcribe_worker, daemon=True)
    transcribe_thread.start()

    meter = AudioMeter()
    last_meter_emit = time.monotonic()
    last_speech_time = time.time()
    has_spoken_anything = False
    is_currently_speaking = False
    print("RECORDING", flush=True)

    try:
        while is_running:
            try:
                raw = proc.stdout.read(chunk_bytes) if proc.stdout else None
            except Exception:
                raw = None

            if not raw or len(raw) < chunk_bytes:
                if not is_running:
                    break
                time.sleep(0.3)
                try:
                    proc.terminate()
                    proc.wait(timeout=0.3)
                except Exception:
                    pass
                try:
                    proc = start_audio_capture()
                except Exception as exc:
                    fail(str(exc))
                    break
                continue

            if is_paused:
                now = time.monotonic()
                if now - last_meter_emit >= 0.05:
                    try:
                        print("LEVELS:0.00,0.00,0.00,0.00", flush=True)
                    except BrokenPipeError:
                        break
                    last_meter_emit = now
                time.sleep(0.02)
                continue

            samples_f32 = (
                np.frombuffer(raw, dtype=np.int16).astype(np.float32) / 32768.0
            )
            vad.accept_waveform(samples_f32)
            speech_active = vad.is_speech_detected()

            if speech_active:
                if not is_currently_speaking:
                    is_currently_speaking = True
                    has_spoken_anything = True
                    last_speech_time = time.time()
                    print("PARTIAL:Listening…", flush=True)

            levels, _rms = meter.process(samples_f32, speech_active)
            now = time.monotonic()
            if now - last_meter_emit >= 0.028:
                level_str = (
                    f"{levels[0]:.2f},{levels[1]:.2f},{levels[2]:.2f},{levels[3]:.2f}"
                )
                try:
                    print(f"LEVELS:{level_str}", flush=True)
                except BrokenPipeError:
                    break
                last_meter_emit = now

            while not vad.empty():
                segment = vad.front
                segment_samples = np.array(segment.samples, dtype=np.float32)
                vad.pop()
                is_currently_speaking = False
                last_speech_time = time.time()
                if len(segment_samples) >= 4000:
                    transcribe_queue.put(samples_to_wav_bytes(segment_samples))

            if (
                has_spoken_anything
                and not is_paused
                and not is_currently_speaking
                and (time.time() - last_speech_time >= 8.0)
            ):
                print("AUTO_PAUSE", flush=True)
                is_paused = True
    finally:
        is_running = False
        if proc:
            try:
                proc.terminate()
                proc.wait(timeout=0.3)
            except Exception:
                try:
                    proc.kill()
                except Exception:
                    pass

        if not is_cancelled:
            try:
                vad.flush()
                while not vad.empty():
                    segment = vad.front
                    segment_samples = np.array(segment.samples, dtype=np.float32)
                    vad.pop()
                    if len(segment_samples) >= 4000:
                        transcribe_queue.put(samples_to_wav_bytes(segment_samples))
            except Exception:
                pass

        transcribe_queue.put(None)
        try:
            transcribe_thread.join(timeout=4.0)
        except Exception:
            pass

        PID_FILE.unlink(missing_ok=True)
        print("TEXT:", flush=True)
    return 0


def signal_session(sig_number: int) -> None:
    pid = _read_pid()
    if not pid or not _is_our_process(pid):
        return
    try:
        os.kill(pid, sig_number)
    except Exception:
        pass


def self_test() -> int:
    checks = [
        (
            "punctuation",
            format_speech_text("hello comma world period")[0],
            "Hello, world.",
        ),
        (
            "newline",
            format_speech_text("first line new line second line")[0],
            "First line\nSecond line",
        ),
        ("undo", format_speech_text("undo that")[1], True),
        ("blank noise", is_noise_or_blank(" [music] "), True),
        ("normal speech", is_noise_or_blank("hello there"), False),
    ]
    failed = False
    for name, got, want in checks:
        if got != want:
            print(
                f"voice-type self-test: {name} got {got!r}, want {want!r}",
                file=sys.stderr,
            )
            failed = True

    if np is not None:
        vad = EnergyVad()
        speech = np.ones(1600, dtype=np.float32) * 0.1
        silence = np.zeros(1600, dtype=np.float32)
        for _ in range(4):
            vad.accept_waveform(speech)
        if not vad.is_speech_detected():
            print(
                "voice-type self-test: energy VAD did not detect speech",
                file=sys.stderr,
            )
            failed = True
        for _ in range(8):
            vad.accept_waveform(silence)
        if vad.empty():
            print(
                "voice-type self-test: energy VAD did not emit a segment",
                file=sys.stderr,
            )
            failed = True

    print("voice-type self-test: FAIL" if failed else "voice-type self-test: PASS")
    return 1 if failed else 0


if __name__ == "__main__":
    if len(sys.argv) > 1 and sys.argv[1].lower() == "--self-test":
        sys.exit(self_test())

    command = sys.argv[1].lower() if len(sys.argv) > 1 else "start"
    if command == "pause":
        signal_session(signal.SIGUSR1)
        print("PAUSED", flush=True)
    elif command == "resume":
        signal_session(signal.SIGUSR2)
        print("RESUMED", flush=True)
    elif command in ("finish", "stop"):
        signal_session(signal.SIGINT)
    elif command == "cancel":
        signal_session(signal.SIGTERM)
    else:
        sys.exit(run_recorder())

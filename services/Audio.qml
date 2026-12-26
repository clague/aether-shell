pragma Singleton

import QtQuick
import QtMultimedia
import Quickshell
import Quickshell.Bluetooth
import Quickshell.Io
import Quickshell.Services.Pipewire
import Aether
import Aether.Config
import Aether.I18n
import Aether.Services
import qs.utils

Singleton {
    id: root

    property string previousSinkName: ""
    property string previousSourceName: ""

    property list<PwNode> sinks: []
    property list<PwNode> sources: []
    property list<PwNode> streams: []

    readonly property PwNode sink: Pipewire.defaultAudioSink
    readonly property PwNode source: Pipewire.defaultAudioSource

    readonly property bool muted: !!sink?.audio?.muted
    readonly property real volume: sink?.audio?.volume ?? 0

    readonly property bool sourceMuted: !!source?.audio?.muted
    readonly property real sourceVolume: source?.audio?.volume ?? 0

    readonly property alias cava: cava
    readonly property alias beatTracker: beatTracker

    // --- Routing & Combined Output ---
    property var streamTargets: ({})

    property bool combinedSinkEnabled: false
    property var combinedSinkMembers: []
    property var sinkVolumeTrims: ({})
    property bool _autoSelectCombined: false
    property var _trimsRestored: ({})
    readonly property string combinedModuleName: "aether_combined"
    readonly property PwNode combinedSinkNode: sinks.find(s => s && s.name === combinedModuleName) ?? null
    readonly property bool isCombinedSinkActive: combinedSinkNode !== null
    property bool routingStateLoaded: false
    property var audioQueue: []

    signal routingChanged

    function runAudioCommand(args: list<string>, done: var): void {
        audioQueue = audioQueue.concat([
            {
                "args": args,
                "done": done || null
            }
        ]);
        if (!audioCmdProc.running)
            nextAudioCommand();
    }

    function nextAudioCommand(): void {
        if (audioCmdProc.running || audioQueue.length === 0)
            return;
        const item = audioQueue[0];
        audioQueue = audioQueue.slice(1);
        audioCmdProc.pendingDone = item.done;
        audioCmdProc.output = "";
        audioCmdProc.command = ["sh", "-c", 'exec "$@"', "sh"].concat(item.args);
        audioCmdProc.running = true;
    }

    function getStreamTargetId(stream: PwNode): int {
        if (!stream)
            return -1;
        return streamTargets[stream.id] ?? -1;
    }

    function setStreamTarget(stream: PwNode, targetSink: PwNode): void {
        if (!stream)
            return;

        const streamId = stream.id;
        const targetId = targetSink ? targetSink.id : -1;
        const targetName = targetSink ? targetSink.name : (sink ? sink.name : "");
        const props = stream.properties || {};
        const serial = props["object.serial"] || "";

        const newTargets = Object.assign({}, streamTargets);
        if (targetId === -1 || (sink && targetId === sink.id)) {
            delete newTargets[streamId];
        } else {
            newTargets[streamId] = targetId;
        }
        streamTargets = newTargets;
        routingChanged();

        if (targetId === -1) {
            runAudioCommand(["pw-metadata", "-n", "default", String(streamId), "-d", "target.node"], null);
            runAudioCommand(["pw-metadata", "-n", "default", String(streamId), "-d", "target.object"], null);
        } else {
            runAudioCommand(["pw-metadata", "-n", "default", String(streamId), "target.node", String(targetId)], null);
            runAudioCommand(["pw-metadata", "-n", "default", String(streamId), "target.object", String(targetId)], null);
        }
        if (serial && targetName)
            runAudioCommand(["pactl", "move-sink-input", String(serial), String(targetName)], null);
    }

    function toggleCombinedSinkMember(sinkName: string): void {
        const members = [...combinedSinkMembers];
        const idx = members.indexOf(sinkName);
        if (idx >= 0) {
            members.splice(idx, 1);
        } else {
            members.push(sinkName);
        }
        combinedSinkMembers = members;
        saveRoutingState();
        rebuildCombinedSink();
    }

    function setCombinedSinkEnabled(enable: bool): void {
        combinedSinkEnabled = enable;
        saveRoutingState();
        rebuildCombinedSink();
    }

    function setSinkTrimVolume(node: PwNode, vol: real): void {
        if (node?.ready && node?.audio) {
            node.audio.muted = false;
            node.audio.volume = Math.max(0, Math.min(GlobalConfig.services.maxVolume, vol));
            const newTrims = Object.assign({}, sinkVolumeTrims);
            newTrims[node.name] = vol;
            sinkVolumeTrims = newTrims;
            saveRoutingState();
        }
    }

    function saveRoutingState(): void {
        if (!routingStateLoaded)
            return;
        const data = {
            combinedEnabled: combinedSinkEnabled,
            combinedSinkMembers: combinedSinkMembers,
            sinkVolumeTrims: sinkVolumeTrims
        };
        routingStorage.setText(JSON.stringify(data, null, 2));
    }

    function unloadCombinedModules(then: var): void {
        runAudioCommand(["pactl", "list", "short", "modules"], output => {
            const ids = output.split("\n").map(line => line.trim().split(/\s+/)).filter(parts => parts.length >= 2 && parts[1] === "module-combine-sink" && /^\d+$/.test(parts[0])).map(parts => parts[0]);
            if (ids.length === 0) {
                if (then)
                    then();
                return;
            }
            let remaining = ids.length;
            for (const id of ids) {
                runAudioCommand(["pactl", "unload-module", id], () => {
                    remaining--;
                    if (remaining === 0 && then)
                        then();
                });
            }
        });
    }

    function applySavedSinkTrims(): void {
        if (!combinedSinkEnabled || !routingStateLoaded)
            return;
        for (const s of sinks) {
            if (!s?.ready || !s?.audio || s.name === combinedModuleName)
                continue;
            if (!combinedSinkMembers.includes(s.name))
                continue;
            if (_trimsRestored[s.name])
                continue;
            const saved = sinkVolumeTrims[s.name];
            if (typeof saved === "number" && !isNaN(saved)) {
                s.audio.volume = Math.max(0, Math.min(GlobalConfig.services.maxVolume, saved));
            }
            _trimsRestored[s.name] = true;
        }
    }

    function rebuildCombinedSink(): void {
        if (!combinedSinkEnabled) {
            _autoSelectCombined = false;
            unloadCombinedModules(null);
            return;
        }

        const activeMembers = [];
        for (const s of sinks) {
            if (s && s.name !== combinedModuleName && combinedSinkMembers.includes(s.name)) {
                activeMembers.push(s.name);
            }
        }

        if (activeMembers.length >= 2) {
            applySavedSinkTrims();
            const slavesStr = activeMembers.join(",");
            _autoSelectCombined = false;
            unloadCombinedModules(() => {
                _autoSelectCombined = true;
                runAudioCommand(["pactl", "load-module", "module-combine-sink", `sink_name=${combinedModuleName}`, `slaves=${slavesStr}`, "sink_properties=device.description=Combined Output"], null);
            });
        } else {
            _autoSelectCombined = false;
            unloadCombinedModules(null);
        }
    }

    function setVolume(newVolume: real): void {
        if (sink?.ready && sink?.audio) {
            sink.audio.muted = false;
            sink.audio.volume = Math.max(0, Math.min(GlobalConfig.services.maxVolume, newVolume));
        }
    }

    function incrementVolume(amount: real): void {
        setVolume(volume + (amount || GlobalConfig.services.audioIncrement));
    }

    function decrementVolume(amount: real): void {
        setVolume(volume - (amount || GlobalConfig.services.audioIncrement));
    }

    function setSourceVolume(newVolume: real): void {
        if (source?.ready && source?.audio) {
            source.audio.muted = false;
            source.audio.volume = Math.max(0, Math.min(GlobalConfig.services.maxVolume, newVolume));
        }
    }

    function incrementSourceVolume(amount: real): void {
        setSourceVolume(sourceVolume + (amount || GlobalConfig.services.audioIncrement));
    }

    function decrementSourceVolume(amount: real): void {
        setSourceVolume(sourceVolume - (amount || GlobalConfig.services.audioIncrement));
    }

    function setAudioSink(newSink: PwNode): void {
        Pipewire.preferredDefaultAudioSink = newSink;
    }

    function setAudioSource(newSource: PwNode): void {
        Pipewire.preferredDefaultAudioSource = newSource;
    }

    function cycleNextAudioOutput(): void {
        if (sinks.length === 0)
            return;

        const currentIndex = sinks.findIndex(s => s === sink);
        const nextIndex = (currentIndex + 1) % sinks.length;
        setAudioSink(sinks[nextIndex]);
    }

    function setStreamVolume(stream: PwNode, newVolume: real): void {
        if (stream?.ready && stream?.audio) {
            stream.audio.muted = false;
            stream.audio.volume = Math.max(0, Math.min(GlobalConfig.services.maxVolume, newVolume));
        }
    }

    function setStreamMuted(stream: PwNode, muted: bool): void {
        if (stream?.ready && stream?.audio) {
            stream.audio.muted = muted;
        }
    }

    function getStreamVolume(stream: PwNode): real {
        return stream?.audio?.volume ?? 0;
    }

    function getStreamMuted(stream: PwNode): bool {
        return !!stream?.audio?.muted;
    }

    function getStreamName(stream: PwNode): string {
        if (!stream)
            return Tr.trCtx("Unknown", "unknown audio stream");

        const props = stream.properties || {};
        const appName = props["application.name"] || stream.name || "";
        const mediaTitle = props["media.name"] || props["media.title"] || stream.description || "";

        const genericTitles = ["AudioStream", "Playback", "System Sounds", "ALSA Playback", appName];
        const isGeneric = !mediaTitle || genericTitles.some(t => mediaTitle.toLowerCase().trim() === t.toLowerCase().trim());

        if (!isGeneric && mediaTitle !== "") {
            if (appName !== "" && mediaTitle.toLowerCase().includes(appName.toLowerCase()))
                return mediaTitle;
            if (["Chromium", "Firefox", "Google Chrome", "Brave", "Edge", "Opera", "Vivaldi", "Zen Browser"].some(b => appName.toLowerCase().includes(b.toLowerCase())))
                return mediaTitle;
            if (appName !== "")
                return `${appName}: ${mediaTitle}`;
            return mediaTitle;
        }

        return appName || stream.description || stream.name || Tr.trCtx("Unknown application", "unknown application audio stream");
    }

    function getStreamIcon(stream: PwNode): string {
        if (!stream)
            return "";

        const props = stream.properties || {};
        const iconName = props["application.icon-name"] || props["media.icon-name"] || "";
        if (iconName) {
            const path = Quickshell.iconPath(iconName, "");
            if (path)
                return path;
        }

        const appName = props["application.name"] || props["application.process.binary"] || stream.name || "";
        if (appName) {
            const icon = DesktopEntries.heuristicLookup(appName)?.icon;
            if (icon) {
                const path = Quickshell.iconPath(icon, "");
                if (path)
                    return path;
            }
        }

        return "";
    }

    function isValidOutputSink(node: PwNode): bool {
        if (!node || !node.isSink)
            return false;

        // If it's our combined sink, it is always valid when present
        if (node.name === root.combinedModuleName)
            return true;

        // Always retain the currently active default audio sink
        if (node.id === Pipewire.defaultAudioSink?.id)
            return true;

        const desc = (node.description || "").toLowerCase();
        const name = (node.name || "").toLowerCase();
        const props = node.properties || {};
        const profDesc = (props["device.profile.description"] || "").toLowerCase();

        // Explicit unplugged / disconnected check
        if (desc.includes("unplugged") || desc.includes("disconnected") || profDesc.includes("unplugged") || profDesc.includes("disconnected"))
            return false;

        // Bluetooth device verification: must be paired/bonded and connected
        const isBluetooth = props["device.api"] === "bluez5" || props["device.bus"] === "bluetooth" || name.startsWith("bluez_output.") || desc.includes("bluetooth");
        if (isBluetooth) {
            const btDevices = Bluetooth.devices?.values ?? [];
            const match = btDevices.find(d => {
                if (!d)
                    return false;
                const dAddr = (d.address || "").toLowerCase().replace(/:/g, "_");
                const dName = (d.name || "").toLowerCase();
                return (dAddr !== "" && name.includes(dAddr)) || (dName !== "" && desc.includes(dName));
            });
            if (!match || (!match.paired && !match.bonded) || !match.connected)
                return false;
        }

        // Non-existing / unbound HDMI outputs filtering
        const isHdmi = desc.includes("hdmi") || desc.includes("displayport") || name.includes("hdmi") || profDesc.includes("hdmi");
        if (isHdmi) {
            const nick = (props["node.nick"] || "").trim();
            const isGenericName = /^hdmi(\s*\/\s*displayport)?\s*[0-9]+$/i.test(desc.trim()) || /^built-in audio digital stereo \(hdmi\)$/i.test(desc.trim()) || /^hdmi\s+[0-9]+$/i.test(desc.trim()) || /^displayport\s+[0-9]+$/i.test(desc.trim()) || /^hdmi\s*\/\s*dp,\s*pcm=[0-9]+$/i.test(desc.trim());
            // If it has a generic unassigned HDMI hardware name and no custom EDID monitor nick, treat as non-existing
            if (isGenericName && (nick === "" || nick.toLowerCase().includes("hdmi") || nick.toLowerCase().includes("displayport")))
                return false;
        }

        return true;
    }

    function refreshNodes(): void {
        const newSinks = [];
        const newSources = [];
        const newStreams = [];

        for (const node of Pipewire.nodes.values) {
            if (!node.isStream) {
                if (node.isSink && root.isValidOutputSink(node))
                    newSinks.push(node);
                else if (node.audio && !node.isSink)
                    newSources.push(node);
            } else if (node.audio) {
                newStreams.push(node);
            }
        }

        root.sinks = newSinks;
        root.sources = newSources;
        root.streams = newStreams;

        if (!metaProc.running)
            metaProc.exec(["pw-metadata", "-n", "default"]);

        if (root.combinedSinkEnabled && root.routingStateLoaded) {
            root.applySavedSinkTrims();
            const comb = newSinks.find(s => s && s.name === root.combinedModuleName);
            if (comb && root._autoSelectCombined) {
                root._autoSelectCombined = false;
                if (root.sink?.name !== root.combinedModuleName)
                    root.setAudioSink(comb);
            } else if (!comb && root._autoSelectCombined) {
                root.rebuildCombinedSink();
            }
        }
    }

    function playSound(name: string, setting: bool): void {
        if (!GlobalConfig.audio.sounds.enabled || !setting)
            return;
        if (!sounds.active)
            sounds.active = true;
        if (sounds.item)
            sounds.item.play(name);
    }

    function playNotification(): void {
        if (!GlobalConfig.audio.sounds.enabled)
            return;
        if (!sounds.active)
            sounds.active = true;
        if (sounds.item)
            sounds.item.play("notification");
    }

    function playCameraClick(): void {
        playSound("cameraClick", GlobalConfig.audio.sounds.cameraClick);
    }

    function playChargingStarted(): void {
        playSound("chargingStarted", GlobalConfig.audio.sounds.chargingStarted);
    }

    function playEffectTick(): void {
        playSound("effectTick", GlobalConfig.audio.sounds.effectTick);
    }

    function playLock(): void {
        playSound("lock", GlobalConfig.audio.sounds.lock);
    }

    function playUnlock(): void {
        playSound("unlock", GlobalConfig.audio.sounds.unlock);
    }

    function playLowBattery(): void {
        playSound("lowBattery", GlobalConfig.audio.sounds.lowBattery);
    }

    function playVideoRecord(): void {
        playSound("videoRecord", GlobalConfig.audio.sounds.screenRecord);
    }

    function playVideoStop(): void {
        playSound("videoStop", GlobalConfig.audio.sounds.screenRecord);
    }

    onSinkChanged: {
        root.refreshNodes();
        if (!sink?.ready)
            return;

        const newSinkName = sink.description || sink.name || Tr.trCtx("Unknown device", "unknown audio device");

        if (previousSinkName && previousSinkName !== newSinkName && GlobalConfig.utilities.toasts.audioOutputChanged)
            Toaster.toast(Tr.tr("Audio output changed"), Tr.tr("Now using: %1").arg(newSinkName), "volume_up");

        previousSinkName = newSinkName;
    }

    onSourceChanged: {
        if (!source?.ready)
            return;

        const newSourceName = source.description || source.name || Tr.trCtx("Unknown device", "unknown audio device");

        if (previousSourceName && previousSourceName !== newSourceName && GlobalConfig.utilities.toasts.audioInputChanged)
            Toaster.toast(Tr.tr("Audio input changed"), Tr.tr("Now using: %1").arg(newSourceName), "mic");

        previousSourceName = newSourceName;
    }

    // Populate immediately: Pipewire.nodes may already be filled by the time this
    // lazily-loaded singleton is created, so onValuesChanged would never fire.
    Component.onCompleted: {
        refreshNodes();
        previousSinkName = sink?.description || sink?.name || Tr.trCtx("Unknown device", "unknown audio device");
        previousSourceName = source?.description || source?.name || Tr.trCtx("Unknown device", "unknown audio device");
    }

    Connections {
        function onValuesChanged(): void {
            root.refreshNodes();
        }

        target: Pipewire.nodes
    }

    Connections {
        function onValuesChanged(): void {
            root.refreshNodes();
        }

        target: Bluetooth.devices
    }

    // Always track the current defaults so volume/mute bind even if the lists
    // momentarily lag behind the default node.
    PwObjectTracker {
        objects: [root.sink, root.source, ...root.sinks, ...root.sources, ...root.streams].filter(n => n)
    }

    CavaProvider {
        id: cava

        bars: GlobalConfig.services.visualiserBars
    }

    BeatTracker {
        id: beatTracker
    }

    IpcHandler {
        // Read-only, so the smoke gate can exercise this target without changing the
        // session's default output. cycleOutput is for keybinds, not verification.
        function status(): string {
            const sink = root.sink;
            return sink ? sink.description || sink.name || "" : "";
        }

        function cycleOutput(): void {
            root.cycleNextAudioOutput();
        }

        function toggleCombined(): void {
            root.setCombinedSinkEnabled(!root.combinedSinkEnabled);
        }

        target: "audio"
    }

    Process {
        id: audioCmdProc

        property var pendingDone: null
        property string output: ""

        stdout: StdioCollector {
            onStreamFinished: audioCmdProc.output = text
        }

        onExited: {
            const done = audioCmdProc.pendingDone;
            audioCmdProc.pendingDone = null;
            if (done)
                done(audioCmdProc.output);
            root.nextAudioCommand();
        }
    }

    Process {
        id: metaProc

        command: ["pw-metadata", "-n", "default"]
        stdout: StdioCollector {
            onStreamFinished: {
                const targets = {};
                const lines = text.split("\n");
                for (const line of lines) {
                    const match = line.match(/update:\s+id:(\d+)\s+key:'target\.(?:node|object)'\s+value:'(\d+)'/);
                    if (match) {
                        targets[parseInt(match[1])] = parseInt(match[2]);
                    }
                }
                root.streamTargets = targets;
                root.routingChanged();
            }
        }
    }

    FileView {
        id: routingStorage

        printErrors: false
        path: `${Paths.state}/audio_routing.json`
        onLoaded: {
            try {
                const content = text().trim();
                if (content.length > 0) {
                    const data = JSON.parse(content);
                    if (data) {
                        root.combinedSinkEnabled = !!data.combinedEnabled;
                        if (Array.isArray(data.combinedSinkMembers))
                            root.combinedSinkMembers = data.combinedSinkMembers;
                        if (data.sinkVolumeTrims && typeof data.sinkVolumeTrims === "object")
                            root.sinkVolumeTrims = data.sinkVolumeTrims;
                    }
                }
            } catch (e) {
                console.warn("Failed to parse audio routing JSON:", e);
            }
            root.routingStateLoaded = true;
            if (root.combinedSinkEnabled) {
                root.rebuildCombinedSink();
            }
        }
        onLoadFailed: err => {
            if (err === FileViewError.FileNotFound) {
                root.routingStateLoaded = true;
                Qt.callLater(() => routingStorage.setText(JSON.stringify({
                        combinedEnabled: false,
                        combinedSinkMembers: [],
                        sinkVolumeTrims: {}
                    }, null, 2)));
            }
        }
    }

    Loader {
        id: sounds

        active: false

        sourceComponent: Item {
            readonly property var soundMap: ({
                    cameraClick: sfxCameraClick,
                    chargingStarted: sfxChargingStarted,
                    effectTick: sfxEffectTick,
                    lock: sfxLock,
                    unlock: sfxUnlock,
                    lowBattery: sfxLowBattery,
                    videoRecord: sfxVideoRecord,
                    videoStop: sfxVideoStop,
                    notification: notificationSound
                })

            function play(name: string): void {
                const sfx = soundMap[name];
                if (sfx)
                    sfx.play();
            }

            SoundEffect {
                id: sfxCameraClick

                source: Qt.resolvedUrl("../assets/sounds/camera_click.wav")
                volume: GlobalConfig.audio.sounds.sfxVolume
            }

            SoundEffect {
                id: sfxChargingStarted

                source: Qt.resolvedUrl("../assets/sounds/ChargingStarted.wav")
                volume: GlobalConfig.audio.sounds.sfxVolume
            }

            SoundEffect {
                id: sfxEffectTick

                source: Qt.resolvedUrl("../assets/sounds/Effect_Tick.wav")
                volume: GlobalConfig.audio.sounds.sfxVolume
            }

            SoundEffect {
                id: sfxLock

                source: Qt.resolvedUrl("../assets/sounds/Lock.wav")
                volume: GlobalConfig.audio.sounds.sfxVolume
            }

            SoundEffect {
                id: sfxUnlock

                source: Qt.resolvedUrl("../assets/sounds/Unlock.wav")
                volume: GlobalConfig.audio.sounds.sfxVolume
            }

            SoundEffect {
                id: sfxLowBattery

                source: Qt.resolvedUrl("../assets/sounds/LowBattery.wav")
                volume: GlobalConfig.audio.sounds.sfxVolume
            }

            SoundEffect {
                id: sfxVideoRecord

                source: Qt.resolvedUrl("../assets/sounds/VideoRecord.wav")
                volume: GlobalConfig.audio.sounds.sfxVolume
            }

            SoundEffect {
                id: sfxVideoStop

                source: Qt.resolvedUrl("../assets/sounds/VideoStop.wav")
                volume: GlobalConfig.audio.sounds.sfxVolume
            }

            SoundEffect {
                id: notificationSound

                source: Qt.resolvedUrl("../assets/sounds/notifications/" + GlobalConfig.audio.sounds.notificationSound)
                volume: GlobalConfig.audio.sounds.notificationVolume
            }
        }
    }
}

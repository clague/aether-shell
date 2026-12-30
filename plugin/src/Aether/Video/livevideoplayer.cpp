#include "livevideoplayer.hpp"

#include <qvideosink.h>

namespace aether::shell::video {

namespace {

constexpr int k_easeDuration = 200;
constexpr qreal k_minRate = 0.1;

} // namespace

LiveVideoPlayer::LiveVideoPlayer(QObject* parent)
    : QObject(parent) {
    m_player.setLoops(QMediaPlayer::Infinite);
    QObject::connect(&m_player, &QMediaPlayer::mediaStatusChanged, this, &LiveVideoPlayer::onMediaStatusChanged);

    m_rateAnim.setDuration(k_easeDuration);
    QObject::connect(&m_rateAnim, &QVariantAnimation::valueChanged, this, [this](const QVariant& rate) {
        m_player.setPlaybackRate(rate.toReal());
    });
    QObject::connect(&m_rateAnim, &QVariantAnimation::finished, this, &LiveVideoPlayer::onEaseFinished);

    m_unloadTimer.setSingleShot(true);
    QObject::connect(&m_unloadTimer, &QTimer::timeout, this, [this] {
        m_position = m_player.position();
        unload();
    });
}

QUrl LiveVideoPlayer::source() const {
    return m_source;
}

void LiveVideoPlayer::setSource(const QUrl& source) {
    if (m_source == source)
        return;

    m_source = source;
    emit sourceChanged();

    ++m_generation;
    setVideoReady(false);
    m_position = 0;
    syncPlayer();
}

bool LiveVideoPlayer::playing() const {
    return m_playing;
}

void LiveVideoPlayer::setPlaying(bool playing) {
    if (m_playing == playing)
        return;

    m_playing = playing;
    emit playingChanged();
    syncPlayer();
}

int LiveVideoPlayer::unloadDelay() const {
    return m_unloadTimer.interval();
}

void LiveVideoPlayer::setUnloadDelay(int unloadDelay) {
    if (m_unloadTimer.interval() == unloadDelay)
        return;

    m_unloadTimer.setInterval(unloadDelay);
    emit unloadDelayChanged();
}

QObject* LiveVideoPlayer::videoOutput() const {
    return m_videoOutput;
}

void LiveVideoPlayer::setVideoOutput(QObject* videoOutput) {
    if (m_videoOutput == videoOutput)
        return;

    QObject::disconnect(m_sinkConn);
    m_videoOutput = videoOutput;
    emit videoOutputChanged();

    m_player.setVideoOutput(m_videoOutput);
    if (const auto* sink = m_player.videoSink())
        m_sinkConn = QObject::connect(
            sink, &QVideoSink::videoFrameChanged, this,
            [this](const QVideoFrame& frame) {
                if (!frame.isValid())
                    return;

                QMetaObject::invokeMethod(
                    this,
                    [this, frame, generation = m_generation.load()] {
                        if (generation == m_generation && !m_source.isEmpty())
                            onVideoFrame(frame);
                    },
                    Qt::QueuedConnection);
            },
            Qt::DirectConnection);
}

bool LiveVideoPlayer::hasPreview() const {
    return m_hasPreview;
}

void LiveVideoPlayer::setHasPreview(bool hasPreview) {
    if (m_hasPreview == hasPreview)
        return;

    m_hasPreview = hasPreview;
    emit hasPreviewChanged();
    syncPlayer();
}

bool LiveVideoPlayer::previewPending() const {
    return m_previewPending;
}

void LiveVideoPlayer::setPreviewPending(bool previewPending) {
    if (m_previewPending == previewPending)
        return;

    m_previewPending = previewPending;
    emit previewPendingChanged();
    syncPlayer();
}

bool LiveVideoPlayer::videoReady() const {
    return m_videoReady;
}

void LiveVideoPlayer::setVideoReady(bool videoReady) {
    if (m_videoReady == videoReady)
        return;

    m_videoReady = videoReady;
    emit videoReadyChanged();
}

void LiveVideoPlayer::onVideoFrame(const QVideoFrame& frame) {
    const auto held = m_rateAnim.state() == QAbstractAnimation::Running || m_unloadTimer.isActive();
    if (m_videoReady && (m_playing || held))
        return;

    setVideoReady(true);
    emit previewFrameCaptured(frame.toImage());

    if (!m_playing)
        unload();
}

void LiveVideoPlayer::onMediaStatusChanged(QMediaPlayer::MediaStatus status) {
    // Stopping also reports LoadedMedia, so only react to loads started here
    if (status != QMediaPlayer::LoadedMedia || !m_loading)
        return;

    m_loading = false;
    if (m_position > 0)
        m_player.setPosition(m_position);

    if (m_playing) {
        m_player.setPlaybackRate(k_minRate);
        m_player.play();
        easeTo(1);
    } else {
        m_player.pause();
    }
}

void LiveVideoPlayer::syncPlayer() {
    if (!m_player.source().isEmpty() && m_player.source() != m_source)
        unload();

    if (m_source.isEmpty())
        return;

    if (m_player.source() == m_source) {
        if (m_loading)
            return;

        if (m_playing) {
            m_unloadTimer.stop();
            m_player.play();
            easeTo(1);
        } else if (m_videoReady) {
            easeTo(k_minRate);
        }

        return;
    }

    if (m_playing || (!m_previewPending && !m_hasPreview)) {
        m_loading = true;
        m_player.setSource(m_source);
    }
}

void LiveVideoPlayer::easeTo(qreal rate) {
    if (qFuzzyCompare(m_rateAnim.endValue().toReal() + 1.0, rate + 1.0))
        return;

    m_rateAnim.stop();
    m_rateAnim.setStartValue(m_player.playbackRate());
    m_rateAnim.setEndValue(rate);
    m_rateAnim.start();
}

void LiveVideoPlayer::onEaseFinished() {
    if (m_playing)
        return;

    m_player.pause();
    m_unloadTimer.start();
}

void LiveVideoPlayer::unload() {
    if (m_player.source().isEmpty())
        return;

    m_rateAnim.stop();
    m_rateAnim.setEndValue({});
    m_unloadTimer.stop();
    ++m_generation;
    m_player.setSource({});
}

} // namespace aether::shell::video

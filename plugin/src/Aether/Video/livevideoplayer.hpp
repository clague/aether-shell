#pragma once

#include <qimage.h>
#include <qmediaplayer.h>
#include <qobject.h>
#include <qqmlintegration.h>
#include <qtimer.h>
#include <qurl.h>
#include <qvariantanimation.h>
#include <qvideoframe.h>

#include <atomic>

namespace aether::shell::video {

class LiveVideoPlayer : public QObject {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QUrl source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(bool playing READ playing WRITE setPlaying NOTIFY playingChanged)
    Q_PROPERTY(int unloadDelay READ unloadDelay WRITE setUnloadDelay NOTIFY unloadDelayChanged)
    Q_PROPERTY(QObject* videoOutput READ videoOutput WRITE setVideoOutput NOTIFY videoOutputChanged)
    Q_PROPERTY(bool hasPreview READ hasPreview WRITE setHasPreview NOTIFY hasPreviewChanged)
    Q_PROPERTY(bool previewPending READ previewPending WRITE setPreviewPending NOTIFY previewPendingChanged)
    Q_PROPERTY(bool videoReady READ videoReady NOTIFY videoReadyChanged)

public:
    explicit LiveVideoPlayer(QObject* parent = nullptr);

    [[nodiscard]] QUrl source() const;
    void setSource(const QUrl& source);

    [[nodiscard]] bool playing() const;
    void setPlaying(bool playing);

    [[nodiscard]] int unloadDelay() const;
    void setUnloadDelay(int unloadDelay);

    [[nodiscard]] QObject* videoOutput() const;
    void setVideoOutput(QObject* videoOutput);

    [[nodiscard]] bool hasPreview() const;
    void setHasPreview(bool hasPreview);

    [[nodiscard]] bool previewPending() const;
    void setPreviewPending(bool previewPending);

    [[nodiscard]] bool videoReady() const;

signals:
    void sourceChanged();
    void playingChanged();
    void unloadDelayChanged();
    void videoOutputChanged();
    void hasPreviewChanged();
    void previewPendingChanged();
    void videoReadyChanged();
    void previewFrameCaptured(const QImage& frame);

private:
    void setVideoReady(bool videoReady);
    void onVideoFrame(const QVideoFrame& frame);
    void onMediaStatusChanged(QMediaPlayer::MediaStatus status);
    void syncPlayer();
    void easeTo(qreal rate);
    void onEaseFinished();
    void unload();

    QUrl m_source;
    bool m_playing = false;
    bool m_hasPreview = false;
    bool m_previewPending = false;
    bool m_videoReady = false;
    QObject* m_videoOutput = nullptr;
    qint64 m_position = 0;
    bool m_loading = false;
    std::atomic<quint32> m_generation = 0;
    QMetaObject::Connection m_sinkConn;
    QMediaPlayer m_player;
    QVariantAnimation m_rateAnim;
    QTimer m_unloadTimer;
};

} // namespace aether::shell::video

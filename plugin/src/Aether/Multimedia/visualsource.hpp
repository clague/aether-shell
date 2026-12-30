#pragma once

#include <qimage.h>
#include <qobject.h>
#include <qpointer.h>
#include <qqmlintegration.h>
#include <qquickitem.h>
#include <qrect.h>
#include <qsize.h>
#include <qurl.h>

namespace aether::shell::multimedia {

class VisualSource : public QObject {
    Q_OBJECT
    QML_NAMED_ELEMENT(VisualSource)

    Q_PROPERTY(aether::shell::multimedia::VisualSource::Type type READ type NOTIFY typeChanged)
    Q_PROPERTY(bool videoReady READ videoReady NOTIFY videoReadyChanged)
    // The decode size for imagePath, in logical pixels for scalable sources and device pixels otherwise
    Q_PROPERTY(QSize sourceSize READ sourceSize NOTIFY sourceSizeChanged)
    // Where to draw the image or video in sizeSource, may overflow it so the texture maps 1:1 to device pixels
    Q_PROPERTY(QRectF imageRect READ imageRect NOTIFY imageRectChanged)
    // The path to the image (source or a cached file when type is Still), or preview if type is Live.
    // The preview is cleared when the video is ready.
    Q_PROPERTY(QUrl imagePath READ imagePath NOTIFY imagePathChanged)
    Q_PROPERTY(QUrl videoUrl READ videoUrl NOTIFY sourceChanged)
    Q_PROPERTY(bool hasPreview READ hasPreview NOTIFY previewStateChanged)
    Q_PROPERTY(bool previewPending READ previewPending NOTIFY previewStateChanged)
    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(bool playing READ playing WRITE setPlaying NOTIFY playingChanged)
    // How long a paused video stays loaded, in milliseconds
    Q_PROPERTY(int unloadDelay READ unloadDelay WRITE setUnloadDelay NOTIFY unloadDelayChanged)
    Q_PROPERTY(aether::shell::multimedia::VisualSource::FillMode fillMode READ fillMode WRITE setFillMode NOTIFY
            fillModeChanged)
    // A QML item to use for the size of the loaded media
    Q_PROPERTY(QQuickItem* sizeSource READ sizeSource WRITE setSizeSource NOTIFY sizeSourceChanged)

public:
    enum class Type : quint8 {
        Unknown,
        Still,
        Live,
    };
    Q_ENUM(Type)

    enum class FillMode : quint8 {
        Stretch = 0,
        PreserveAspectFit,
        PreserveAspectCrop,
    };
    Q_ENUM(FillMode)

    explicit VisualSource(QObject* parent = nullptr);

    [[nodiscard]] Type type() const;
    [[nodiscard]] bool videoReady() const;
    [[nodiscard]] QSize sourceSize() const;
    [[nodiscard]] QRectF imageRect() const;
    [[nodiscard]] QUrl imagePath() const;
    [[nodiscard]] QUrl videoUrl() const;
    [[nodiscard]] bool hasPreview() const;
    [[nodiscard]] bool previewPending() const;

    [[nodiscard]] QString source() const;
    void setSource(const QString& source);

    [[nodiscard]] bool playing() const;
    void setPlaying(bool playing);

    [[nodiscard]] int unloadDelay() const;
    void setUnloadDelay(int unloadDelay);

    [[nodiscard]] FillMode fillMode() const;
    void setFillMode(FillMode fillMode);

    [[nodiscard]] QQuickItem* sizeSource() const;
    void setSizeSource(QQuickItem* sizeSource);

    Q_INVOKABLE void handleVideoFrame(const QImage& frame);

    bool eventFilter(QObject* watched, QEvent* event) override;

signals:
    void typeChanged();
    void videoReadyChanged();
    void sourceSizeChanged();
    void imageRectChanged();
    void imagePathChanged();
    void previewStateChanged();
    void sourceChanged();
    void playingChanged();
    void unloadDelayChanged();
    void fillModeChanged();
    void sizeSourceChanged();

private:
    void setType(Type type);
    void setVideoReady(bool videoReady);
    void setSourceSize(const QSize& sourceSize);
    void updateImageRect();
    void setImagePath(const QUrl& imagePath);
    void refresh();
    void loadBucket(const QSize& bucket);
    void watchWindow(QQuickWindow* window);
    [[nodiscard]] QString localPath() const;
    [[nodiscard]] QUrl rawUrl() const;
    [[nodiscard]] Qt::AspectRatioMode aspectMode() const;

    Type m_type = Type::Unknown;
    bool m_videoReady = false;
    QSize m_sourceSize;
    QRectF m_imageRect;
    bool m_scalable = false;
    QUrl m_imagePath;
    QString m_source;
    bool m_playing = false;
    int m_unloadDelay = 0;
    FillMode m_fillMode = FillMode::PreserveAspectCrop;
    QQuickItem* m_sizeSource = nullptr;
    QString m_key;
    QSize m_bucket;
    QSize m_textureSize;
    QUrl m_preview;
    QPointer<QQuickWindow> m_window;
    QMetaObject::Connection m_windowConn;
};

} // namespace aether::shell::multimedia

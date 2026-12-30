#pragma once

#include <qcolor.h>
#include <qobject.h>
#include <qpointer.h>
#include <qqmlintegration.h>
#include <qstring.h>

#include <cstdint>

class QScreen;
struct wl_surface;
struct zwlr_layer_surface_v1;

namespace aether::shell {

// Renders a static wallpaper directly into a wl_shm buffer on WlrLayer.Background
// without creating an OpenGL context, QSGRenderThread, or EGL swapchain.
class ShmWallpaper : public QObject {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(QString screenName READ screenName WRITE setScreenName NOTIFY screenNameChanged)
    Q_PROPERTY(QString source READ source WRITE setSource NOTIFY sourceChanged)
    Q_PROPERTY(QColor fallbackColor READ fallbackColor WRITE setFallbackColor NOTIFY fallbackColorChanged)

public:
    explicit ShmWallpaper(QObject* parent = nullptr);
    ~ShmWallpaper() override;

    ShmWallpaper(const ShmWallpaper&) = delete;
    ShmWallpaper& operator=(const ShmWallpaper&) = delete;
    ShmWallpaper(ShmWallpaper&&) = delete;
    ShmWallpaper& operator=(ShmWallpaper&&) = delete;

    [[nodiscard]] bool active() const;
    void setActive(bool active);

    [[nodiscard]] QString screenName() const;
    void setScreenName(const QString& name);

    [[nodiscard]] QString source() const;
    void setSource(const QString& source);

    [[nodiscard]] QColor fallbackColor() const;
    void setFallbackColor(const QColor& color);

signals:
    void activeChanged();
    void screenNameChanged();
    void sourceChanged();
    void fallbackColorChanged();

private:
    void syncSurface();
    void destroySurface();
    void watchScreen(QScreen* screen);
    void handleConfigure(uint32_t serial, uint32_t width, uint32_t height);
    void handleClosed();
    void scheduleRender();

    bool m_active = false;
    QString m_screenName;
    QString m_source;
    QColor m_fallbackColor = Qt::black;

    wl_surface* m_surface = nullptr;
    zwlr_layer_surface_v1* m_layerSurface = nullptr;
    QString m_mappedScreen;
    QPointer<QScreen> m_screen;
    int m_logicalWidth = 0;
    int m_logicalHeight = 0;
    int m_scale = 1;
    uint64_t m_generation = 0;
};

} // namespace aether::shell

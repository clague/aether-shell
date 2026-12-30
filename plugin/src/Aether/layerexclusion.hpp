#pragma once

#include <qobject.h>
#include <qqmlintegration.h>
#include <qstring.h>

struct wl_surface;
struct zwlr_layer_surface_v1;

namespace aether::shell {

// Reserves a screen edge using a bare 1x1 wl_shm layer surface instead of a PanelWindow.
// Avoids allocating an OpenGL context, QSGRenderThread and swapchain per screen edge.
class LayerExclusion : public QObject {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(QString screenName READ screenName WRITE setScreenName NOTIFY screenNameChanged)
    Q_PROPERTY(QString edge READ edge WRITE setEdge NOTIFY edgeChanged)
    Q_PROPERTY(int exclusiveZone READ exclusiveZone WRITE setExclusiveZone NOTIFY exclusiveZoneChanged)

public:
    explicit LayerExclusion(QObject* parent = nullptr);
    ~LayerExclusion() override;

    LayerExclusion(const LayerExclusion&) = delete;
    LayerExclusion& operator=(const LayerExclusion&) = delete;
    LayerExclusion(LayerExclusion&&) = delete;
    LayerExclusion& operator=(LayerExclusion&&) = delete;

    [[nodiscard]] QString screenName() const;
    void setScreenName(const QString& name);

    [[nodiscard]] QString edge() const;
    void setEdge(const QString& edge);

    [[nodiscard]] int exclusiveZone() const;
    void setExclusiveZone(int zone);

signals:
    void screenNameChanged();
    void edgeChanged();
    void exclusiveZoneChanged();

private:
    void syncSurface();
    void destroySurface();
    void handleConfigure(uint32_t serial);
    void handleClosed();

    QString m_screenName;
    QString m_edge;
    int m_exclusiveZone = 0;

    wl_surface* m_surface = nullptr;
    zwlr_layer_surface_v1* m_layerSurface = nullptr;
    QString m_mappedScreen;
    uint32_t m_mappedAnchor = 0;
};

} // namespace aether::shell

#include "layerexclusion.hpp"

#include <qguiapplication.h>
#include <qscreen.h>

#include <wayland-client.h>

#include "waylandlayershell_p.hpp"

namespace {

uint32_t anchorForEdge(const QString& edge) {
    if (edge == QStringLiteral("left"))
        return aether::shell::wayland::k_anchorLeft;
    if (edge == QStringLiteral("top"))
        return aether::shell::wayland::k_anchorTop;
    if (edge == QStringLiteral("right"))
        return aether::shell::wayland::k_anchorRight;
    if (edge == QStringLiteral("bottom"))
        return aether::shell::wayland::k_anchorBottom;
    return 0;
}

} // namespace

namespace aether::shell {

LayerExclusion::LayerExclusion(QObject* parent)
    : QObject(parent) {
    wayland::LayerShellGlobals::instance().addShutdownHook(this, [this] {
        destroySurface();
    });
    if (qGuiApp) {
        connect(qGuiApp, &QGuiApplication::screenAdded, this, [this](QScreen* /*screen*/) {
            syncSurface();
        });
        connect(qGuiApp, &QGuiApplication::screenRemoved, this, [this](QScreen* screen) {
            if (screen && screen->name() == m_mappedScreen)
                destroySurface();
        });
    }
}

LayerExclusion::~LayerExclusion() {
    wayland::LayerShellGlobals::instance().removeShutdownHook(this);
    destroySurface();
}

QString LayerExclusion::screenName() const {
    return m_screenName;
}

void LayerExclusion::setScreenName(const QString& name) {
    if (m_screenName == name)
        return;
    m_screenName = name;
    emit screenNameChanged();
    syncSurface();
}

QString LayerExclusion::edge() const {
    return m_edge;
}

void LayerExclusion::setEdge(const QString& edge) {
    if (m_edge == edge)
        return;
    m_edge = edge;
    emit edgeChanged();
    syncSurface();
}

int LayerExclusion::exclusiveZone() const {
    return m_exclusiveZone;
}

void LayerExclusion::setExclusiveZone(int zone) {
    if (m_exclusiveZone == zone)
        return;
    m_exclusiveZone = zone;
    emit exclusiveZoneChanged();
    syncSurface();
}

void LayerExclusion::syncSurface() {
    const uint32_t anchor = anchorForEdge(m_edge);
    if (m_exclusiveZone <= 0 || anchor == 0 || m_screenName.isEmpty()) {
        destroySurface();
        return;
    }

    auto& globals = wayland::LayerShellGlobals::instance();
    if (!globals.ensureReady())
        return;

    const wl_output* const output = wayland::outputForScreen(wayland::findScreen(m_screenName));
    if (!output) {
        destroySurface();
        return;
    }

    if (m_layerSurface && m_mappedScreen == m_screenName && m_mappedAnchor == anchor) {
        wayland::layerSurfaceSetExclusiveZone(m_layerSurface, m_exclusiveZone);
        wl_surface_commit(m_surface);
        wl_display_flush(globals.display());
        return;
    }

    destroySurface();

    m_surface = wl_compositor_create_surface(globals.compositor());
    if (!m_surface)
        return;

    wl_region* const emptyInput = wl_compositor_create_region(globals.compositor());
    if (emptyInput) {
        wl_surface_set_input_region(m_surface, emptyInput);
        wl_region_destroy(emptyInput);
    }

    m_layerSurface = wayland::layerShellGetLayerSurface(
        globals.layerShell(), m_surface, output, wayland::k_layerTop, "aether-border-exclusion");
    if (!m_layerSurface) {
        wl_surface_destroy(m_surface);
        m_surface = nullptr;
        return;
    }

    static constexpr wayland::LayerSurfaceListener k_surfaceListener = {
        .configure =
            [](void* data, zwlr_layer_surface_v1* /*surface*/, uint32_t serial, uint32_t /*width*/,
                uint32_t /*height*/) {
                static_cast<LayerExclusion*>(data)->handleConfigure(serial);
            },
        .closed =
            [](void* data, zwlr_layer_surface_v1* /*surface*/) {
                static_cast<LayerExclusion*>(data)->handleClosed();
            },
    };
    wayland::layerSurfaceAddListener(m_layerSurface, &k_surfaceListener, this);

    wayland::layerSurfaceSetSize(m_layerSurface, 1, 1);
    wayland::layerSurfaceSetAnchor(m_layerSurface, anchor);
    wayland::layerSurfaceSetExclusiveZone(m_layerSurface, m_exclusiveZone);
    wayland::layerSurfaceSetKeyboardInteractivity(m_layerSurface, 0);
    wl_surface_commit(m_surface);
    wl_display_flush(globals.display());

    m_mappedScreen = m_screenName;
    m_mappedAnchor = anchor;
}

void LayerExclusion::destroySurface() {
    if (!m_layerSurface && !m_surface)
        return;
    const auto& globals = wayland::LayerShellGlobals::instance();
    if (globals.isAlive()) {
        if (m_layerSurface)
            wayland::layerSurfaceDestroy(m_layerSurface);
        if (m_surface)
            wl_surface_destroy(m_surface);
        wl_display_flush(globals.display());
    }
    m_layerSurface = nullptr;
    m_surface = nullptr;
    m_mappedScreen.clear();
    m_mappedAnchor = 0;
}

void LayerExclusion::handleConfigure(uint32_t serial) {
    if (!m_layerSurface || !m_surface)
        return;
    const auto& globals = wayland::LayerShellGlobals::instance();
    if (!globals.transparentPixelBuffer())
        return;
    wayland::layerSurfaceAckConfigure(m_layerSurface, serial);
    wl_surface_attach(m_surface, globals.transparentPixelBuffer(), 0, 0);
    wl_surface_damage_buffer(m_surface, 0, 0, 1, 1);
    wl_surface_commit(m_surface);
    wl_display_flush(globals.display());
}

void LayerExclusion::handleClosed() {
    destroySurface();
}

} // namespace aether::shell

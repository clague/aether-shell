#include <qguiapplication.h>
#include <qimage.h>
#include <qscreen.h>

#include <sys/mman.h>
#include <unistd.h>
#include <wayland-client.h>

#include <algorithm>
#include <array>
#include <cstddef>
#include <cstring>
#include <utility>

#include "waylandlayershell_p.hpp"

namespace {

constexpr uint32_t k_layerShellMaxVersion = 4;

constexpr uint32_t k_opShellGetLayerSurface = 0;
constexpr uint32_t k_opShellDestroy = 1;

constexpr uint32_t k_opSurfaceSetSize = 0;
constexpr uint32_t k_opSurfaceSetAnchor = 1;
constexpr uint32_t k_opSurfaceSetExclusiveZone = 2;
constexpr uint32_t k_opSurfaceSetMargin = 3;
constexpr uint32_t k_opSurfaceSetKeyboardInteractivity = 4;
constexpr uint32_t k_opSurfaceAckConfigure = 6;
constexpr uint32_t k_opSurfaceDestroy = 7;

const wl_interface* g_typesPopup[] = { nullptr };
const wl_interface* g_typesConfigure[] = { nullptr, nullptr, nullptr };
const wl_interface* g_typesMargin[] = { nullptr, nullptr, nullptr, nullptr };

constexpr wl_message k_layerSurfaceRequests[] = {
    { .name = "set_size", .signature = "uu", .types = g_typesConfigure },
    { .name = "set_anchor", .signature = "u", .types = g_typesConfigure },
    { .name = "set_exclusive_zone", .signature = "i", .types = g_typesConfigure },
    { .name = "set_margin", .signature = "iiii", .types = g_typesMargin },
    { .name = "set_keyboard_interactivity", .signature = "u", .types = g_typesConfigure },
    { .name = "get_popup", .signature = "o", .types = g_typesPopup },
    { .name = "ack_configure", .signature = "u", .types = g_typesConfigure },
    { .name = "destroy", .signature = "", .types = nullptr },
};

constexpr wl_message k_layerSurfaceEvents[] = {
    { .name = "configure", .signature = "uuu", .types = g_typesConfigure },
    { .name = "closed", .signature = "", .types = nullptr },
};

constexpr wl_interface k_layerSurfaceInterface = {
    .name = "zwlr_layer_surface_v1",
    .version = 4,
    .method_count = static_cast<int>(std::size(k_layerSurfaceRequests)),
    .methods = k_layerSurfaceRequests,
    .event_count = static_cast<int>(std::size(k_layerSurfaceEvents)),
    .events = k_layerSurfaceEvents,
};

const wl_interface* g_getLayerSurfaceTypes[] = {
    &k_layerSurfaceInterface,
    &wl_surface_interface,
    &wl_output_interface,
    nullptr,
    nullptr,
};

constexpr wl_message k_layerShellRequests[] = {
    { .name = "get_layer_surface", .signature = "no?ous", .types = g_getLayerSurfaceTypes },
    { .name = "destroy", .signature = "", .types = nullptr },
};

constexpr wl_interface k_layerShellInterface = {
    .name = "zwlr_layer_shell_v1",
    .version = 4,
    .method_count = static_cast<int>(std::size(k_layerShellRequests)),
    .methods = k_layerShellRequests,
    .event_count = 0,
    .events = nullptr,
};

void layerShellDestroy(zwlr_layer_shell_v1* shell) {
    auto* const proxy = reinterpret_cast<wl_proxy*>(shell); // NOLINT(cppcoreguidelines-pro-type-reinterpret-cast)
    wl_proxy_marshal_flags(proxy, k_opShellDestroy, nullptr, wl_proxy_get_version(proxy), WL_MARSHAL_FLAG_DESTROY);
}

void onBufferRelease(void* /*data*/, wl_buffer* buffer) {
    wl_buffer_destroy(buffer);
}

constexpr wl_buffer_listener k_bufferListener = {
    .release = &onBufferRelease,
};

} // namespace

namespace aether::shell::wayland {

zwlr_layer_surface_v1* layerShellGetLayerSurface(zwlr_layer_shell_v1* shell, const wl_surface* surface,
    const wl_output* output, uint32_t layer, const char* namespaceName) {
    auto* const shellProxy = reinterpret_cast<wl_proxy*>(shell); // NOLINT(cppcoreguidelines-pro-type-reinterpret-cast)
    const uint32_t version = wl_proxy_get_version(shellProxy);
    wl_proxy* const proxy = wl_proxy_marshal_flags(shellProxy, k_opShellGetLayerSurface, &k_layerSurfaceInterface,
        version, 0, nullptr, surface, output, layer, namespaceName);
    return reinterpret_cast<zwlr_layer_surface_v1*>(proxy); // NOLINT(cppcoreguidelines-pro-type-reinterpret-cast)
}

void layerSurfaceSetSize(zwlr_layer_surface_v1* surface, uint32_t width, uint32_t height) {
    auto* const proxy = reinterpret_cast<wl_proxy*>(surface); // NOLINT(cppcoreguidelines-pro-type-reinterpret-cast)
    wl_proxy_marshal_flags(proxy, k_opSurfaceSetSize, nullptr, wl_proxy_get_version(proxy), 0, width, height);
}

void layerSurfaceSetAnchor(zwlr_layer_surface_v1* surface, uint32_t anchor) {
    auto* const proxy = reinterpret_cast<wl_proxy*>(surface); // NOLINT(cppcoreguidelines-pro-type-reinterpret-cast)
    wl_proxy_marshal_flags(proxy, k_opSurfaceSetAnchor, nullptr, wl_proxy_get_version(proxy), 0, anchor);
}

void layerSurfaceSetExclusiveZone(zwlr_layer_surface_v1* surface, int32_t zone) {
    auto* const proxy = reinterpret_cast<wl_proxy*>(surface); // NOLINT(cppcoreguidelines-pro-type-reinterpret-cast)
    wl_proxy_marshal_flags(proxy, k_opSurfaceSetExclusiveZone, nullptr, wl_proxy_get_version(proxy), 0, zone);
}

void layerSurfaceSetMargin(zwlr_layer_surface_v1* surface, int32_t top, int32_t right, int32_t bottom, int32_t left) {
    auto* const proxy = reinterpret_cast<wl_proxy*>(surface); // NOLINT(cppcoreguidelines-pro-type-reinterpret-cast)
    wl_proxy_marshal_flags(
        proxy, k_opSurfaceSetMargin, nullptr, wl_proxy_get_version(proxy), 0, top, right, bottom, left);
}

void layerSurfaceSetKeyboardInteractivity(zwlr_layer_surface_v1* surface, uint32_t mode) {
    auto* const proxy = reinterpret_cast<wl_proxy*>(surface); // NOLINT(cppcoreguidelines-pro-type-reinterpret-cast)
    wl_proxy_marshal_flags(proxy, k_opSurfaceSetKeyboardInteractivity, nullptr, wl_proxy_get_version(proxy), 0, mode);
}

void layerSurfaceAckConfigure(zwlr_layer_surface_v1* surface, uint32_t serial) {
    auto* const proxy = reinterpret_cast<wl_proxy*>(surface); // NOLINT(cppcoreguidelines-pro-type-reinterpret-cast)
    wl_proxy_marshal_flags(proxy, k_opSurfaceAckConfigure, nullptr, wl_proxy_get_version(proxy), 0, serial);
}

void layerSurfaceDestroy(zwlr_layer_surface_v1* surface) {
    auto* const proxy = reinterpret_cast<wl_proxy*>(surface); // NOLINT(cppcoreguidelines-pro-type-reinterpret-cast)
    wl_proxy_marshal_flags(proxy, k_opSurfaceDestroy, nullptr, wl_proxy_get_version(proxy), WL_MARSHAL_FLAG_DESTROY);
}

void layerSurfaceAddListener(zwlr_layer_surface_v1* surface, const LayerSurfaceListener* listener, void* data) {
    wl_proxy_add_listener(reinterpret_cast<wl_proxy*>(surface), // NOLINT(cppcoreguidelines-pro-type-reinterpret-cast)
        reinterpret_cast<void (**)()>(                          // NOLINT(cppcoreguidelines-pro-type-reinterpret-cast)
            const_cast<LayerSurfaceListener*>(listener)),       // NOLINT(cppcoreguidelines-pro-type-const-cast)
        data);
}

QScreen* findScreen(const QString& name) {
    if (name.isEmpty() || !qGuiApp)
        return nullptr;
    const auto screens = QGuiApplication::screens();
    for (QScreen* const screen : screens) {
        if (screen->name() == name)
            return screen;
    }
    return nullptr;
}

wl_output* outputForScreen(const QScreen* screen) {
    if (!screen)
        return nullptr;
    const auto* const waylandScreen = screen->nativeInterface<QNativeInterface::QWaylandScreen>();
    return waylandScreen ? waylandScreen->output() : nullptr;
}

wl_buffer* createShmBuffer(wl_shm* shm, const QImage& image, uint32_t wlFormat) {
    if (!shm || image.isNull() || image.width() <= 0 || image.height() <= 0)
        return nullptr;

    const int width = image.width();
    const int height = image.height();
    const int stride = width * 4;
    const auto totalBytes = static_cast<std::size_t>(stride) * static_cast<std::size_t>(height);

    const int fd = memfd_create("aether-shm", MFD_CLOEXEC);
    if (fd < 0)
        return nullptr;
    if (ftruncate(fd, static_cast<off_t>(totalBytes)) != 0) {
        close(fd);
        return nullptr;
    }

    void* const mapped = mmap(nullptr, totalBytes, PROT_READ | PROT_WRITE, MAP_SHARED, fd, 0);
    if (mapped == MAP_FAILED) {
        close(fd);
        return nullptr;
    }

    auto* const dst = static_cast<std::byte*>(mapped);
    for (int y = 0; y < height; ++y) {
        std::memcpy(dst + (static_cast<std::size_t>(y) * static_cast<std::size_t>(stride)), image.constScanLine(y),
            static_cast<std::size_t>(stride));
    }
    munmap(mapped, totalBytes);

    wl_shm_pool* const pool = wl_shm_create_pool(shm, fd, static_cast<int32_t>(totalBytes));
    close(fd);
    if (!pool)
        return nullptr;

    wl_buffer* const buf = wl_shm_pool_create_buffer(pool, 0, width, height, stride, wlFormat);
    wl_shm_pool_destroy(pool);
    if (!buf)
        return nullptr;

    wl_buffer_add_listener(buf, &k_bufferListener, nullptr);
    return buf;
}

LayerShellGlobals& LayerShellGlobals::instance() {
    static LayerShellGlobals s_globals;
    return s_globals;
}

bool LayerShellGlobals::ensureReady() {
    if (m_shuttingDown)
        return false;
    if (m_initialized)
        return m_ready;
    m_initialized = true;

    const auto* const wayland = qGuiApp ? qGuiApp->nativeInterface<QNativeInterface::QWaylandApplication>() : nullptr;
    if (!wayland)
        return false;

    m_display = wayland->display();
    m_compositor = wayland->compositor();
    if (!m_display || !m_compositor)
        return false;

    wl_registry* const registry = wl_display_get_registry(m_display);
    if (!registry)
        return false;

    static constexpr wl_registry_listener k_listener = {
        .global = &LayerShellGlobals::onGlobal,
        .global_remove = &LayerShellGlobals::onGlobalRemove,
    };
    wl_registry_add_listener(registry, &k_listener, this);
    wl_display_roundtrip(m_display);
    wl_registry_destroy(registry);

    if (!m_layerShell || !m_shm)
        return false;

    m_transparentBuffer = createTransparentPixelBuffer(m_shm);
    m_ready = (m_transparentBuffer != nullptr);
    if (m_ready) {
        QObject::connect(qGuiApp, &QCoreApplication::aboutToQuit, qGuiApp, [this] {
            cleanup();
        });
    }
    return m_ready;
}

void LayerShellGlobals::addShutdownHook(const void* key, std::function<void()> fn) {
    if (m_shuttingDown || !key || !fn)
        return;
    for (auto& hook : m_shutdownHooks) {
        if (hook.key == key) {
            hook.fn = std::move(fn);
            return;
        }
    }
    m_shutdownHooks.push_back({ .key = key, .fn = std::move(fn) });
}

void LayerShellGlobals::removeShutdownHook(const void* key) {
    std::erase_if(m_shutdownHooks, [key](const ShutdownHook& hook) {
        return hook.key == key;
    });
}

void LayerShellGlobals::cleanup() {
    if (m_shuttingDown)
        return;

    const auto hooks = std::move(m_shutdownHooks);
    m_shutdownHooks.clear();

    if (qGuiApp && m_display) {
        // Tear down client surfaces first while m_layerShell and m_display are still valid.
        for (const auto& hook : hooks) {
            if (hook.fn)
                hook.fn();
        }
        if (m_transparentBuffer)
            wl_buffer_destroy(m_transparentBuffer);
        if (m_layerShell)
            layerShellDestroy(m_layerShell);
        if (m_shm)
            wl_shm_destroy(m_shm);
        wl_display_flush(m_display);
    }

    m_shuttingDown = true;
    m_ready = false;
    m_transparentBuffer = nullptr;
    m_layerShell = nullptr;
    m_shm = nullptr;
    m_compositor = nullptr;
    m_display = nullptr;
}

LayerShellGlobals::~LayerShellGlobals() {
    // By the time static destructors run during exit(), QGuiApplication has already
    // disconnected and freed wl_display. Destroying Wayland proxies here segfaults inside
    // libwayland-client. cleanup() runs on QCoreApplication::aboutToQuit while it is alive.
    m_shutdownHooks.clear();
    m_shuttingDown = true;
    m_ready = false;
    m_transparentBuffer = nullptr;
    m_layerShell = nullptr;
    m_shm = nullptr;
    m_compositor = nullptr;
    m_display = nullptr;
}

wl_buffer* LayerShellGlobals::createTransparentPixelBuffer(wl_shm* shm) {
    constexpr int k_pixelBytes = 4;
    const int fd = memfd_create("aether-exclusion", MFD_CLOEXEC);
    if (fd < 0)
        return nullptr;
    if (ftruncate(fd, k_pixelBytes) != 0) {
        close(fd);
        return nullptr;
    }
    wl_shm_pool* const pool = wl_shm_create_pool(shm, fd, k_pixelBytes);
    close(fd);
    if (!pool)
        return nullptr;
    wl_buffer* const buf = wl_shm_pool_create_buffer(pool, 0, 1, 1, k_pixelBytes, WL_SHM_FORMAT_ARGB8888);
    wl_shm_pool_destroy(pool);
    return buf;
}

void LayerShellGlobals::onGlobal(
    void* data, wl_registry* registry, uint32_t name, const char* interface, uint32_t version) {
    auto* const self = static_cast<LayerShellGlobals*>(data);
    if (std::strcmp(interface, "wl_shm") == 0) {
        self->m_shm = static_cast<wl_shm*>(wl_registry_bind(registry, name, &wl_shm_interface, 1));
    } else if (std::strcmp(interface, "zwlr_layer_shell_v1") == 0) {
        const uint32_t bindVer = std::min(version, k_layerShellMaxVersion);
        self->m_layerShell =
            static_cast<zwlr_layer_shell_v1*>(wl_registry_bind(registry, name, &k_layerShellInterface, bindVer));
    }
}

void LayerShellGlobals::onGlobalRemove(void* /*data*/, wl_registry* /*registry*/, uint32_t /*name*/) {}

} // namespace aether::shell::wayland

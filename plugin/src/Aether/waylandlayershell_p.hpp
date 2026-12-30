#pragma once

#include <qstring.h>

#include <cstdint>
#include <functional>
#include <vector>

class QImage;
class QScreen;
struct wl_buffer;
struct wl_compositor;
struct wl_display;
struct wl_output;
struct wl_shm;
struct wl_surface;
struct zwlr_layer_shell_v1;
struct zwlr_layer_surface_v1;

namespace aether::shell::wayland {

inline constexpr uint32_t k_layerBackground = 0;
inline constexpr uint32_t k_layerBottom = 1;
inline constexpr uint32_t k_layerTop = 2;

inline constexpr uint32_t k_anchorTop = 1;
inline constexpr uint32_t k_anchorBottom = 2;
inline constexpr uint32_t k_anchorLeft = 4;
inline constexpr uint32_t k_anchorRight = 8;

struct LayerSurfaceListener {
    void (*configure)(void* data, zwlr_layer_surface_v1* surface, uint32_t serial, uint32_t width, uint32_t height);
    void (*closed)(void* data, zwlr_layer_surface_v1* surface);
};

zwlr_layer_surface_v1* layerShellGetLayerSurface(zwlr_layer_shell_v1* shell, const wl_surface* surface,
    const wl_output* output, uint32_t layer, const char* namespaceName);
void layerSurfaceSetSize(zwlr_layer_surface_v1* surface, uint32_t width, uint32_t height);
void layerSurfaceSetAnchor(zwlr_layer_surface_v1* surface, uint32_t anchor);
void layerSurfaceSetExclusiveZone(zwlr_layer_surface_v1* surface, int32_t zone);
void layerSurfaceSetMargin(zwlr_layer_surface_v1* surface, int32_t top, int32_t right, int32_t bottom, int32_t left);
void layerSurfaceSetKeyboardInteractivity(zwlr_layer_surface_v1* surface, uint32_t mode);
void layerSurfaceAckConfigure(zwlr_layer_surface_v1* surface, uint32_t serial);
void layerSurfaceDestroy(zwlr_layer_surface_v1* surface);
void layerSurfaceAddListener(zwlr_layer_surface_v1* surface, const LayerSurfaceListener* listener, void* data);

QScreen* findScreen(const QString& name);
wl_output* outputForScreen(const QScreen* screen);

// Allocates a memfd-backed wl_shm buffer copying image scanlines into it.
// Installs a self-destroying wl_buffer_listener::release callback (data == nullptr),
// so callers do NOT manually destroy a buffer after attaching & committing it.
wl_buffer* createShmBuffer(wl_shm* shm, const QImage& image, uint32_t wlFormat);

class LayerShellGlobals {
public:
    static LayerShellGlobals& instance();

    LayerShellGlobals(const LayerShellGlobals&) = delete;
    LayerShellGlobals& operator=(const LayerShellGlobals&) = delete;
    LayerShellGlobals(LayerShellGlobals&&) = delete;
    LayerShellGlobals& operator=(LayerShellGlobals&&) = delete;

    bool ensureReady();
    void cleanup();
    void addShutdownHook(const void* key, std::function<void()> fn);
    void removeShutdownHook(const void* key);

    [[nodiscard]] bool isAlive() const { return m_display != nullptr && !m_shuttingDown; }

    [[nodiscard]] wl_display* display() const { return m_display; }

    [[nodiscard]] wl_compositor* compositor() const { return m_compositor; }

    [[nodiscard]] wl_shm* shm() const { return m_shm; }

    [[nodiscard]] zwlr_layer_shell_v1* layerShell() const { return m_layerShell; }

    [[nodiscard]] wl_buffer* transparentPixelBuffer() const { return m_transparentBuffer; }

private:
    struct ShutdownHook {
        const void* key = nullptr;
        std::function<void()> fn;
    };

    LayerShellGlobals() = default;
    ~LayerShellGlobals();

    static wl_buffer* createTransparentPixelBuffer(wl_shm* shm);
    static void onGlobal(void* data, wl_registry* registry, uint32_t name, const char* interface, uint32_t version);
    static void onGlobalRemove(void* data, wl_registry* registry, uint32_t name);

    bool m_initialized = false;
    bool m_ready = false;
    bool m_shuttingDown = false;
    wl_display* m_display = nullptr;
    wl_compositor* m_compositor = nullptr;
    wl_shm* m_shm = nullptr;
    zwlr_layer_shell_v1* m_layerShell = nullptr;
    wl_buffer* m_transparentBuffer = nullptr;
    std::vector<ShutdownHook> m_shutdownHooks;
};

} // namespace aether::shell::wayland

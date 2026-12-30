#include "shmwallpaper.hpp"

#include <qguiapplication.h>
#include <qimage.h>
#include <qimagereader.h>
#include <qpainter.h>
#include <qscreen.h>
#include <qtconcurrentrun.h>
#include <qthreadpool.h>
#include <qurl.h>

#include <wayland-client.h>

#include <algorithm>

#include "util/memory.hpp"
#include "waylandlayershell_p.hpp"

namespace {

constexpr uint32_t k_anchorAll = aether::shell::wayland::k_anchorTop | aether::shell::wayland::k_anchorBottom |
                                 aether::shell::wayland::k_anchorLeft | aether::shell::wayland::k_anchorRight;

QThreadPool* wallpaperPool() {
    static auto* const k_pool = [] {
        auto* const pool = new QThreadPool();
        pool->setMaxThreadCount(2);
        pool->setExpiryTimeout(10000);
        return pool;
    }();
    return k_pool;
}

QString resolveLocalPath(const QString& source) {
    if (source.isEmpty())
        return {};
    if (source.startsWith(QStringLiteral("file://")))
        return QUrl(source).toLocalFile();
    return source;
}

QImage decodeCover(const QString& localPath, int physW, int physH, const QColor& fallbackColor) {
    QImage result(physW, physH, QImage::Format_RGB32);
    result.fill(fallbackColor);

    if (localPath.isEmpty())
        return result;

    QImageReader reader(localPath);
    reader.setAutoTransform(true);
    const QSize origSize = reader.size();
    if (origSize.isValid() && origSize.width() > 0 && origSize.height() > 0) {
        const QSize targetSize(physW, physH);
        const QSize scaledSize = origSize.scaled(targetSize, Qt::KeepAspectRatioByExpanding);
        reader.setScaledSize(scaledSize);
    }

    QImage decoded = reader.read();
    if (decoded.isNull())
        return result;

    if (decoded.width() != physW || decoded.height() != physH) {
        const QSize cover = decoded.size().scaled(QSize(physW, physH), Qt::KeepAspectRatioByExpanding);
        if (decoded.size() != cover)
            decoded = decoded.scaled(cover, Qt::IgnoreAspectRatio, Qt::SmoothTransformation);
        const int cropX = std::max(0, (decoded.width() - physW) / 2);
        const int cropY = std::max(0, (decoded.height() - physH) / 2);
        decoded = decoded.copy(cropX, cropY, std::min(physW, decoded.width()), std::min(physH, decoded.height()));
    }

    if (decoded.format() == QImage::Format_RGB32 && decoded.size() == result.size()) {
        return decoded;
    }

    QPainter painter(&result);
    const int drawX = (physW - decoded.width()) / 2;
    const int drawY = (physH - decoded.height()) / 2;
    painter.drawImage(drawX, drawY, decoded);
    painter.end();
    return result;
}

} // namespace

namespace aether::shell {

ShmWallpaper::ShmWallpaper(QObject* parent)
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

ShmWallpaper::~ShmWallpaper() {
    wayland::LayerShellGlobals::instance().removeShutdownHook(this);
    destroySurface();
}

bool ShmWallpaper::active() const {
    return m_active;
}

void ShmWallpaper::setActive(bool active) {
    if (m_active == active)
        return;
    m_active = active;
    emit activeChanged();
    syncSurface();
}

QString ShmWallpaper::screenName() const {
    return m_screenName;
}

void ShmWallpaper::setScreenName(const QString& name) {
    if (m_screenName == name)
        return;
    m_screenName = name;
    emit screenNameChanged();
    syncSurface();
}

QString ShmWallpaper::source() const {
    return m_source;
}

void ShmWallpaper::setSource(const QString& source) {
    if (m_source == source)
        return;
    m_source = source;
    emit sourceChanged();
    if (m_active && m_surface)
        scheduleRender();
}

QColor ShmWallpaper::fallbackColor() const {
    return m_fallbackColor;
}

void ShmWallpaper::setFallbackColor(const QColor& color) {
    if (m_fallbackColor == color)
        return;
    m_fallbackColor = color;
    emit fallbackColorChanged();
    if (m_active && m_surface && m_source.isEmpty())
        scheduleRender();
}

void ShmWallpaper::watchScreen(QScreen* screen) {
    if (m_screen == screen)
        return;
    if (m_screen)
        disconnect(m_screen, nullptr, this, nullptr);
    m_screen = screen;
    if (m_screen) {
        connect(m_screen, &QScreen::geometryChanged, this, [this] {
            if (!m_screen)
                return;
            const int newScale = std::max(1, qRound(m_screen->devicePixelRatio()));
            if (newScale != m_scale) {
                m_scale = newScale;
                scheduleRender();
            }
        });
        connect(m_screen, &QScreen::physicalDotsPerInchChanged, this, [this] {
            if (!m_screen)
                return;
            const int newScale = std::max(1, qRound(m_screen->devicePixelRatio()));
            if (newScale != m_scale) {
                m_scale = newScale;
                scheduleRender();
            }
        });
    }
}

void ShmWallpaper::syncSurface() {
    if (!m_active || m_screenName.isEmpty()) {
        destroySurface();
        return;
    }

    auto& globals = wayland::LayerShellGlobals::instance();
    if (!globals.ensureReady())
        return;

    QScreen* const screen = wayland::findScreen(m_screenName);
    const wl_output* const output = wayland::outputForScreen(screen);
    if (!output) {
        destroySurface();
        return;
    }

    if (m_layerSurface && m_mappedScreen == m_screenName) {
        scheduleRender();
        return;
    }

    destroySurface();
    watchScreen(screen);
    m_scale = std::max(1, qRound(screen->devicePixelRatio()));

    m_surface = wl_compositor_create_surface(globals.compositor());
    if (!m_surface)
        return;

    wl_region* const emptyInput = wl_compositor_create_region(globals.compositor());
    if (emptyInput) {
        wl_surface_set_input_region(m_surface, emptyInput);
        wl_region_destroy(emptyInput);
    }

    m_layerSurface = wayland::layerShellGetLayerSurface(
        globals.layerShell(), m_surface, output, wayland::k_layerBackground, "aether-background");
    if (!m_layerSurface) {
        wl_surface_destroy(m_surface);
        m_surface = nullptr;
        return;
    }

    static constexpr wayland::LayerSurfaceListener k_surfaceListener = {
        .configure =
            [](void* data, zwlr_layer_surface_v1* /*surface*/, uint32_t serial, uint32_t width, uint32_t height) {
                static_cast<ShmWallpaper*>(data)->handleConfigure(serial, width, height);
            },
        .closed =
            [](void* data, zwlr_layer_surface_v1* /*surface*/) {
                static_cast<ShmWallpaper*>(data)->handleClosed();
            },
    };
    wayland::layerSurfaceAddListener(m_layerSurface, &k_surfaceListener, this);

    wayland::layerSurfaceSetSize(m_layerSurface, 0, 0);
    wayland::layerSurfaceSetAnchor(m_layerSurface, k_anchorAll);
    wayland::layerSurfaceSetExclusiveZone(m_layerSurface, -1);
    wayland::layerSurfaceSetKeyboardInteractivity(m_layerSurface, 0);
    wl_surface_commit(m_surface);
    wl_display_flush(globals.display());

    m_mappedScreen = m_screenName;
}

void ShmWallpaper::destroySurface() {
    ++m_generation;
    watchScreen(nullptr);
    m_logicalWidth = 0;
    m_logicalHeight = 0;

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
}

void ShmWallpaper::handleConfigure(uint32_t serial, uint32_t width, uint32_t height) {
    if (!m_layerSurface || !m_surface)
        return;
    wayland::layerSurfaceAckConfigure(m_layerSurface, serial);
    if (width > 0 && height > 0) {
        m_logicalWidth = static_cast<int>(width);
        m_logicalHeight = static_cast<int>(height);
    } else if (m_screen) {
        m_logicalWidth = m_screen->geometry().width();
        m_logicalHeight = m_screen->geometry().height();
    }
    if (m_screen)
        m_scale = std::max(1, qRound(m_screen->devicePixelRatio()));
    scheduleRender();
}

void ShmWallpaper::handleClosed() {
    destroySurface();
}

void ShmWallpaper::scheduleRender() {
    if (!m_active || !m_surface || m_logicalWidth <= 0 || m_logicalHeight <= 0)
        return;

    const uint64_t gen = ++m_generation;
    const int scale = std::max(1, m_scale);
    const int physW = m_logicalWidth * scale;
    const int physH = m_logicalHeight * scale;
    const int logicalW = m_logicalWidth;
    const int logicalH = m_logicalHeight;
    const QString localPath = resolveLocalPath(m_source);
    const QColor fallback = m_fallbackColor;

    const QPointer<ShmWallpaper> self(this);
    (void)QtConcurrent::run(wallpaperPool(), [self, gen, localPath, physW, physH, logicalW, logicalH, scale, fallback] {
        QImage image = decodeCover(localPath, physW, physH, fallback);
        util::purgeAllocator();

        if (!self)
            return;
        QMetaObject::invokeMethod(
            self.data(),
            [self, gen, image = std::move(image), physW, physH, logicalW, logicalH, scale] {
                if (!self || gen != self->m_generation || !self->m_active || !self->m_surface)
                    return;

                const auto& globals = wayland::LayerShellGlobals::instance();
                if (!globals.isAlive())
                    return;
                wl_buffer* const buf = wayland::createShmBuffer(globals.shm(), image, WL_SHM_FORMAT_XRGB8888);
                if (!buf)
                    return;

                wl_region* const opaque = wl_compositor_create_region(globals.compositor());
                if (opaque) {
                    wl_region_add(opaque, 0, 0, logicalW, logicalH);
                    wl_surface_set_opaque_region(self->m_surface, opaque);
                    wl_region_destroy(opaque);
                }

                wl_surface_set_buffer_scale(self->m_surface, scale);
                wl_surface_attach(self->m_surface, buf, 0, 0);
                wl_surface_damage_buffer(self->m_surface, 0, 0, physW, physH);
                wl_surface_commit(self->m_surface);
                wl_display_flush(globals.display());
            },
            Qt::QueuedConnection);
    });
}

} // namespace aether::shell

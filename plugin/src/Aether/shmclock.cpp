#include "shmclock.hpp"

#include <qfont.h>
#include <qfontmetrics.h>
#include <qguiapplication.h>
#include <qimage.h>
#include <qpainter.h>
#include <qpainterpath.h>
#include <qscreen.h>

#include <wayland-client.h>

#include <algorithm>
#include <cmath>
#include <vector>

#include "waylandlayershell_p.hpp"

namespace {

uint32_t anchorForPosition(const QString& pos) {
    uint32_t anchor = 0;
    if (pos.startsWith(QStringLiteral("top-")))
        anchor |= aether::shell::wayland::k_anchorTop;
    else if (pos.startsWith(QStringLiteral("bottom-")))
        anchor |= aether::shell::wayland::k_anchorBottom;

    if (pos.endsWith(QStringLiteral("-left")))
        anchor |= aether::shell::wayland::k_anchorLeft;
    else if (pos.endsWith(QStringLiteral("-right")))
        anchor |= aether::shell::wayland::k_anchorRight;
    return anchor;
}

// Separable 3-pass box blur over an 8-bit alpha plane (fast soft shadow for a small clock bitmap).
void blurAlphaPass(
    const std::vector<uint8_t>& src, std::vector<uint8_t>& dst, int width, int height, int radius, bool horizontal) {
    const int div = (radius * 2) + 1;
    if (horizontal) {
        for (int y = 0; y < height; ++y) {
            const auto row = static_cast<size_t>(y) * static_cast<size_t>(width);
            int sum = 0;
            for (int x = -radius; x <= radius; ++x)
                sum += src[row + static_cast<size_t>(std::clamp(x, 0, width - 1))];
            for (int x = 0; x < width; ++x) {
                dst[row + static_cast<size_t>(x)] = static_cast<uint8_t>(sum / div);
                const int subIdx = std::clamp(x - radius, 0, width - 1);
                const int addIdx = std::clamp(x + radius + 1, 0, width - 1);
                sum += static_cast<int>(src[row + static_cast<size_t>(addIdx)]) -
                       static_cast<int>(src[row + static_cast<size_t>(subIdx)]);
            }
        }
    } else {
        for (int x = 0; x < width; ++x) {
            const auto col = static_cast<size_t>(x);
            int sum = 0;
            for (int y = -radius; y <= radius; ++y)
                sum += src[(static_cast<size_t>(std::clamp(y, 0, height - 1)) * static_cast<size_t>(width)) + col];
            for (int y = 0; y < height; ++y) {
                dst[(static_cast<size_t>(y) * static_cast<size_t>(width)) + col] = static_cast<uint8_t>(sum / div);
                const int subIdx = std::clamp(y - radius, 0, height - 1);
                const int addIdx = std::clamp(y + radius + 1, 0, height - 1);
                sum += static_cast<int>(src[(static_cast<size_t>(addIdx) * static_cast<size_t>(width)) + col]) -
                       static_cast<int>(src[(static_cast<size_t>(subIdx) * static_cast<size_t>(width)) + col]);
            }
        }
    }
}

QImage makeDropShadow(const QImage& fg, const QColor& color, qreal opacity, int radius) {
    const int width = fg.width();
    const int height = fg.height();
    const auto pixels = static_cast<size_t>(width) * static_cast<size_t>(height);
    std::vector<uint8_t> alpha(pixels, 0);
    std::vector<uint8_t> tmp(pixels, 0);

    for (int y = 0; y < height; ++y) {
        const auto* const line =
            reinterpret_cast<const QRgb*>(fg.constScanLine(y)); // NOLINT(cppcoreguidelines-pro-type-reinterpret-cast)
        const auto row = static_cast<size_t>(y) * static_cast<size_t>(width);
        for (int x = 0; x < width; ++x)
            alpha[row + static_cast<size_t>(x)] = static_cast<uint8_t>(qAlpha(line[x]));
    }

    const int passRadius = std::max(1, radius / 2);
    for (int i = 0; i < 3; ++i) {
        blurAlphaPass(alpha, tmp, width, height, passRadius, true);
        blurAlphaPass(tmp, alpha, width, height, passRadius, false);
    }

    QImage shadow(width, height, QImage::Format_ARGB32_Premultiplied);
    const int r = color.red();
    const int g = color.green();
    const int b = color.blue();
    const qreal clampedOpacity = std::clamp(opacity, 0.0, 1.0);
    for (int y = 0; y < height; ++y) {
        auto* const line =
            reinterpret_cast<QRgb*>(shadow.scanLine(y)); // NOLINT(cppcoreguidelines-pro-type-reinterpret-cast)
        const auto row = static_cast<size_t>(y) * static_cast<size_t>(width);
        for (int x = 0; x < width; ++x) {
            const int a = qRound(alpha[row + static_cast<size_t>(x)] * clampedOpacity);
            line[x] = qRgba((r * a) / 255, (g * a) / 255, (b * a) / 255, a);
        }
    }
    return shadow;
}

QColor withAlpha(QColor c, qreal alpha) {
    c.setAlphaF(static_cast<float>(std::clamp(alpha, 0.0, 1.0)));
    return c;
}

} // namespace

namespace aether::shell {

ShmClock::ShmClock(QObject* parent)
    : QObject(parent) {
    wayland::LayerShellGlobals::instance().addShutdownHook(this, [this] {
        destroySurface();
    });
    m_paintTimer.setSingleShot(true);
    m_paintTimer.setInterval(0);
    connect(&m_paintTimer, &QTimer::timeout, this, &ShmClock::paintAndCommit);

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

ShmClock::~ShmClock() {
    wayland::LayerShellGlobals::instance().removeShutdownHook(this);
    destroySurface();
}

void ShmClock::setActive(bool active) {
    if (m_active == active)
        return;
    m_active = active;
    emit activeChanged();
    syncSurface();
}

void ShmClock::setScreenName(const QString& name) {
    if (m_screenName == name)
        return;
    m_screenName = name;
    emit screenNameChanged();
    syncSurface();
}

void ShmClock::setPosition(const QString& pos) {
    if (m_position == pos)
        return;
    m_position = pos;
    emit positionChanged();
    schedulePaint();
}

void ShmClock::setMarginLeft(int v) {
    if (m_marginLeft == v)
        return;
    m_marginLeft = v;
    emit layoutChanged();
    schedulePaint();
}

void ShmClock::setMarginRight(int v) {
    if (m_marginRight == v)
        return;
    m_marginRight = v;
    emit layoutChanged();
    schedulePaint();
}

void ShmClock::setMarginTop(int v) {
    if (m_marginTop == v)
        return;
    m_marginTop = v;
    emit layoutChanged();
    schedulePaint();
}

void ShmClock::setMarginBottom(int v) {
    if (m_marginBottom == v)
        return;
    m_marginBottom = v;
    emit layoutChanged();
    schedulePaint();
}

void ShmClock::setCenterOffsetX(int v) {
    if (m_centerOffsetX == v)
        return;
    m_centerOffsetX = v;
    emit layoutChanged();
    schedulePaint();
}

void ShmClock::setCenterOffsetY(int v) {
    if (m_centerOffsetY == v)
        return;
    m_centerOffsetY = v;
    emit layoutChanged();
    schedulePaint();
}

void ShmClock::setHourText(const QString& v) {
    if (m_hourText == v)
        return;
    m_hourText = v;
    emit contentChanged();
    schedulePaint();
}

void ShmClock::setMinuteText(const QString& v) {
    if (m_minuteText == v)
        return;
    m_minuteText = v;
    emit contentChanged();
    schedulePaint();
}

void ShmClock::setAmPmText(const QString& v) {
    if (m_amPmText == v)
        return;
    m_amPmText = v;
    emit contentChanged();
    schedulePaint();
}

void ShmClock::setMonthText(const QString& v) {
    if (m_monthText == v)
        return;
    m_monthText = v;
    emit contentChanged();
    schedulePaint();
}

void ShmClock::setDayText(const QString& v) {
    if (m_dayText == v)
        return;
    m_dayText = v;
    emit contentChanged();
    schedulePaint();
}

void ShmClock::setWeekdayText(const QString& v) {
    if (m_weekdayText == v)
        return;
    m_weekdayText = v;
    emit contentChanged();
    schedulePaint();
}

void ShmClock::setClockFont(const QString& v) {
    if (m_clockFont == v)
        return;
    m_clockFont = v;
    emit styleChanged();
    schedulePaint();
}

void ShmClock::setSansFont(const QString& v) {
    if (m_sansFont == v)
        return;
    m_sansFont = v;
    emit styleChanged();
    schedulePaint();
}

void ShmClock::setClockScale(qreal v) {
    if (qFuzzyCompare(m_clockScale, v))
        return;
    m_clockScale = v;
    emit styleChanged();
    schedulePaint();
}

void ShmClock::setHeadlineSize(qreal v) {
    if (qFuzzyCompare(m_headlineSize, v))
        return;
    m_headlineSize = v;
    emit styleChanged();
    schedulePaint();
}

void ShmClock::setTitleSize(qreal v) {
    if (qFuzzyCompare(m_titleSize, v))
        return;
    m_titleSize = v;
    emit styleChanged();
    schedulePaint();
}

void ShmClock::setBodySize(qreal v) {
    if (qFuzzyCompare(m_bodySize, v))
        return;
    m_bodySize = v;
    emit styleChanged();
    schedulePaint();
}

void ShmClock::setPrimaryColor(const QColor& v) {
    if (m_primaryColor == v)
        return;
    m_primaryColor = v;
    emit styleChanged();
    schedulePaint();
}

void ShmClock::setSecondaryColor(const QColor& v) {
    if (m_secondaryColor == v)
        return;
    m_secondaryColor = v;
    emit styleChanged();
    schedulePaint();
}

void ShmClock::setTertiaryColor(const QColor& v) {
    if (m_tertiaryColor == v)
        return;
    m_tertiaryColor = v;
    emit styleChanged();
    schedulePaint();
}

void ShmClock::setBackgroundEnabled(bool v) {
    if (m_backgroundEnabled == v)
        return;
    m_backgroundEnabled = v;
    emit styleChanged();
    schedulePaint();
}

void ShmClock::setBackgroundColor(const QColor& v) {
    if (m_backgroundColor == v)
        return;
    m_backgroundColor = v;
    emit styleChanged();
    schedulePaint();
}

void ShmClock::setBackgroundOpacity(qreal v) {
    if (qFuzzyCompare(m_backgroundOpacity, v))
        return;
    m_backgroundOpacity = v;
    emit styleChanged();
    schedulePaint();
}

void ShmClock::setBackgroundRadius(qreal v) {
    if (qFuzzyCompare(m_backgroundRadius, v))
        return;
    m_backgroundRadius = v;
    emit styleChanged();
    schedulePaint();
}

void ShmClock::setShadowEnabled(bool v) {
    if (m_shadowEnabled == v)
        return;
    m_shadowEnabled = v;
    emit styleChanged();
    schedulePaint();
}

void ShmClock::setShadowColor(const QColor& v) {
    if (m_shadowColor == v)
        return;
    m_shadowColor = v;
    emit styleChanged();
    schedulePaint();
}

void ShmClock::setShadowOpacity(qreal v) {
    if (qFuzzyCompare(m_shadowOpacity, v))
        return;
    m_shadowOpacity = v;
    emit styleChanged();
    schedulePaint();
}

void ShmClock::setShadowBlur(qreal v) {
    if (qFuzzyCompare(m_shadowBlur, v))
        return;
    m_shadowBlur = v;
    emit styleChanged();
    schedulePaint();
}

void ShmClock::syncSurface() {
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
        schedulePaint();
        return;
    }

    destroySurface();
    m_screen = screen;

    m_surface = wl_compositor_create_surface(globals.compositor());
    if (!m_surface)
        return;

    wl_region* const emptyInput = wl_compositor_create_region(globals.compositor());
    if (emptyInput) {
        wl_surface_set_input_region(m_surface, emptyInput);
        wl_region_destroy(emptyInput);
    }

    m_layerSurface = wayland::layerShellGetLayerSurface(
        globals.layerShell(), m_surface, output, wayland::k_layerBottom, "aether-desktop-clock");
    if (!m_layerSurface) {
        wl_surface_destroy(m_surface);
        m_surface = nullptr;
        return;
    }

    static constexpr wayland::LayerSurfaceListener k_surfaceListener = {
        .configure =
            [](void* data, zwlr_layer_surface_v1* /*surface*/, uint32_t serial, uint32_t /*width*/,
                uint32_t /*height*/) {
                static_cast<ShmClock*>(data)->handleConfigure(serial);
            },
        .closed =
            [](void* data, zwlr_layer_surface_v1* /*surface*/) {
                static_cast<ShmClock*>(data)->handleClosed();
            },
    };
    wayland::layerSurfaceAddListener(m_layerSurface, &k_surfaceListener, this);

    m_configured = false;
    m_pendingCommit = true;
    wayland::layerSurfaceSetAnchor(m_layerSurface, anchorForPosition(m_position));
    wayland::layerSurfaceSetExclusiveZone(m_layerSurface, -1);
    wayland::layerSurfaceSetKeyboardInteractivity(m_layerSurface, 0);
    wayland::layerSurfaceSetSize(m_layerSurface, 1, 1);
    wl_surface_commit(m_surface);
    wl_display_flush(globals.display());

    m_mappedScreen = m_screenName;
    schedulePaint();
}

void ShmClock::destroySurface() {
    m_paintTimer.stop();
    m_screen = nullptr;
    m_configured = false;
    m_pendingCommit = false;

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

void ShmClock::schedulePaint() {
    if (!m_active || !m_surface)
        return;
    m_paintTimer.start();
}

void ShmClock::handleConfigure(uint32_t serial) {
    if (!m_layerSurface || !m_surface)
        return;
    wayland::layerSurfaceAckConfigure(m_layerSurface, serial);
    m_configured = true;
    if (m_pendingCommit)
        paintAndCommit();
}

void ShmClock::handleClosed() {
    destroySurface();
}

void ShmClock::paintAndCommit() {
    if (!m_active || !m_surface || !m_layerSurface)
        return;

    if (!m_configured) {
        m_pendingCommit = true;
        return;
    }
    m_pendingCommit = false;

    const qreal s = std::max(0.25, m_clockScale);
    const int scale = m_screen ? std::max(1, qRound(m_screen->devicePixelRatio())) : 1;

    QFont timeBold(m_clockFont);
    timeBold.setPointSizeF(m_headlineSize * 3.0 * s);
    timeBold.setWeight(QFont::Bold);

    QFont timeSep(m_clockFont);
    timeSep.setPointSizeF(m_headlineSize * 3.0 * s);
    timeSep.setWeight(QFont::Normal);

    QFont amPmFont(m_sansFont);
    amPmFont.setPointSizeF(m_titleSize * s);

    QFont monthFont(m_sansFont);
    monthFont.setPointSizeF(m_titleSize * s);
    monthFont.setWeight(QFont::Bold);
    monthFont.setLetterSpacing(QFont::AbsoluteSpacing, 4.0);

    QFont dayFont(m_sansFont);
    dayFont.setPointSizeF(m_headlineSize * s);
    dayFont.setWeight(QFont::Medium);
    dayFont.setLetterSpacing(QFont::AbsoluteSpacing, 2.0);

    QFont weekFont(m_sansFont);
    weekFont.setPointSizeF(m_bodySize * s);
    weekFont.setLetterSpacing(QFont::AbsoluteSpacing, 2.0);

    const QFontMetricsF fmBold(timeBold);
    const QFontMetricsF fmSep(timeSep);
    const QFontMetricsF fmAmPm(amPmFont);
    const QFontMetricsF fmMonth(monthFont);
    const QFontMetricsF fmDay(dayFont);
    const QFontMetricsF fmWeek(weekFont);

    const qreal hourW = fmBold.horizontalAdvance(m_hourText);
    const qreal sepW = fmSep.horizontalAdvance(QStringLiteral(":"));
    const qreal minW = fmBold.horizontalAdvance(m_minuteText);
    const qreal amPmW = m_amPmText.isEmpty() ? 0.0 : fmAmPm.horizontalAdvance(m_amPmText);
    const qreal timeGap = 8.0;
    const qreal leftW = hourW + timeGap + sepW + timeGap + minW + (amPmW > 0.0 ? timeGap + amPmW : 0.0);
    const qreal leftH = fmBold.height();

    const qreal divW = 4.0 * s;
    const qreal rowGap = 15.0 * s;

    const qreal rightW = std::max({
        fmMonth.horizontalAdvance(m_monthText),
        fmDay.horizontalAdvance(m_dayText),
        fmWeek.horizontalAdvance(m_weekdayText),
    });
    const qreal rightH = fmMonth.height() + fmDay.height() + fmWeek.height();

    const qreal innerH = std::max(leftH, rightH);
    const qreal innerW = leftW + rowGap + divW + rowGap + rightW;

    const qreal platePadX = 30.0 * s;
    const qreal platePadY = 16.0 * s;
    const qreal plateW = innerW + (platePadX * 2.0);
    const qreal plateH = innerH + (platePadY * 2.0);

    const int shadowPad = (m_shadowEnabled && m_shadowOpacity > 0.0) ? 24 : 0;
    const int offsetPadLeft = m_centerOffsetX > 0 ? m_centerOffsetX * 2 : 0;
    const int offsetPadRight = m_centerOffsetX < 0 ? -m_centerOffsetX * 2 : 0;
    const int offsetPadTop = m_centerOffsetY > 0 ? m_centerOffsetY * 2 : 0;
    const int offsetPadBottom = m_centerOffsetY < 0 ? -m_centerOffsetY * 2 : 0;

    const int logicalW = std::max(1, qCeil(plateW) + (shadowPad * 2) + offsetPadLeft + offsetPadRight);
    const int logicalH = std::max(1, qCeil(plateH) + (shadowPad * 2) + offsetPadTop + offsetPadBottom);
    const int physW = logicalW * scale;
    const int physH = logicalH * scale;

    const auto plateX = static_cast<qreal>(shadowPad + offsetPadLeft);
    const auto plateY = static_cast<qreal>(shadowPad + offsetPadTop);

    QImage fg(physW, physH, QImage::Format_ARGB32_Premultiplied);
    fg.fill(Qt::transparent);

    QPainter fp(&fg);
    fp.setRenderHint(QPainter::Antialiasing, true);
    fp.setRenderHint(QPainter::TextAntialiasing, true);
    fp.scale(scale, scale);

    if (m_backgroundEnabled && m_backgroundOpacity > 0.0) {
        fp.setPen(Qt::NoPen);
        fp.setBrush(withAlpha(m_backgroundColor, m_backgroundOpacity));
        fp.drawRoundedRect(QRectF(plateX, plateY, plateW, plateH), m_backgroundRadius, m_backgroundRadius);
    }

    const qreal contentX = plateX + platePadX;
    const qreal contentY = plateY + platePadY;
    const qreal leftTop = contentY + ((innerH - leftH) / 2.0);
    const qreal timeBaseline = leftTop + fmBold.ascent();

    qreal cursorX = contentX;
    fp.setFont(timeBold);
    fp.setPen(m_primaryColor);
    fp.drawText(QPointF(cursorX, timeBaseline), m_hourText);
    cursorX += hourW + timeGap;

    fp.setFont(timeSep);
    fp.setPen(withAlpha(m_tertiaryColor, 0.8));
    fp.drawText(QPointF(cursorX, timeBaseline - (10.0 * s)), QStringLiteral(":"));
    cursorX += sepW + timeGap;

    fp.setFont(timeBold);
    fp.setPen(m_secondaryColor);
    fp.drawText(QPointF(cursorX, timeBaseline), m_minuteText);
    cursorX += minW;

    if (!m_amPmText.isEmpty()) {
        cursorX += timeGap;
        fp.setFont(amPmFont);
        fp.setPen(m_secondaryColor);
        fp.drawText(QPointF(cursorX, leftTop + (12.0 * s) + fmAmPm.ascent()), m_amPmText);
    }

    const qreal divX = contentX + leftW + rowGap;
    const qreal divPad = 12.0 * s;
    fp.setPen(Qt::NoPen);
    fp.setBrush(withAlpha(m_primaryColor, 0.8));
    fp.drawRoundedRect(
        QRectF(divX, contentY + divPad, divW, std::max(8.0, innerH - (divPad * 2.0))), divW / 2.0, divW / 2.0);

    const qreal rightX = divX + divW + rowGap;
    qreal ry = contentY + ((innerH - rightH) / 2.0);

    fp.setFont(monthFont);
    fp.setPen(m_secondaryColor);
    fp.drawText(QPointF(rightX, ry + fmMonth.ascent()), m_monthText);
    ry += fmMonth.height();

    fp.setFont(dayFont);
    fp.setPen(m_primaryColor);
    fp.drawText(QPointF(rightX, ry + fmDay.ascent()), m_dayText);
    ry += fmDay.height();

    fp.setFont(weekFont);
    fp.setPen(m_secondaryColor);
    fp.drawText(QPointF(rightX, ry + fmWeek.ascent()), m_weekdayText);
    fp.end();

    QImage finalImg(physW, physH, QImage::Format_ARGB32_Premultiplied);
    finalImg.fill(Qt::transparent);

    QPainter cp(&finalImg);
    if (m_shadowEnabled && m_shadowOpacity > 0.0) {
        const int blurRadius = std::clamp(qRound(m_shadowBlur * 12.0 * scale), 2, 18);
        const QImage shadow = makeDropShadow(fg, m_shadowColor, m_shadowOpacity, blurRadius);
        cp.drawImage(0, 0, shadow);
    }
    cp.drawImage(0, 0, fg);
    cp.end();

    const auto& globals = wayland::LayerShellGlobals::instance();
    if (!globals.isAlive())
        return;
    wl_buffer* const buf = wayland::createShmBuffer(globals.shm(), finalImg, WL_SHM_FORMAT_ARGB8888);
    if (!buf)
        return;

    wayland::layerSurfaceSetAnchor(m_layerSurface, anchorForPosition(m_position));
    wayland::layerSurfaceSetMargin(m_layerSurface, std::max(0, m_marginTop - shadowPad),
        std::max(0, m_marginRight - shadowPad), std::max(0, m_marginBottom - shadowPad),
        std::max(0, m_marginLeft - shadowPad));
    wayland::layerSurfaceSetSize(m_layerSurface, static_cast<uint32_t>(logicalW), static_cast<uint32_t>(logicalH));

    wl_surface_set_buffer_scale(m_surface, scale);
    wl_surface_attach(m_surface, buf, 0, 0);
    wl_surface_damage_buffer(m_surface, 0, 0, physW, physH);
    wl_surface_commit(m_surface);
    wl_display_flush(globals.display());
}

} // namespace aether::shell

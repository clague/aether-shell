#pragma once

#include <qcolor.h>
#include <qobject.h>
#include <qpointer.h>
#include <qqmlintegration.h>
#include <qstring.h>
#include <qtimer.h>

#include <cstdint>

class QScreen;
struct wl_surface;
struct zwlr_layer_surface_v1;

namespace aether::shell {

// Renders the desktop clock directly into a compact ARGB8888 wl_shm surface on
// WlrLayer.Bottom using QPainter, avoiding a second full-screen OpenGL context.
class ShmClock : public QObject {
    Q_OBJECT
    QML_ELEMENT

    Q_PROPERTY(bool active READ active WRITE setActive NOTIFY activeChanged)
    Q_PROPERTY(QString screenName READ screenName WRITE setScreenName NOTIFY screenNameChanged)
    Q_PROPERTY(QString position READ position WRITE setPosition NOTIFY positionChanged)
    Q_PROPERTY(int marginLeft READ marginLeft WRITE setMarginLeft NOTIFY layoutChanged)
    Q_PROPERTY(int marginRight READ marginRight WRITE setMarginRight NOTIFY layoutChanged)
    Q_PROPERTY(int marginTop READ marginTop WRITE setMarginTop NOTIFY layoutChanged)
    Q_PROPERTY(int marginBottom READ marginBottom WRITE setMarginBottom NOTIFY layoutChanged)
    Q_PROPERTY(int centerOffsetX READ centerOffsetX WRITE setCenterOffsetX NOTIFY layoutChanged)
    Q_PROPERTY(int centerOffsetY READ centerOffsetY WRITE setCenterOffsetY NOTIFY layoutChanged)
    Q_PROPERTY(QString hourText READ hourText WRITE setHourText NOTIFY contentChanged)
    Q_PROPERTY(QString minuteText READ minuteText WRITE setMinuteText NOTIFY contentChanged)
    Q_PROPERTY(QString amPmText READ amPmText WRITE setAmPmText NOTIFY contentChanged)
    Q_PROPERTY(QString monthText READ monthText WRITE setMonthText NOTIFY contentChanged)
    Q_PROPERTY(QString dayText READ dayText WRITE setDayText NOTIFY contentChanged)
    Q_PROPERTY(QString weekdayText READ weekdayText WRITE setWeekdayText NOTIFY contentChanged)
    Q_PROPERTY(QString clockFont READ clockFont WRITE setClockFont NOTIFY styleChanged)
    Q_PROPERTY(QString sansFont READ sansFont WRITE setSansFont NOTIFY styleChanged)
    Q_PROPERTY(qreal clockScale READ clockScale WRITE setClockScale NOTIFY styleChanged)
    Q_PROPERTY(qreal headlineSize READ headlineSize WRITE setHeadlineSize NOTIFY styleChanged)
    Q_PROPERTY(qreal titleSize READ titleSize WRITE setTitleSize NOTIFY styleChanged)
    Q_PROPERTY(qreal bodySize READ bodySize WRITE setBodySize NOTIFY styleChanged)
    Q_PROPERTY(QColor primaryColor READ primaryColor WRITE setPrimaryColor NOTIFY styleChanged)
    Q_PROPERTY(QColor secondaryColor READ secondaryColor WRITE setSecondaryColor NOTIFY styleChanged)
    Q_PROPERTY(QColor tertiaryColor READ tertiaryColor WRITE setTertiaryColor NOTIFY styleChanged)
    Q_PROPERTY(bool backgroundEnabled READ backgroundEnabled WRITE setBackgroundEnabled NOTIFY styleChanged)
    Q_PROPERTY(QColor backgroundColor READ backgroundColor WRITE setBackgroundColor NOTIFY styleChanged)
    Q_PROPERTY(qreal backgroundOpacity READ backgroundOpacity WRITE setBackgroundOpacity NOTIFY styleChanged)
    Q_PROPERTY(qreal backgroundRadius READ backgroundRadius WRITE setBackgroundRadius NOTIFY styleChanged)
    Q_PROPERTY(bool shadowEnabled READ shadowEnabled WRITE setShadowEnabled NOTIFY styleChanged)
    Q_PROPERTY(QColor shadowColor READ shadowColor WRITE setShadowColor NOTIFY styleChanged)
    Q_PROPERTY(qreal shadowOpacity READ shadowOpacity WRITE setShadowOpacity NOTIFY styleChanged)
    Q_PROPERTY(qreal shadowBlur READ shadowBlur WRITE setShadowBlur NOTIFY styleChanged)

public:
    explicit ShmClock(QObject* parent = nullptr);
    ~ShmClock() override;

    ShmClock(const ShmClock&) = delete;
    ShmClock& operator=(const ShmClock&) = delete;
    ShmClock(ShmClock&&) = delete;
    ShmClock& operator=(ShmClock&&) = delete;

    [[nodiscard]] bool active() const { return m_active; }

    void setActive(bool active);

    [[nodiscard]] QString screenName() const { return m_screenName; }

    void setScreenName(const QString& name);

    [[nodiscard]] QString position() const { return m_position; }

    void setPosition(const QString& pos);

    [[nodiscard]] int marginLeft() const { return m_marginLeft; }

    void setMarginLeft(int v);

    [[nodiscard]] int marginRight() const { return m_marginRight; }

    void setMarginRight(int v);

    [[nodiscard]] int marginTop() const { return m_marginTop; }

    void setMarginTop(int v);

    [[nodiscard]] int marginBottom() const { return m_marginBottom; }

    void setMarginBottom(int v);

    [[nodiscard]] int centerOffsetX() const { return m_centerOffsetX; }

    void setCenterOffsetX(int v);

    [[nodiscard]] int centerOffsetY() const { return m_centerOffsetY; }

    void setCenterOffsetY(int v);

    [[nodiscard]] QString hourText() const { return m_hourText; }

    void setHourText(const QString& v);

    [[nodiscard]] QString minuteText() const { return m_minuteText; }

    void setMinuteText(const QString& v);

    [[nodiscard]] QString amPmText() const { return m_amPmText; }

    void setAmPmText(const QString& v);

    [[nodiscard]] QString monthText() const { return m_monthText; }

    void setMonthText(const QString& v);

    [[nodiscard]] QString dayText() const { return m_dayText; }

    void setDayText(const QString& v);

    [[nodiscard]] QString weekdayText() const { return m_weekdayText; }

    void setWeekdayText(const QString& v);

    [[nodiscard]] QString clockFont() const { return m_clockFont; }

    void setClockFont(const QString& v);

    [[nodiscard]] QString sansFont() const { return m_sansFont; }

    void setSansFont(const QString& v);

    [[nodiscard]] qreal clockScale() const { return m_clockScale; }

    void setClockScale(qreal v);

    [[nodiscard]] qreal headlineSize() const { return m_headlineSize; }

    void setHeadlineSize(qreal v);

    [[nodiscard]] qreal titleSize() const { return m_titleSize; }

    void setTitleSize(qreal v);

    [[nodiscard]] qreal bodySize() const { return m_bodySize; }

    void setBodySize(qreal v);

    [[nodiscard]] QColor primaryColor() const { return m_primaryColor; }

    void setPrimaryColor(const QColor& v);

    [[nodiscard]] QColor secondaryColor() const { return m_secondaryColor; }

    void setSecondaryColor(const QColor& v);

    [[nodiscard]] QColor tertiaryColor() const { return m_tertiaryColor; }

    void setTertiaryColor(const QColor& v);

    [[nodiscard]] bool backgroundEnabled() const { return m_backgroundEnabled; }

    void setBackgroundEnabled(bool v);

    [[nodiscard]] QColor backgroundColor() const { return m_backgroundColor; }

    void setBackgroundColor(const QColor& v);

    [[nodiscard]] qreal backgroundOpacity() const { return m_backgroundOpacity; }

    void setBackgroundOpacity(qreal v);

    [[nodiscard]] qreal backgroundRadius() const { return m_backgroundRadius; }

    void setBackgroundRadius(qreal v);

    [[nodiscard]] bool shadowEnabled() const { return m_shadowEnabled; }

    void setShadowEnabled(bool v);

    [[nodiscard]] QColor shadowColor() const { return m_shadowColor; }

    void setShadowColor(const QColor& v);

    [[nodiscard]] qreal shadowOpacity() const { return m_shadowOpacity; }

    void setShadowOpacity(qreal v);

    [[nodiscard]] qreal shadowBlur() const { return m_shadowBlur; }

    void setShadowBlur(qreal v);

signals:
    void activeChanged();
    void screenNameChanged();
    void positionChanged();
    void layoutChanged();
    void contentChanged();
    void styleChanged();

private:
    void syncSurface();
    void destroySurface();
    void schedulePaint();
    void paintAndCommit();
    void handleConfigure(uint32_t serial);
    void handleClosed();

    bool m_active = false;
    QString m_screenName;
    QString m_position = QStringLiteral("bottom-center");
    int m_marginLeft = 0;
    int m_marginRight = 0;
    int m_marginTop = 0;
    int m_marginBottom = 0;
    int m_centerOffsetX = 0;
    int m_centerOffsetY = 0;

    QString m_hourText;
    QString m_minuteText;
    QString m_amPmText;
    QString m_monthText;
    QString m_dayText;
    QString m_weekdayText;

    QString m_clockFont = QStringLiteral("Sans Serif");
    QString m_sansFont = QStringLiteral("Sans Serif");
    qreal m_clockScale = 1.0;
    qreal m_headlineSize = 28.0;
    qreal m_titleSize = 16.0;
    qreal m_bodySize = 16.0;

    QColor m_primaryColor = Qt::white;
    QColor m_secondaryColor = Qt::lightGray;
    QColor m_tertiaryColor = Qt::gray;

    bool m_backgroundEnabled = false;
    QColor m_backgroundColor = Qt::black;
    qreal m_backgroundOpacity = 0.8;
    qreal m_backgroundRadius = 28.0;

    bool m_shadowEnabled = true;
    QColor m_shadowColor = Qt::black;
    qreal m_shadowOpacity = 1.0;
    qreal m_shadowBlur = 1.0;

    QTimer m_paintTimer;
    wl_surface* m_surface = nullptr;
    zwlr_layer_surface_v1* m_layerSurface = nullptr;
    QString m_mappedScreen;
    QPointer<QScreen> m_screen;
    bool m_configured = false;
    bool m_pendingCommit = false;
};

} // namespace aether::shell

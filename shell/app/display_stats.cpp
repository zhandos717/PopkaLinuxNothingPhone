#include "display_stats.h"

#include <QGuiApplication>
#include <QSettings>

DisplayStats::DisplayStats(QObject *parent)
    : QObject(parent)
    , m_snapshot(reinterpret_cast<NaomiFrameSnapshotFn>(
          QGuiApplication::platformFunction(kNaomiFrameSnapshot)))
    , m_setRefresh(reinterpret_cast<NaomiSetRefreshFn>(
          QGuiApplication::platformFunction(kNaomiSetRefresh)))
{
    if (!m_snapshot)
        return;  // не eglfs_naomi (например, запуск на Mac) — цифр нет
    connect(&m_timer, &QTimer::timeout, this, [this] {
        m_snapshot(&m_s);
        emit changed();
    });
    m_timer.start(250);
}

// у драйвера: размер экрана Qt в точках округлён (393 × 851 точки — 1080,75 × 2340,25 пикселя)
static NaomiDisplaySizes sizes()
{
    NaomiDisplaySizes s{};
    if (auto fn = reinterpret_cast<NaomiDisplaySizesFn>(QGuiApplication::platformFunction(kNaomiDisplaySizes)))
        fn(&s);
    return s;
}

QSize DisplayStats::renderSize() const
{
    const NaomiDisplaySizes s = sizes();
    return {s.renderWidth, s.renderHeight};
}

QSize DisplayStats::panelSize() const
{
    const NaomiDisplaySizes s = sizes();
    return {s.panelWidth, s.panelHeight};
}

int DisplayStats::savedRenderWidth()
{
    return QSettings("naomi", "shell").value("display/render", 1080).toInt();
}

int DisplayStats::savedPanelHz()
{
    const int hz = QSettings("naomi", "shell").value("display/hz", 120).toInt();
    return hz == 60 || hz == 90 ? hz : 120;
}

void DisplayStats::setPanelHz(int hz)
{
    if ((hz != 60 && hz != 90 && hz != 120) || hz == savedPanelHz())
        return;
    QSettings("naomi", "shell").setValue("display/hz", hz);
    emit restartRequested();
}

void DisplayStats::setRenderWidth(int width)
{
    if (width != 720 && width != 1080)
        return;
    QSettings("naomi", "shell").setValue("display/render", width);
    if (width != renderSize().width())
        emit restartRequested();
}

void DisplayStats::attach(QQuickWindow *window)
{
    if (m_snapshot || !window)
        return;   // цифры даёт свой драйвер экрана
    m_meter.attach(window);
    connect(&m_meter, &FrameMeter::spinChanged, this, &DisplayStats::spinChanged);
    connect(&m_timer, &QTimer::timeout, this, [this] {
        m_meter.snapshot(&m_s);
        emit changed();
    });
    if (m_active)
        m_timer.start(250);
    m_meter.snapshot(&m_s);
    emit changed();
}

void DisplayStats::setActive(bool on)
{
    m_active = on;
    if (!m_snapshot && !m_meter.attached())
        return;
    if (on)
        m_timer.start(250);
    else
        m_timer.stop();
}

bool DisplayStats::setRefresh(int hz)
{
    return m_setRefresh && m_setRefresh(hz);
}

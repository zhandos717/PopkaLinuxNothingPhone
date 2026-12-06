// НаомиФон — цифры экрана для QML: реально выведенные кадры и частота панели, ширина кадра. Источник — драйвер
// экрана eglfs_naomi (Pixel 5); без него (Nothing Phone 1, штатный eglfs_kms) — FrameMeter по кадрам окна.
#pragma once

#include "frame_meter.h"
#include "naomi_display.h"

#include <QObject>
#include <QSize>
#include <QTimer>

// служба naomi-shell перезапускает оболочку с этим кодом выхода (RestartForceExitStatus)
inline constexpr int kRestartExitCode = 75;

class DisplayStats : public QObject
{
    Q_OBJECT
    Q_PROPERTY(double refreshHz READ refreshHz NOTIFY changed)
    Q_PROPERTY(double fps READ fps NOTIFY changed)
    Q_PROPERTY(double medianMs READ medianMs NOTIFY changed)
    Q_PROPERTY(double p95Ms READ p95Ms NOTIFY changed)
    Q_PROPERTY(double maxMs READ maxMs NOTIFY changed)
    Q_PROPERTY(qulonglong frames READ frames NOTIFY changed)
    Q_PROPERTY(qulonglong drops READ drops NOTIFY changed)
    Q_PROPERTY(bool available READ available NOTIFY changed)
    Q_PROPERTY(bool spin READ spin NOTIFY spinChanged)   // замер «строго»: рисовать каждый период (frame_meter.h)
    // кадр, который рисует Qt, в пикселях: меньше панели — его растягивает дисплей (docs/DISPLAY.md)
    Q_PROPERTY(QSize renderSize READ renderSize CONSTANT)
    Q_PROPERTY(QSize panelSize READ panelSize CONSTANT)
    // частота, с которой eglfs_kms включил панель (60 / 90 / 120); смена — перезапуск оболочки
    Q_PROPERTY(int panelHz READ panelHz CONSTANT)

public:
    explicit DisplayStats(QObject *parent = nullptr);

    double refreshHz() const { return m_s.refreshHz; }
    double fps() const { return m_s.fps; }
    double medianMs() const { return m_s.medianMs; }
    double p95Ms() const { return m_s.p95Ms; }
    double maxMs() const { return m_s.maxMs; }
    qulonglong frames() const { return m_s.frames; }
    qulonglong drops() const { return m_s.drops; }
    bool spin() const { return m_meter.spin(); }
    double measuredHz() { return m_meter.measuredHz(); }   // настоящая частота экрана (frame_meter.h)
    void watch(QWaylandCompositor *compositor) { m_meter.watch(compositor); }
    bool available() const { return m_snapshot != nullptr || m_meter.attached(); }
    // без своего драйвера экрана кадры считает FrameMeter по окну (frame_meter.h); звать после загрузки QML
    void attach(QQuickWindow *window);
    QSize renderSize() const;
    QSize panelSize() const;

    Q_INVOKABLE bool setRefresh(int hz);
    // ширина кадра (1080 — во всю панель, 720 — 720 × 1560): запомнить и перезапустить оболочку
    Q_INVOKABLE void setRenderWidth(int width);
    Q_INVOKABLE void setPanelHz(int hz);
    int panelHz() const { return savedPanelHz(); }
    void setActive(bool on);   // экран выключен — не опрашивать (иначе интерфейс перерисовывается)

    // выбор из «Настроек» (display/render в shell.conf); до QGuiApplication — его читает main()
    static int savedRenderWidth();
    static int savedPanelHz();

signals:
    void changed();
    void restartRequested();
    void spinChanged();

private:
    NaomiFrameSnapshotFn m_snapshot = nullptr;
    NaomiSetRefreshFn m_setRefresh = nullptr;
    NaomiFrameSnapshot m_s{};
    FrameMeter m_meter;
    bool m_active = true;
    QTimer m_timer;
};

// НаомиФон — касания программам с настоящим временем (docs/SMOOTH.md, раздел 8). Qt Wayland, пересылая касание
// программе, ставит на нём время пересылки (QWaylandCompositor::currentTimeMsecs): оно зависит от того, когда до
// события дошёл поток интерфейса оболочки, и у двух сообщений тачскрина, обработанных подряд, одинаково. Браузер
// по этим меткам сглаживает прокрутку под пальцем (пересчитывает положение пальца на момент кадра) — и с такими
// метками сам вносил рывки. Здесь на касание ставится время ядра: когда тачскрин сообщил о пальце (CLOCK_MONOTONIC,
// миллисекунды — точнее протокол Wayland не передаёт). Сам Qt время ядра теряет ещё при чтении тачскрина — его
// запоминает прослойка shell/kmsflip/kmsflip.c (пункт 4), здесь оно находится по моменту чтения.
#pragma once

#include <QWaylandPointer>
#include <QWaylandTouch>

class ShellTouch : public QWaylandTouch
{
    Q_OBJECT
public:
    using QWaylandTouch::QWaylandTouch;
    void sendFullTouchEvent(QWaylandSurface *surface, QTouchEvent *event) override;
    uint sendTouchPointEvent(QWaylandSurface *surface, int id, const QPointF &position, Qt::TouchPointState state) override;

    // Замер (docs/DIAG.md; только при NAOMI_FRAMESTATS=1): сколько касание шло от ядра до пересылки программе.
    // Пишет /tmp/naomi-touch.txt: время ядра (мкс; 0 — не нашлось) и момент пересылки (нс) — по строке на касание
    static void dump();

private:
    quint64 m_eventTime = 0;   // время события, которое сейчас пересылается; 0 — пересылка не от события
};

// Мышь мимо окон Android. Qt Quick делает из пальца ещё и наведение мыши; Android 13, пока мышь «активна»,
// отбрасывает движения пальца («a pointer for a different device is already active»): тапы проходили, свайпы — нет.
// Настоящей мыши у телефона нет — Android мышиных событий не получает вовсе (и его подповерхности тоже)
class ShellPointer : public QWaylandPointer
{
    Q_OBJECT
public:
    using QWaylandPointer::QWaylandPointer;
    uint sendMousePressEvent(Qt::MouseButton button) override;
    uint sendMouseReleaseEvent(Qt::MouseButton button) override;
    void sendMouseMoveEvent(QWaylandView *view, const QPointF &localPos, const QPointF &outputSpacePos) override;
    void sendMouseWheelEvent(Qt::Orientation orientation, int delta) override;
};

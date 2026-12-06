// naomid — подсветка Glyph на спине Nothing Phone (1). Драйвера в ядре нет: чип AW21018 ведём сами из службы
// через /dev/i2c-1 (адрес 0x20), питание чипа — GPIO 18 на f100000.pinctrl (gpiochip4). Регистры — из драйвера
// Nothing (NothingOSS/android_kernel_msm-5.4_nothing_sm7325, drivers/leds/leds_aw210xx.c).
// Зоны и каналы: camera 6, diagonal 0, ring 1–4, strip (снизу вверх) 15 12 10 8 11 9 13 14 7, dot 16.
// У каждой зоны режим: off, on (горит), charge (пока кабель вставлен: полоса заполняется, остальные дышат)
// и своя яркость 1…100. Настройки — /var/lib/naomi/state/glyph.conf.
#pragma once

#include "bus_object.h"

#include <QElapsedTimer>
#include <QTimer>

#include <array>

class Charge;

class Glyph : public BusObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.naomi.Phone.Glyph")
    Q_PROPERTY(bool Available READ available)   // чип ответил
    Q_PROPERTY(bool Enabled READ enabled)       // общий выключатель
    Q_PROPERTY(bool Plugged READ plugged)
    // зона → {mode: off|on|charge, brightness: 1…100}
    Q_PROPERTY(QVariantMap Zones READ zones)

public:
    explicit Glyph(const Charge *charge, QObject *parent = nullptr);
    ~Glyph() override;

    bool available() const { return prop("Available").toBool(); }
    bool enabled() const { return prop("Enabled").toBool(); }
    bool plugged() const { return prop("Plugged").toBool(); }
    QVariantMap zones() const { return prop("Zones").toMap(); }

public slots:
    Q_SCRIPTABLE void SetEnabled(bool on);
    Q_SCRIPTABLE void SetZone(const QString &zone, const QString &mode, double brightness);   // из QML число приходит как double
    // зона мигает 1,5 с на своей яркости: показать, где она на спине
    Q_SCRIPTABLE void Flash(const QString &zone);

private:
    struct Zone {
        QString mode;
        int brightness;
    };

    bool open();
    bool reg(quint8 r, quint8 v);
    void frame();
    void pollPlug();
    void restart();
    bool needsFrames() const;
    void allOff();
    void publishZones();
    void save();

    const Charge *m_charge;
    int m_i2c = -1;
    int m_gpio = -1;
    std::array<int, 18> m_shown{};
    QMap<QString, Zone> m_zones;
    QTimer m_frame, m_plug;
    QElapsedTimer m_clock, m_flashClock;
    QString m_flash;
};

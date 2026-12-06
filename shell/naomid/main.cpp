// naomid — служба железа НаомиФона (docs/NAOMID.md): одна точка, через которую оболочка и программы
// узнают о железе и управляют им. Системная служба (root), имя org.naomi.Phone на системной шине;
// звать её могут только пользователь телефона и root (device/org.naomi.Phone.conf). Сама ничего не
// опрашивает: слушает NetworkManager, UPower, oFono, BlueZ, PulseAudio, sensorfwd и пересылает изменения.
#include "android.h"
#include "audio.h"
#include "battery.h"
#include "bluetooth.h"
#include "cable.h"
#include "cell.h"
#include "charge.h"
#include "glyph.h"
#include "diag.h"
#include "gpu.h"
#include "net.h"
#include "perf.h"
#include "sensors.h"
#include "system.h"
#include "unix_signals.h"
#include "update.h"
#include "wifi.h"

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusError>
#include <QLoggingCategory>

int main(int argc, char **argv)
{
    QCoreApplication app(argc, argv);
    app.setApplicationName("naomid");
    // «naomid --charge-on»: разрешить заряд и выйти (ExecStopPost службы: если её убили с остановленным зарядом)
    if (app.arguments().contains("--charge-on"))
        return Charge::allowNow() ? 0 : 1;

    QDBusConnection bus = QDBusConnection::systemBus();
    if (!bus.isConnected()) {
        qCritical("naomid: нет системной шины: %s", qPrintable(bus.lastError().message()));
        return 1;
    }
    Battery battery;
    Charge charge;
    Glyph glyph(&charge);
    Wifi wifi;
    Cell cell;
    Audio audio;
    Bluetooth bluetooth;
    Sensors sensors;
    Net net;
    Cable cable;
    Gpu gpu;
    Perf perf(&gpu);
    System system;
    Android android;
    Update update;
    Diag diag;
    // сначала объекты, потом имя: клиент, увидевший имя, сразу находит всё
    for (BusObject *o :
         std::initializer_list<BusObject *>{&battery, &charge, &glyph, &wifi, &cell, &audio, &bluetooth, &sensors, &net, &cable, &gpu,
                                             &perf, &system, &android, &update, &diag})
        if (!o->publish())
            return 1;
    if (!bus.registerService("org.naomi.Phone")) {
        qCritical("naomid: не занять имя org.naomi.Phone: %s", qPrintable(bus.lastError().message()));
        return 1;
    }
    auto *unixSignals = new UnixSignals(&app);
    QObject::connect(unixSignals, &UnixSignals::terminate, &app, &QCoreApplication::quit);
    qInfo("naomid: работаю — батарея, заряд, Wi-Fi, сотовая сеть, звук, Bluetooth, датчики, сеть, видеочип, стол на полную, система, обновления, задачи Android");
    return app.exec();
}

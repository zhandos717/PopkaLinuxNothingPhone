// Оболочка под mainline Linux (Nothing Phone 1, Nura): та же оболочка телефона, что в main.cpp, без частей,
// завязанных на Android: рабочий стол с трансляцией, Android-приложения, «Просмотр», «Файлы», «Терминал», игры.
// Экран — штатный eglfs_kms из Qt (KMS + Mesa), не свой eglfs_naomi. Что и когда возвращается — docs/PORT.md.
// main.cpp оставлен как образец полной сборки: под mainline он не собирается.
#include "app_launcher.h"
#include "beat_gate.h"
#include "camera_device.h"
#include "code_pin.h"
#include "dev_screenshot.h"
#include "notify_server.h"
#include "dev_trace.h"
#include "display_stats.h"
#include "gallery_store.h"
#include "keyboard_context.h"
#include "mainline_stubs.h"
#include "phone_client.h"
#include "power.h"
#include "project_file.h"
#include "wallpaper_store.h"
#include "motion_hold.h"
#include "shell_compositor.h"
#include "thread_boost.h"
#include "web_settings.h"
#include "spell.h"
#include "system_stats.h"
#include "unix_signals.h"

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusPendingCall>
#include <QDBusServiceWatcher>
#include <QFont>
#include <QFile>
#include <QGuiApplication>
#include <QQmlApplicationEngine>
#include <QQmlContext>
#include <QQuickWindow>
#include <QScreen>
#include <QWaylandCompositor>
#include <QWaylandViewporter>
#include <QtPlugin>

#include <memory>
#include <wayland-server-core.h>

#ifdef NAOMI_WEB_INSIDE
#include "web_filter.h"
#include <QDir>
#include <QStandardPaths>
#include <QtWebEngineQuick/qtwebenginequickglobal.h>
#endif

Q_IMPORT_PLUGIN(KeyboardContextPlugin)

int main(int argc, char **argv)
{
    qputenv("QT_IM_MODULE", "naomi");   // своя клавиатура (keyboard_context); программам не передаётся
    // калибровки камер (device/camera/, docs/CAMERA.md): наша папка — первой, дальше обычные места libcamera
    if (!qEnvironmentVariableIsSet("LIBCAMERA_IPA_CONFIG_PATH"))
        qputenv("LIBCAMERA_IPA_CONFIG_PATH", qgetenv("HOME") + "/.local/share/naomi/camera:/etc/libcamera/ipa:/usr/share/libcamera/ipa");
    qunsetenv("LD_PRELOAD");   // прослойка kmsflip — только оболочке, не программам, которые она запускает
#ifdef NAOMI_WEB_INSIDE
    // Проба «страница внутри оболочки» (docs/SMOOTH.md, раздел 10): те же настройки движка, что у браузера
    // (apps/web/main.cpp), и общий контекст GL — до QGuiApplication
    const QString webInside = qEnvironmentVariable("NAOMI_WEB_INSIDE");
    if (!webInside.isEmpty()) {
        if (qEnvironmentVariableIsEmpty("QTWEBENGINE_VSYNC")) {
            qputenv("QTWEBENGINE_VSYNC", "rate");
            qputenv("QTWEBENGINE_VSYNC_HZ", qEnvironmentVariable("NAOMI_REFRESH_HZ", "119.75").toLatin1());
        }
        if (qEnvironmentVariableIsEmpty("QTWEBENGINE_VSYNC_FILE"))
            qputenv("QTWEBENGINE_VSYNC_FILE", qgetenv("XDG_RUNTIME_DIR") + "/naomi-vsync");
        if (qEnvironmentVariableIsEmpty("QTWEBENGINE_VSYNC_OFFSET_US"))
            qputenv("QTWEBENGINE_VSYNC_OFFSET_US", "4000");
        if (qEnvironmentVariableIsEmpty("QTWEBENGINE_TOUCH_MONOTONIC"))
            qputenv("QTWEBENGINE_TOUCH_MONOTONIC", "1");
        if (qEnvironmentVariableIsEmpty("QTWEBENGINE_CHROMIUM_FLAGS"))
            qputenv("QTWEBENGINE_CHROMIUM_FLAGS", "--enable-viewport --touch-events=enabled --enable-features=OverlayScrollbar "
                                                  "--blink-settings=primaryPointerType=2,availablePointerTypes=2,"
                                                  "primaryHoverType=1,availableHoverTypes=1,preferredColorScheme=0 --lang=ru");
        QtWebEngineQuick::initialize();
    }
#endif
    // панель берёт частоту из параметра модуля при включении (правка ядра 0010): записать до первого кадра Qt
    {
        QFile panelHz("/sys/module/panel_visionox_rm692e5/parameters/refresh");
        if (panelHz.open(QIODevice::WriteOnly))
            panelHz.write(QByteArray::number(DisplayStats::savedPanelHz()));
    }
    // 120 Гц — режим панели по умолчанию, файл не нужен
    if (!qEnvironmentVariableIsSet("QT_QPA_EGLFS_KMS_CONFIG") && DisplayStats::savedPanelHz() != 120) {
        // eglfs_kms берёт режим панели только из этого файла: «WxH@Гц» выбирает 60 или 90 из режимов DSI
        QFile kms(qEnvironmentVariable("XDG_RUNTIME_DIR", "/tmp") + "/naomi-kms.json");
        if (kms.open(QIODevice::WriteOnly | QIODevice::Truncate)) {
            kms.write(QStringLiteral("{\"outputs\": [{\"name\": \"DSI1\", \"mode\": \"1080x2400@%1\"}]}\n")
                          .arg(DisplayStats::savedPanelHz()).toUtf8());
            kms.close();
            qputenv("QT_QPA_EGLFS_KMS_CONFIG", kms.fileName().toUtf8());
        }
    }
    QGuiApplication app(argc, argv);
    app.setApplicationName("naomi-shell");
    pinCodeStart();
    QGuiApplication::setFont(QFont(QStringLiteral("Google Sans")));

    const QString waylandSocket = "wayland-naomi";
    const double density = app.primaryScreen()->devicePixelRatio();

    DisplayStats stats;
    PhoneClient phone;
    SystemStats system;
    Power power;
    if (!QDBusConnection::sessionBus().registerObject(QStringLiteral("/power"), &power,
                                                      QDBusConnection::ExportScriptableSlots)
        || !QDBusConnection::sessionBus().registerService(QStringLiteral("org.naomi.Shell")))
        qWarning("naomi: org.naomi.Shell на сессионной шине не занять — видео в браузере не удержит экран");
    AppLauncher apps(waylandSocket, density);
    apps.setRefreshSource([&stats] { return stats.measuredHz(); });
    AndroidStub android(waylandSocket);
    ProjectFile project;
    WallpaperStore wallpaper;
    GalleryStore gallery;
    CameraDevice camera;
    WebSettings web;
    qmlRegisterType<CameraView>("Naomi.Shell", 1, 0, "CameraView");
    StreamStub stream;
    qmlRegisterType<ShellCompositor>("Naomi.Shell", 1, 0, "ShellCompositor");
    std::unique_ptr<DevTrace> trace(qEnvironmentVariableIsSet("NAOMI_TRACE") ? new DevTrace : nullptr);
    auto onScreen = [&] {
        stats.setActive(power.displayOn());
        phone.setActive(power.displayOn(), power.dozing());
    };
    // «Экран плавно» (naomid Perf, docs/SMOOTH.md): пока экран горит — пол частот ядер и видеочипа, иначе кадр не
    // успевает к обновлению панели 120 Гц. naomid перезапустился (у нового режима нет) — просим заново
    auto holdSmooth = [&power] {
        QDBusMessage m = QDBusMessage::createMethodCall(QStringLiteral("org.naomi.Phone"),
                                                        QStringLiteral("/org/naomi/Phone/Perf"),
                                                        QStringLiteral("org.naomi.Phone.Perf"),
                                                        QStringLiteral("HoldSmooth"));
        m << power.displayOn();
        QDBusConnection::systemBus().asyncCall(m);
    };
    static QDBusServiceWatcher phoneBack(QStringLiteral("org.naomi.Phone"), QDBusConnection::systemBus(),
                                         QDBusServiceWatcher::WatchForRegistration);
    QObject::connect(&phoneBack, &QDBusServiceWatcher::serviceRegistered, &app, holdSmooth);
    QObject::connect(&power, &Power::displayOnChanged, &app, holdSmooth);
    holdSmooth();
    QObject::connect(&power, &Power::displayOnChanged, &app, onScreen);
    QObject::connect(&power, &Power::dozingChanged, &app, onScreen);

    Spell spell;
    NotifyServer notify;
    notify.start();
    QQmlApplicationEngine engine;
    phone.setEngine(&engine);
    engine.addImportPath(app.applicationDirPath() + "/../qml");
    QQmlContext *ctx = engine.rootContext();
    ctx->setContextProperty("naomiDisplay", &stats);
    ctx->setContextProperty("naomiPower", &power);
    ctx->setContextProperty("naomiPhone", &phone);
    ctx->setContextProperty("naomiNotify", &notify);
    ctx->setContextProperty("naomiSystem", &system);
    ctx->setContextProperty("naomiApps", &apps);
    ctx->setContextProperty("naomiAndroid", &android);
    ctx->setContextProperty("naomiProject", &project);
    ctx->setContextProperty("naomiWallpaper", &wallpaper);
    ctx->setContextProperty("naomiGallery", &gallery);
    ctx->setContextProperty("naomiCamera", &camera);
    ctx->setContextProperty("naomiWeb", &web);
    engine.addImageProvider(QStringLiteral("gallery"), GalleryStore::thumbProvider());   // плитки галереи
    ctx->setContextProperty("naomiKeyboard", KeyboardContext::instance());
    ctx->setContextProperty("naomiSpell", &spell);
    ctx->setContextProperty("naomiStream", &stream);
    ctx->setContextProperty("naomiDensity", density);
    ctx->setContextProperty("naomiWaylandSocket", waylandSocket);
    ctx->setContextProperty("naomiTrace", trace.get());
#ifdef NAOMI_WEB_INSIDE
    const QString webData = QDir::homePath() + "/.local/share/naomi/web";
    WebFilter webFilter(webData + "/filters.txt", QStandardPaths::writableLocation(QStandardPaths::GenericConfigLocation)
                                                      + "/naomi/web-shield.ini");
    ctx->setContextProperty("naomiWebInside", webInside);
    ctx->setContextProperty("webFilter", &webFilter);
    ctx->setContextProperty("webDataDir", webData);
    ctx->setContextProperty("webCacheDir", QDir::homePath() + "/.cache/naomi/web");
#else
    ctx->setContextProperty("naomiWebInside", QString());
#endif
    QObject::connect(&engine, &QQmlEngine::quit, &app, &QGuiApplication::quit);

    const QString qml = qEnvironmentVariable("NAOMI_QML", app.applicationDirPath() + "/qml/Main.qml");
    engine.load(QUrl::fromLocalFile(qml));
    QQuickWindow *window = nullptr;
    for (QWindow *w : app.topLevelWindows())
        if ((window = qobject_cast<QQuickWindow *>(w)))
            break;
    if (!window)
        return 1;
    auto *compositor = qobject_cast<QWaylandCompositor *>(engine.rootObjects().value(0));
    apps.setCompositor(compositor);
    if (compositor) {
        (new QWaylandViewporter(compositor))->initialize();
        // касания — программам в самом начале кадра (как в main.cpp)
        QObject::connect(window, &QQuickWindow::beforeSynchronizing, compositor, [compositor] {
            wl_display_flush_clients(compositor->display());
        }, Qt::DirectConnection);
    }

    power.attach(window);
    stats.watch(compositor);
    MotionHold motion;
    if (!qEnvironmentVariableIsSet("NAOMI_NO_MOTION_HOLD"))
        motion.attach(window);   // ядра не засыпают, пока идут кадры (motion_hold.h)
    BeatGate beat;
    if (!qEnvironmentVariableIsSet("NAOMI_NO_BEAT"))
        beat.attach(window, compositor);   // кадр оболочки — по такту экрана, поток интерфейса не ждёт (beat_gate.h)
    if (!qEnvironmentVariableIsSet("NAOMI_NO_BOOST"))
        boostDisplayThreads(window);   // кадр экрану — вне очереди (thread_boost.h)
        boostMainThread(window);       // касания программе — вне очереди
    stats.attach(window);   // счёт кадров по окну: своего драйвера экрана здесь нет (frame_meter.h)
    if (trace)
        trace->attach(window);
    auto *unixSignals = new UnixSignals(&app);
    QObject::connect(unixSignals, &UnixSignals::terminate, &apps, &AppLauncher::closeAll);
    QObject::connect(&apps, &AppLauncher::allClosed, &app, &QGuiApplication::quit);
    QObject::connect(unixSignals, &UnixSignals::screenshot, window, [window] { takeScreenshot(window); });
    bool restart = false;
    QObject::connect(&stats, &DisplayStats::restartRequested, &apps, [&] {
        restart = true;
        apps.closeAll();
    });
    const int code = app.exec();
    return restart ? kRestartExitCode : code;
}

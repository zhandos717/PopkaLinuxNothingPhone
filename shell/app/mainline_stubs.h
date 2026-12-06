// Заглушки для сборки под mainline (Nothing Phone 1, Nura): объекты, которых на этом этапе нет, но к которым
// обращается QML телефона. Каждая заглушка уходит, когда переносится настоящая часть (docs/PORT.md).
#pragma once

#include <QFile>
#include <QHash>
#include <QObject>
#include <QProcess>
#include <QProcessEnvironment>
#include <QString>
#include <QVariantList>

// naomiStream — трансляция рабочего стола (shell/stream). Кодер Venus писался под Android-ядро; до переноса
// стол всегда «выключен» и экранов нет.
class StreamStub : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY changed)
    Q_PROPERTY(bool connected READ connected NOTIFY changed)
    Q_PROPERTY(bool desktop READ desktop NOTIFY changed)
    Q_PROPERTY(QString viewer READ viewer NOTIFY changed)
    Q_PROPERTY(QVariantList screens READ screens NOTIFY changed)
public:
    using QObject::QObject;
    bool enabled() const { return false; }
    void setEnabled(bool) {}
    bool connected() const { return false; }
    bool desktop() const { return false; }
    QString viewer() const { return {}; }
    QVariantList screens() const { return {}; }
    Q_INVOKABLE void forgetScreen(const QString &) {}
    Q_INVOKABLE void setScreenPosition(const QString &, int) {}
signals:
    void changed();
};

// naomiAndroid — Android (Waydroid) одним окном «во весь экран»: программа «android» оболочки. Список
// Android-приложений и их отдельные окна (android_apps.cpp) сюда не перенесены.
class AndroidStub : public QObject
{
    Q_OBJECT
    Q_PROPERTY(bool fullUi READ fullUi CONSTANT)   // Main.qml: окно Android — обычной программе «android»
public:
    // Сессия от прошлой оболочки видит её сокет Wayland привязанным файлом и нового не увидит: выключаем
    explicit AndroidStub(const QString &waylandSocket, QObject *parent = nullptr)
        : QObject(parent), m_socket(waylandSocket)
    {
        if (!QFile::exists(QStringLiteral("/var/lib/waydroid/waydroid.cfg")))
            return;
        m_stop = new QProcess(this);
        connect(m_stop, &QProcess::finished, this, [this] {
            m_stop->deleteLater();
            m_stop = nullptr;
            if (m_openAfterStop)
                open();
        });
        m_stop->start(QStringLiteral("/usr/bin/waydroid"), {QStringLiteral("session"), QStringLiteral("stop")});
    }
    bool fullUi() const { return true; }
    // окно Android рисует процесс контейнера, а не наш потомок: узнаём по cgroup
    Q_INVOKABLE bool isAndroid(qint64 pid)
    {
        if (pid <= 0)
            return false;
        const auto it = m_clients.constFind(pid);
        if (it != m_clients.cend())
            return *it;
        QFile f(QStringLiteral("/proc/%1/cgroup").arg(pid));
        const bool android = f.open(QIODevice::ReadOnly) && f.readAll().contains("lxc.payload.waydroid");
        m_clients.insert(pid, android);
        return android;
    }
    Q_INVOKABLE void window(QObject *, QObject *) {}
    // show-full-ui сам поднимает сессию, если её нет, и выходит
    Q_INVOKABLE bool open()
    {
        if (m_stop) {
            m_openAfterStop = true;
            return true;
        }
        m_openAfterStop = false;
        QProcess p;
        QProcessEnvironment env = QProcessEnvironment::systemEnvironment();
        env.insert(QStringLiteral("WAYLAND_DISPLAY"), m_socket);
        p.setProcessEnvironment(env);
        p.setProgram(QStringLiteral("/usr/bin/waydroid"));
        p.setArguments({QStringLiteral("show-full-ui")});
        return p.startDetached();
    }

private:
    QString m_socket;
    QHash<qint64, bool> m_clients;
    QProcess *m_stop = nullptr;
    bool m_openAfterStop = false;
};

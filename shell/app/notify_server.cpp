#include "notify_server.h"

#include <QDBusConnection>
#include <QDBusError>
#include <QLoggingCategory>

Q_LOGGING_CATEGORY(lcNotify, "naomi.notify")

NotifyServer::NotifyServer(QObject *parent)
    : QObject(parent)
{
}

bool NotifyServer::start()
{
    QDBusConnection bus = QDBusConnection::sessionBus();
    if (!bus.registerObject("/org/freedesktop/Notifications", this,
                            QDBusConnection::ExportScriptableSlots | QDBusConnection::ExportScriptableSignals)
        || !bus.registerService("org.freedesktop.Notifications")) {
        qCWarning(lcNotify, "не занять org.freedesktop.Notifications: %s", qPrintable(bus.lastError().message()));
        return false;
    }
    return true;
}

uint NotifyServer::Notify(const QString &appName, uint replacesId, const QString &, const QString &summary,
                          const QString &, const QStringList &, const QVariantMap &hints, int)
{
    const uint id = replacesId ? replacesId : m_next++;
    // «тихие» уведомления (прогресс загрузки и т. п.) кольцо не зажигают
    if (hints.value("transient").toBool() || hints.value("urgency", 1).toInt() == 0)
        return id;
    if (!replacesId)
        ++m_unread;
    m_lastApp = appName;
    m_lastSummary = summary;
    qCInfo(lcNotify, "уведомление от %s", qPrintable(appName));
    emit changed();
    return id;
}

void NotifyServer::CloseNotification(uint id)
{
    emit NotificationClosed(id, 3);
}

QStringList NotifyServer::GetCapabilities() const
{
    return {"body"};
}

QString NotifyServer::GetServerInformation(QString &vendor, QString &version, QString &specVersion) const
{
    vendor = "PopkaLinuxNothingPhone";
    version = "1";
    specVersion = "1.2";
    return "naomi-shell";
}

void NotifyServer::clear()
{
    if (m_unread == 0)
        return;
    m_unread = 0;
    emit changed();
}

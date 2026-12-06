// Уведомления программ (Telegram и другие): своя служба org.freedesktop.Notifications на сессионной шине. Phosh
// удалён, и без неё уведомления уходили в пустоту. Пока только счёт непрочитанных — его показывает кольцо у
// камеры (CameraRing.qml); сбрасывается, когда владелец включил экран.
#pragma once

#include <QObject>
#include <QStringList>
#include <QVariantMap>

class NotifyServer : public QObject
{
    Q_OBJECT
    Q_CLASSINFO("D-Bus Interface", "org.freedesktop.Notifications")
    Q_PROPERTY(int unread READ unread NOTIFY changed)
    Q_PROPERTY(QString lastApp READ lastApp NOTIFY changed)
    Q_PROPERTY(QString lastSummary READ lastSummary NOTIFY changed)

public:
    explicit NotifyServer(QObject *parent = nullptr);
    bool start();   // занять имя на сессионной шине

    int unread() const { return m_unread; }
    QString lastApp() const { return m_lastApp; }
    QString lastSummary() const { return m_lastSummary; }
    Q_INVOKABLE void clear();

public slots:
    Q_SCRIPTABLE uint Notify(const QString &appName, uint replacesId, const QString &appIcon, const QString &summary,
                             const QString &body, const QStringList &actions, const QVariantMap &hints,
                             int expireTimeout);
    Q_SCRIPTABLE void CloseNotification(uint id);
    Q_SCRIPTABLE QStringList GetCapabilities() const;
    Q_SCRIPTABLE QString GetServerInformation(QString &vendor, QString &version, QString &specVersion) const;

signals:
    void changed();
    Q_SCRIPTABLE void NotificationClosed(uint id, uint reason);
    Q_SCRIPTABLE void ActionInvoked(uint id, const QString &actionKey);

private:
    uint m_next = 1;
    int m_unread = 0;
    QString m_lastApp, m_lastSummary;
};

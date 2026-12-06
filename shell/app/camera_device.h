// Камера (docs/CAMERA.md): видоискатель и съёмка фото через libcamera. В QML — naomiCamera и элемент CameraView.
// Датчики телефона отдают «сырой» кадр (Байер); цветную картинку из него делает программная обработка libcamera
// (softISP) — своей у нас нет. Камера включена, только пока её просят (setActive): экран камеры открыт и горит.
// Вся работа с libcamera идёт в одном фоновом потоке (m_jobs), кадры приходят в потоке libcamera; оболочка не ждёт.
// Снимок — JPEG в ~/Pictures/Camera (IMG_ГГГГММДД_ЧЧММСС.jpg) с датой съёмки в EXIF; его подхватывает «Галерея».
#pragma once

#include <QImage>
#include <QMutex>
#include <QObject>
#include <QQuickItem>
#include <QSize>
#include <QString>
#include <QThreadPool>
#include <QUrl>

#include <atomic>
#include <functional>
#include <memory>

class CameraDevice : public QObject
{
    Q_OBJECT
    Q_PROPERTY(int count READ count NOTIFY listChanged)             // сколько камер нашлось
    Q_PROPERTY(int index READ index NOTIFY indexChanged)            // какая выбрана
    Q_PROPERTY(bool front READ front NOTIFY indexChanged)           // выбранная смотрит на владельца
    Q_PROPERTY(int backCount READ backCount NOTIFY listChanged)     // задних камер; они идут первыми, основная — нулевая
    Q_PROPERTY(bool active READ active NOTIFY activeChanged)        // идут кадры
    Q_PROPERTY(bool starting READ starting NOTIFY activeChanged)    // просили включить, кадров ещё нет
    Q_PROPERTY(bool shooting READ shooting NOTIFY shootingChanged)  // снимок делается
    Q_PROPERTY(int rotation READ rotation NOTIFY frameSizeChanged)  // на сколько градусов по часовой повернуть кадр
    Q_PROPERTY(QSize frameSize READ frameSize NOTIFY frameSizeChanged)   // кадр видоискателя (до поворота)
    Q_PROPERTY(QString error READ error NOTIFY errorChanged)        // код беды: "", "none", "busy", "fail"
    Q_PROPERTY(QUrl lastShot READ lastShot NOTIFY lastShotChanged)  // последний снимок этого запуска

public:
    explicit CameraDevice(QObject *parent = nullptr);
    ~CameraDevice() override;

    int count() const { return m_count; }
    int index() const { return m_index; }
    bool front() const { return m_front; }
    int backCount() const { return m_backCount; }
    bool active() const { return m_active; }
    bool starting() const { return m_wanted && !m_active && m_error.isEmpty(); }
    bool shooting() const { return m_shooting; }
    int rotation() const { return m_rotation; }
    QSize frameSize() const { return m_frameSize; }
    QString error() const { return m_error; }
    QUrl lastShot() const { return m_lastShot; }

    Q_INVOKABLE void setActive(bool on);   // включить или выключить камеру
    Q_INVOKABLE void shoot();              // снять фото
    Q_INVOKABLE void flip();               // задняя ↔ фронтальная
    Q_INVOKABLE void toggleWide();         // основная ↔ сверхширокая

    QImage takeFrame(quint64 *serial);     // последний кадр видоискателя (для CameraView; из потока рисования)

signals:
    void listChanged();
    void indexChanged();
    void activeChanged();
    void shootingChanged();
    void frameSizeChanged();
    void errorChanged();
    void lastShotChanged();
    void frameReady();                     // новый кадр видоискателя
    void shotSaved(const QString &path);
    void shotFailed();

private:
    void switchTo(int index);
    struct Private;
    std::unique_ptr<Private> d;
    QThreadPool m_jobs;                    // один поток: всё, что трогает libcamera
    int m_count = 0;
    int m_index = 0;
    int m_backCount = 0;
    int m_lastBack = 0;
    bool m_front = false;
    bool m_active = false;
    bool m_wanted = false;
    bool m_shooting = false;
    int m_rotation = 0;
    QSize m_frameSize;
    QString m_error;
    QUrl m_lastShot;

    void post(std::function<void()> ui);   // выполнить в потоке оболочки
};

// Видоискатель: рисует последний кадр камеры как есть (без поворота — его делает QML) во весь свой размер.
class CameraView : public QQuickItem
{
    Q_OBJECT
    Q_PROPERTY(CameraDevice *camera READ camera WRITE setCamera NOTIFY cameraChanged)

public:
    explicit CameraView(QQuickItem *parent = nullptr);
    CameraDevice *camera() const { return m_camera; }
    void setCamera(CameraDevice *c);

signals:
    void cameraChanged();

protected:
    QSGNode *updatePaintNode(QSGNode *old, UpdatePaintNodeData *) override;

private:
    CameraDevice *m_camera = nullptr;
    quint64 m_serial = 0;
};

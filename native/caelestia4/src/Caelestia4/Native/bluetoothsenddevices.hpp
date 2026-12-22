#pragma once

#include <QObject>
#include <QDBusServiceWatcher>
#include <QVariantMap>
#include <qqmlintegration.h>

namespace caelestia4::native {

// Device1.UUIDs and Adapter1.Address are not exposed by Quickshell.
class BluetoothSendDevices : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QVariantMap devices READ devices NOTIFY refreshed)
    Q_PROPERTY(bool powered READ powered NOTIFY refreshed)
    Q_PROPERTY(bool available READ available NOTIFY refreshed)

public:
    explicit BluetoothSendDevices(QObject* parent = nullptr);
    QVariantMap devices() const { return m_devices; }
    bool powered() const { return m_powered; }
    bool available() const { return m_available; }
    Q_INVOKABLE void refresh();
    Q_INVOKABLE void chooseFiles(const QString& title);

signals:
    void refreshed();
    void chosen(const QStringList& paths, const QString& error);

private slots:
    void response(uint result, const QVariantMap& options);

private:
    void finish(const QStringList& paths, const QString& error);
    bool subscribe(const QString& path);
    QVariantMap m_devices;
    bool m_powered = false;
    bool m_available = false;
    quint64 m_generation = 0;
    QString m_request;
    bool m_opened = false;
    QDBusServiceWatcher m_portal;
};

} // namespace caelestia4::native

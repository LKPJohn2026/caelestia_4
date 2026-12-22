#include "bluetoothsenddevices.hpp"

#include <QDBusConnection>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QUrl>
#include <QUuid>

namespace caelestia4::native {
using namespace Qt::StringLiterals;

namespace {
using Interfaces = QMap<QString, QVariantMap>;
using Objects = QMap<QDBusObjectPath, Interfaces>;
const auto portal = u"org.freedesktop.portal.Desktop"_s;
const auto requestInterface = u"org.freedesktop.portal.Request"_s;
const auto opp = u"00001105-0000-1000-8000-00805f9b34fb"_s;
}

BluetoothSendDevices::BluetoothSendDevices(QObject* parent) : QObject(parent) {
    qDBusRegisterMetaType<Interfaces>();
    qDBusRegisterMetaType<Objects>();
    // Only opening the chooser has a deadline. Browsing can take as long
    // as needed, but a restarted portal cannot answer the old request.
    m_portal.setWatchMode(QDBusServiceWatcher::WatchForOwnerChange);
    connect(&m_portal, &QDBusServiceWatcher::serviceOwnerChanged, this,
        [this](const QString&, const QString& oldOwner, const QString&) {
            if (!oldOwner.isEmpty() && !m_request.isEmpty())
                finish({}, m_opened ? QString{} : u"portal"_s);
        });
}

void BluetoothSendDevices::refresh() {
    const auto generation = ++m_generation;
    const auto call = QDBusMessage::createMethodCall(u"org.bluez"_s, u"/"_s,
        u"org.freedesktop.DBus.ObjectManager"_s, u"GetManagedObjects"_s);
    auto* watcher = new QDBusPendingCallWatcher(QDBusConnection::systemBus().asyncCall(call, 5000), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, generation](QDBusPendingCallWatcher* result) {
        result->deleteLater();
        if (generation != m_generation)
            return;
        QDBusPendingReply<Objects> reply = *result;
        m_available = !reply.isError();
        m_powered = false;
        m_devices.clear();
        const auto objects = reply.value();
        for (auto it = objects.cbegin(); it != objects.cend(); ++it) {
            if (it->value(u"org.bluez.Adapter1"_s).value(u"Powered"_s).toBool())
                m_powered = true;
            const auto device = it->value(u"org.bluez.Device1"_s);
            if (device.isEmpty() || device.value(u"Blocked"_s).toBool() ||
                !(device.value(u"Paired"_s).toBool() || device.value(u"Connected"_s).toBool()) ||
                !device.value(u"UUIDs"_s).toStringList().contains(opp, Qt::CaseInsensitive))
                continue;
            const auto adapter = objects.value(device.value(u"Adapter"_s).value<QDBusObjectPath>()).value(u"org.bluez.Adapter1"_s);
            const auto address = device.value(u"Address"_s).toString();
            const auto source = adapter.value(u"Address"_s).toString();
            if (!adapter.value(u"Powered"_s).toBool() || address.isEmpty() || source.isEmpty())
                continue;
            // Paired can describe a temporary secured link. Only a stored bond clears the warning.
            m_devices.insert(it.key().path(), QVariantMap{{u"source"_s, source}, {u"address"_s, address},
                {u"paired"_s, device.value(u"Bonded"_s).toBool()},
                {u"name"_s, device.value(u"Alias"_s, address).toString()}});
        }
        emit refreshed();
    });
}

bool BluetoothSendDevices::subscribe(const QString& path) {
    auto bus = QDBusConnection::sessionBus();
    const auto slot = SLOT(response(uint,QVariantMap));
    if (!m_request.isEmpty())
        bus.disconnect(portal, m_request, requestInterface, u"Response"_s, this, slot);
    m_request = path;
    return path.isEmpty() || bus.connect(portal, path, requestInterface, u"Response"_s, this, slot);
}

void BluetoothSendDevices::chooseFiles(const QString& title) {
    if (!m_request.isEmpty())
        return;
    auto bus = QDBusConnection::sessionBus();
    const auto token = u"send"_s + QUuid::createUuid().toString(QUuid::Id128);
    // Subscribe before OpenFile so a fast portal response cannot be missed.
    const auto path = u"/org/freedesktop/portal/desktop/request/"_s +
        bus.baseService().mid(1).replace(u'.', u'_') + u'/' + token;
    if (!bus.isConnected() || !subscribe(path)) {
        finish({}, u"portal"_s);
        return;
    }
    m_portal.setConnection(bus);
    m_portal.addWatchedService(portal);
    auto call = QDBusMessage::createMethodCall(portal, u"/org/freedesktop/portal/desktop"_s,
        u"org.freedesktop.portal.FileChooser"_s, u"OpenFile"_s);
    call << QString{} << title << QVariantMap{{u"handle_token"_s, token}, {u"multiple"_s, true}};
    auto* watcher = new QDBusPendingCallWatcher(bus.asyncCall(call, 15000), this);
    connect(watcher, &QDBusPendingCallWatcher::finished, this, [this, path](QDBusPendingCallWatcher* result) {
        result->deleteLater();
        if (path != m_request)
            return;
        QDBusPendingReply<QDBusObjectPath> reply = *result;
        if (reply.isError() || (reply.value().path() != path && !subscribe(reply.value().path())))
            finish({}, u"portal"_s);
        else
            m_opened = true;
    });
}

void BluetoothSendDevices::response(uint result, const QVariantMap& options) {
    if (m_request.isEmpty())
        return;
    if (result != 0) {
        // Wormhole can quit on window close. The portal then reports
        // "other" (2), even though OpenFile already succeeded.
        finish({}, result == 1 || (result == 2 && m_opened) ? QString{} : u"portal"_s);
        return;
    }
    QStringList paths;
    for (const auto& uri : options.value(u"uris"_s).toStringList()) {
        const QUrl url(uri, QUrl::StrictMode);
        const auto path = url.toLocalFile();
        if (!url.isValid() || !url.isLocalFile() || !url.authority().isEmpty() || url.hasQuery() ||
            url.hasFragment() || !path.startsWith(u'/') || path.contains(QChar::Null) ||
            path.contains(QChar::ReplacementCharacter)) {
            finish({}, u"file"_s);
            return;
        }
        paths << path;
    }
    finish(paths, paths.isEmpty() ? u"file"_s : QString{});
}

void BluetoothSendDevices::finish(const QStringList& paths, const QString& error) {
    m_opened = false;
    m_portal.removeWatchedService(portal);
    subscribe({});
    emit chosen(paths, error);
}
} // namespace caelestia4::native

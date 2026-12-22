#include "bluetoothagent.hpp"

#include <QDBusConnectionInterface>
#include <QDBusPendingCallWatcher>
#include <QDBusVirtualObject>
#include <QUuid>

namespace caelestia4::native {

using namespace Qt::StringLiterals;

namespace {

const auto bluez = u"org.bluez"_s;
const auto rejected = u"org.bluez.Error.Rejected"_s;
const auto canceled = u"org.bluez.Error.Canceled"_s;

QDBusMessage managerCall(const QString& owner, const QString& method, const QString& path) {
    auto call = QDBusMessage::createMethodCall(owner, u"/org/bluez"_s, u"org.bluez.AgentManager1"_s, method);
    call << QVariant::fromValue(QDBusObjectPath(path));
    return call;
}

// Keep the wire signatures and introspection in one place. No QObject properties or
// QML answer methods should be callable from the system bus.
struct Method {
    QString name;
    QString in;
    QString out;
};

const Method methods[] = {
    { u"Release"_s, {}, {} },
    { u"Cancel"_s, {}, {} },
    { u"RequestPinCode"_s, u"o"_s, u"s"_s },
    { u"RequestPasskey"_s, u"o"_s, u"u"_s },
    { u"DisplayPinCode"_s, u"os"_s, {} },
    { u"DisplayPasskey"_s, u"ouq"_s, {} },
    { u"RequestConfirmation"_s, u"ou"_s, {} },
    { u"RequestAuthorization"_s, u"o"_s, {} },
    { u"AuthorizeService"_s, u"os"_s, {} },
};

} // namespace

class AgentEndpoint final : public QDBusVirtualObject {
public:
    explicit AgentEndpoint(BluetoothAgent* agent)
        : QDBusVirtualObject(agent)
        , m_agent(agent) {}

    QString introspect(const QString&) const override {
        QString xml = u"<interface name=\"org.bluez.Agent1\">"_s;
        for (const auto& method : methods) {
            xml += u"<method name=\"%1\">"_s.arg(method.name);
            for (const auto type : method.in)
                xml += u"<arg direction=\"in\" type=\"%1\"/>"_s.arg(type);
            for (const auto type : method.out)
                xml += u"<arg direction=\"out\" type=\"%1\"/>"_s.arg(type);
            xml += u"</method>"_s;
        }
        return xml + u"</interface>"_s;
    }

    bool handleMessage(const QDBusMessage& call, const QDBusConnection&) override {
        if (call.interface() != u"org.bluez.Agent1")
            return false;
        for (const auto& method : methods) {
            if (call.member() == method.name && call.signature() == method.in)
                return m_agent->handle(call);
        }
        return false;
    }

private:
    BluetoothAgent* m_agent;
};

BluetoothAgent::BluetoothAgent(QObject* parent)
    : QObject(parent)
    , m_endpoint(new AgentEndpoint(this))
    , m_path(u"/org/caelestia4/agent/"_s + QUuid::createUuid().toString(QUuid::Id128)) {
    m_timeout.setSingleShot(true);
    m_timeout.setTimerType(Qt::PreciseTimer);
    connect(&m_timeout, &QTimer::timeout, this, [this] {
        if (!m_local && !m_request.isEmpty())
            refuse(displayOnly() ? QDBusMessage{} : m_pending.createErrorReply(canceled, QString{}));
        else
            cancel();
    });
    m_watcher.setWatchMode(QDBusServiceWatcher::WatchForOwnerChange);
    connect(&m_watcher, &QDBusServiceWatcher::serviceOwnerChanged, this,
        [this](const QString&, const QString&, const QString& owner) {
            if (m_enabled && m_bus)
                changeOwner(owner);
        });
}

BluetoothAgent::~BluetoothAgent() {
    blockSignals(true);
    cancelPairing(m_pairPath);
    stop();
}

void BluetoothAgent::setEnabled(bool enabled) {
    if (m_enabled == enabled)
        return;
    if (enabled) {
        // Agent1 and Device1.Pair must share the same unique bus name.
        m_bus.emplace(QDBusConnection::systemBus());
        if (!m_bus->isConnected() || !m_bus->registerVirtualObject(m_path, m_endpoint)) {
            m_bus.reset();
            return;
        }
        m_enabled = true;
        m_watcher.setConnection(*m_bus);
        m_watcher.addWatchedService(bluez);
        changeOwner(m_bus->interface()->serviceOwner(bluez).value());
    } else {
        stop();
    }
    emit enabledChanged();
}

void BluetoothAgent::stop() {
    if (!m_bus)
        return;
    // Clear internal state before notifying QML, whose handlers can re-enable us.
    const bool hadRequest = !m_request.isEmpty();
    const bool wasRegistered = m_registered;
    m_enabled = false;
    m_registered = false;
    ++m_generation;
    {
        const QSignalBlocker blocker(this);
        cancel();
    }
    m_watcher.removeWatchedService(bluez);
    m_bus->unregisterObject(m_path);
    // Queue unregister even during registration. Both messages use the same
    // connection and path, so a reload cannot strand a late registration.
    if (!m_owner.isEmpty())
        m_bus->send(managerCall(m_owner, u"UnregisterAgent"_s, m_path));
    m_owner.clear();
    m_bus.reset();
    if (hadRequest)
        emit requestChanged();
    if (wasRegistered)
        emit registeredChanged();
}

void BluetoothAgent::changeOwner(const QString& owner) {
    if (owner == m_owner)
        return;
    const auto generation = ++m_generation;
    m_registered = false;
    cancel();
    if (generation != m_generation)
        return;
    m_owner = owner;
    if (!owner.isEmpty())
        registerAgent(3);
    emit registeredChanged();
}

void BluetoothAgent::registerAgent(int retries) {
    const auto generation = m_generation;
    auto call = managerCall(m_owner, u"RegisterAgent"_s, m_path);
    call << u"KeyboardDisplay"_s;
    auto* pending = new QDBusPendingCallWatcher(m_bus->asyncCall(call), this);
    connect(pending, &QDBusPendingCallWatcher::finished, this,
        [this, generation, retries](QDBusPendingCallWatcher* result) {
            result->deleteLater();
            if (generation != m_generation)
                return;
            // During hot reload two engines can briefly share the same bus name.
            // Let the old engine unregister its own path. Never take over its requests.
            if (retries && result->error().name() == u"org.bluez.Error.AlreadyExists") {
                QTimer::singleShot(500, this, [this, generation, retries] {
                    if (generation == m_generation)
                        registerAgent(retries - 1);
                });
            } else if (!result->isError()) {
                m_registered = true;
                emit registeredChanged();
            }
        });
}

// Nexus can initiate pairing even when a different agent handles prompts.
// Keep the original owner for CancelPairing so a restart cannot redirect it.
bool BluetoothAgent::pairDevice(const QString& path) {
    if (!m_pairPath.isEmpty() || !path.startsWith(u"/org/bluez/"))
        return false;
    const auto bus = QDBusConnection::systemBus();
    if (!bus.isConnected())
        return false;
    const auto owner = bus.interface()->serviceOwner(bluez).value();
    if (owner.isEmpty())
        return false;
    m_pairOwner = owner;
    m_pairPath = path;
    const auto generation = ++m_pairGeneration;
    const auto call = QDBusMessage::createMethodCall(owner, path, u"org.bluez.Device1"_s, u"Pair"_s);
    // The default D-Bus timeout expires while a keyboard is still accepting digits.
    auto* pending = new QDBusPendingCallWatcher(bus.asyncCall(call, 90000), this);
    connect(pending, &QDBusPendingCallWatcher::finished, this, [this, generation, path](QDBusPendingCallWatcher* result) {
        result->deleteLater();
        if (generation != m_pairGeneration)
            return;
        // Only a timeout can leave our call outstanding. InProgress, for
        // example, can refer to a pairing that belongs to another client.
        const auto error = result->error();
        if (error.type() == QDBusError::NoReply || error.type() == QDBusError::Timeout ||
            error.type() == QDBusError::TimedOut || error.name() == u"org.bluez.Error.AuthenticationTimeout")
            cancelPairing(path);
        else {
            m_pairPath.clear();
            m_pairOwner.clear();
        }
        emit pairFinished(path, !result->isError());
    });
    return true;
}

void BluetoothAgent::cancelPairing(const QString& path) {
    if (path.isEmpty() || path != m_pairPath)
        return;
    // A late reply must not finish a newer attempt, even on the same path.
    ++m_pairGeneration;
    QDBusConnection::systemBus().send(
        QDBusMessage::createMethodCall(m_pairOwner, path, u"org.bluez.Device1"_s, u"CancelPairing"_s));
    m_pairPath.clear();
    m_pairOwner.clear();
}

bool BluetoothAgent::paused() const {
    return m_rejects >= 3 && !m_window.hasExpired(30000);
}

void BluetoothAgent::setLocked(bool locked) {
    if (m_locked == locked)
        return;
    m_locked = locked;
    if (locked)
        cancel();
    emit lockedChanged();
}

bool BluetoothAgent::displayOnly() const {
    return m_request.value(u"method"_s).toString().startsWith(u"Display");
}

void BluetoothAgent::watchDevice(bool on) {
    const auto path = m_request.value(u"device"_s).toString();
    const auto iface = u"org.freedesktop.DBus.Properties"_s;
    const auto signal = u"PropertiesChanged"_s;
    const auto slot = SLOT(deviceChanged(QString, QVariantMap, QStringList, QDBusMessage));
    if (on)
        m_bus->connect(m_owner, path, iface, signal, this, slot);
    else
        m_bus->disconnect(m_owner, path, iface, signal, this, slot);
}

void BluetoothAgent::deviceChanged(
    const QString& interface, const QVariantMap& changed, const QStringList&, const QDBusMessage& signal) {
    if (interface != u"org.bluez.Device1" || signal.service() != m_owner || !displayOnly() ||
        signal.path() != m_request.value(u"device"_s).toString())
        return;
    if (changed.value(u"Paired"_s).toBool())
        cancel();
    else if (!changed.value(u"Connected"_s, true).toBool())
        cancel(true);
}

void BluetoothAgent::finish(const QDBusMessage& response) {
    m_timeout.stop();
    if (displayOnly())
        watchDevice(false);
    else
        m_bus->send(response);
    m_pending = {};
    m_request.clear();
    emit requestChanged();
}

void BluetoothAgent::cancel(bool peerEnded) {
    if (m_request.isEmpty())
        return;
    const auto response = displayOnly() ? QDBusMessage{} : m_pending.createErrorReply(canceled, QString{});
    // BlueZ can send both a disconnect and Cancel. Clearing the request
    // on the first event prevents charging the same attempt twice.
    if (peerEnded && !m_local)
        refuse(response, true);
    else
        finish(response);
}

void BluetoothAgent::markLocal(const QString& token) {
    if (!token.isEmpty() && token == m_request.value(u"token"_s).toString())
        m_local = true;
}

void BluetoothAgent::cancelLocal(const QString& token) {
    if (m_local && !token.isEmpty() && token == m_request.value(u"token"_s).toString())
        cancel();
}

void BluetoothAgent::refuse(const QDBusMessage& response, bool silent) {
    if (m_request.value(u"method"_s) == u"AuthorizeService"_s) {
        finish(response);
        if (!silent)
            emit serviceRefused();
        return;
    }
    if (m_local) {
        finish(response);
        emit pairingRefused();
        return;
    }
    m_window.start();
    ++m_rejects;
    finish(response);
    if (m_rejects >= 3)
        emit pairingPaused();
    else if (!silent)
        emit pairingRefused();
}

bool BluetoothAgent::handle(const QDBusMessage& call) {
    call.setDelayedReply(true);
    const auto reject = [&] {
        m_bus->send(call.createErrorReply(rejected, QString{}));
        return true;
    };
    if (!m_bus)
        return false;
    if (!m_registered || call.service() != m_owner)
        return reject();

    const auto method = call.member();
    if (method == u"Release" || method == u"Cancel") {
        m_bus->send(call.createReply());
        if (method == u"Release")
            changeOwner({});
        else
            cancel(true);
        return true;
    }
    const auto args = call.arguments();
    const auto path = args.first().value<QDBusObjectPath>().path();
    // A peer's cooldown must not block a Nexus click. Limit the exception
    // to the device and daemon of the still-outstanding Device1.Pair call.
    const bool local = method != u"AuthorizeService" && path == m_pairPath && call.service() == m_pairOwner;
    if (m_locked || (!local && method != u"AuthorizeService" && paused()))
        return reject();

    const bool display = method.startsWith(u"Display");
    // Never replace a pending consent reply. A display has already been
    // acknowledged and can be superseded even if BlueZ omitted Cancel.
    const bool sameDevice = path == m_request.value(u"device"_s).toString();
    if (!m_request.isEmpty() && (!displayOnly() || (!display && sameDevice)))
        return reject();

    QVariantMap request{ { u"method"_s, method }, { u"device"_s, path } };
    if (method == u"DisplayPasskey" || method == u"RequestConfirmation") {
        if (args[1].toUInt() > 999999)
            return reject();
        request.insert(u"code"_s, QString::number(args[1].toUInt()).rightJustified(6, u'0'));
        if (display)
            request.insert(u"entered"_s, args[2].toUInt());
    } else if (method == u"DisplayPinCode") {
        request.insert(u"code"_s, args[1]);
    } else if (method == u"AuthorizeService") {
        request.insert(u"uuid"_s, args[1]);
    }

    const bool update = display && sameDevice && method == m_request.value(u"method"_s).toString() &&
                        request.value(u"code"_s) == m_request.value(u"code"_s);
    const auto entered = request.value(u"entered"_s).toUInt();
    if (method == u"DisplayPasskey")
        request.insert(u"hasProgress"_s, entered > 0 || (update && m_request.value(u"hasProgress"_s).toBool()));
    if (!update) {
        if (displayOnly())
            watchDevice(false);
        m_local = local;
        // Measure inactivity between requests, not time spent waiting for
        // input. Three consecutive 20 s timeouts must still trigger a pause.
        if (m_window.isValid() && m_window.hasExpired(30000))
            m_rejects = 0;
    }
    const bool progress = entered > m_request.value(u"entered"_s).toUInt();
    request.insert(u"token"_s, update ? m_request.value(u"token"_s) : QUuid::createUuid().toString());
    m_request = request;
    if (display) {
        // These are progress notifications. Acknowledge receipt only, never consent.
        if (!update)
            watchDevice(true);
        m_bus->send(call.createReply());
    } else {
        m_pending = call;
    }
    if (!update || progress)
        m_timeout.start(display ? 60000 : 20000);
    emit requestChanged();
    return true;
}

bool BluetoothAgent::answer(const QString& token, bool accept, const QString& input) {
    if (m_locked || m_request.isEmpty() || displayOnly() || token != m_request.value(u"token"_s).toString())
        return false;
    if (!accept) {
        refuse(m_pending.createErrorReply(rejected, QString{}));
        return true;
    }
    const auto method = m_pending.member();
    auto reply = m_pending.createReply();
    if (method == u"RequestPinCode") {
        if (input.isEmpty() || input.toUtf8().size() > 16 || input.contains(QChar::Null))
            return false;
        reply << input;
    } else if (method == u"RequestPasskey") {
        if (input.isEmpty() || input.size() > 6)
            return false;
        for (const auto digit : input)
            if (digit < u'0' || digit > u'9')
                return false;
        reply << input.toUInt();
    }
    finish(reply);
    return true;
}

} // namespace caelestia4::native

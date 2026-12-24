#include "bluetoothagent.hpp"
#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCall>
#include <memory>
#include <QDBusVirtualObject>
#include <QElapsedTimer>
#include <QThread>
#include <cstdio>
#include <cstdlib>

using caelestia4::native::BluetoothAgent;

// Avoid printing D-Bus payloads, even on failure.
#define CHECK(condition) do { if (!(condition)) { \
    std::fprintf(stderr, "bt-agent: check failed at line %d\n", __LINE__); std::exit(1); \
} } while (false)

template<typename Predicate>
void waitFor(Predicate ready, int line, int ms = 15000) {
    QElapsedTimer timer;
    timer.start();
    while (!ready()) {
        if (timer.elapsed() > ms) {
            std::fprintf(stderr, "bt-agent: timeout at line %d\n", line);
            std::exit(1);
        }
        QCoreApplication::processEvents();
        QThread::msleep(2);
    }
}

#define WAIT(condition) waitFor([&] { return (condition); }, __LINE__)

struct BlueZ : QDBusVirtualObject {
    QString client, path;
    int registrations = 0, removals = 0;
    bool busy = false;
    const QString devicePath = "/org/bluez/hci0/dev_AA_BB_CC_DD_EE_FF";
    QList<QDBusMessage> pairs;
    int cancels = 0;

    QString introspect(const QString&) const override { return {}; }
    bool handleMessage(const QDBusMessage& call, const QDBusConnection& bus) override {
        if (call.interface() == "org.bluez.Device1") {
            CHECK(call.path() == devicePath && call.signature().isEmpty());
            CHECK(call.service() == QDBusConnection::systemBus().baseService());
            if (call.member() == "Pair") {
                call.setDelayedReply(true);
                pairs.append(call);
                return true;
            }
            CHECK(call.member() == "CancelPairing");
            ++cancels;
            return bus.send(call.createReply());
        }
        if (call.interface() != "org.bluez.AgentManager1")
            return false;
        auto args = call.arguments();
        if (call.member() == "RegisterAgent") {
            CHECK(call.signature() == "os" && args[1].toString() == "KeyboardDisplay");
            if (busy) {
                busy = false;
                return bus.send(call.createErrorReply("org.bluez.Error.AlreadyExists", QString{}));
            }
            client = call.service();
            path = args.first().value<QDBusObjectPath>().path();
            ++registrations;
        } else {
            // Any RequestDefaultAgent call fails this test.
            CHECK(call.member() == "UnregisterAgent" && call.service() == client);
            CHECK(call.signature() == "o" && args.first().value<QDBusObjectPath>().path() == path);
            ++removals;
        }
        return bus.send(call.createReply());
    }

    QDBusPendingCall send(const QDBusConnection& bus, const QString& method, QVariantList args = {}) {
        auto message = QDBusMessage::createMethodCall(client, path, "org.bluez.Agent1", method);
        message.setArguments(args);
        return bus.asyncCall(message, 30000);
    }
};

QDBusMessage finish(QDBusPendingCall call, const QString& error = {}) {
    WAIT(call.isFinished());
    if (error.isEmpty())
        CHECK(call.reply().type() == QDBusMessage::ReplyMessage);
    else
        CHECK(call.reply().errorName() == "org.bluez.Error." + error);
    return call.reply();
}

// Two runs side by side (run.sh), each on a bus of its own: "slow-pair" is the start with BlueZ's reply held back for
// 27 s, and "rest" is everything, with that reply given at once.
int main(int argc, char** argv) {
    CHECK(argc == 2 && (!qstrcmp(argv[1], "slow-pair") || !qstrcmp(argv[1], "rest")));
    const bool slowPair = !qstrcmp(argv[1], "slow-pair");
    CHECK(!qEnvironmentVariableIsEmpty("DBUS_SYSTEM_BUS_ADDRESS"));
    CHECK(qgetenv("DBUS_SYSTEM_BUS_ADDRESS") == qgetenv("DBUS_SESSION_BUS_ADDRESS"));
    QCoreApplication app(argc, argv);
    auto bus = QDBusConnection::connectToBus(QDBusConnection::SystemBus, "fake-bluez");
    auto other = QDBusConnection::connectToBus(QDBusConnection::SystemBus, "other");
    BlueZ manager;
    CHECK(bus.registerVirtualObject("/org/bluez", &manager));
    CHECK(bus.registerVirtualObject(manager.devicePath, &manager));
    CHECK(bus.registerService("org.bluez"));
    const auto device = QVariant::fromValue(QDBusObjectPath("/org/bluez/hci0/dev_test"));
    auto send = [&](const QString& method, QVariantList args = {}) {
        return manager.send(bus, method, args);
    };
    auto agent = std::make_unique<BluetoothAgent>();
    CHECK(!agent->registered() && !agent->enabled());
    // Pairing does not require registering Agent1. Keep a BlueZ reply
    // pending across the default D-Bus timeout that used to lose keyboards.
    const auto path = manager.devicePath;
    QList<bool> results;
    QObject::connect(agent.get(), &BluetoothAgent::pairFinished, [&](const QString& key, bool success) {
        CHECK(key == path);
        results.append(success);
    });
    CHECK(agent->pairDevice(path));
    WAIT(manager.pairs.size() == 1);
    CHECK(manager.registrations == 0 && !agent->registered());
    if (slowPair) {
        QElapsedTimer slow;
        slow.start();
        waitFor([&] { return !results.isEmpty() || slow.elapsed() >= 27000; }, __LINE__, 30000);
    }
    CHECK(results.isEmpty() && manager.cancels == 0);
    CHECK(bus.send(manager.pairs.first().createReply()));
    WAIT(results.size() == 1);
    CHECK(results.first() && !agent->enabled() && manager.registrations == 0);
    if (slowPair)
        return 0;

    manager.busy = true; // Previous engine has not yet unregistered.
    agent->setEnabled(true);
    WAIT(agent->registered());
    CHECK(manager.registrations == 1 && manager.client == QDBusConnection::systemBus().baseService());
    // Abandon only the current device. A late success for the abandoned
    // attempt must not complete a retry at the same path.
    CHECK(agent->pairDevice(path));
    WAIT(manager.pairs.size() == 2);
    CHECK(manager.pairs.last().service() == manager.client);
    agent->cancelPairing("/org/bluez/hci0/dev_00_11_22_33_44_55");
    CHECK(!agent->pairDevice(path));
    agent->cancelPairing(path);
    WAIT(manager.cancels == 1);
    CHECK(agent->pairDevice(path));
    WAIT(manager.pairs.size() == 3);
    CHECK(bus.send(manager.pairs.at(1).createReply()));
    CHECK(bus.send(manager.pairs.last().createErrorReply("org.bluez.Error.AuthenticationFailed", QString{})));
    WAIT(results.size() == 2);
    CHECK(!results.last() && manager.cancels == 1);
    CHECK(agent->pairDevice(path));
    WAIT(manager.pairs.size() == 4);
    CHECK(bus.send(manager.pairs.last().createErrorReply("org.bluez.Error.AuthenticationTimeout", QString{})));
    WAIT(results.size() == 3 && manager.cancels == 2);
    CHECK(!results.last());

    finish(send("RequestAuthorization", {device}), "Rejected");
    CHECK(agent->request().isEmpty());
    agent->setLocked(false);
    auto spoof = manager.send(other, "RequestAuthorization", {device});
    WAIT(spoof.isFinished());
    CHECK(spoof.isError() && agent->request().isEmpty());

    auto token = [&] { return agent->request().value("token").toString(); };
    auto pending = [&](const QString& method, QVariantList args) {
        auto call = send(method, args);
        WAIT(agent->request().value("method").toString() == method);
        CHECK(!token().isEmpty() && !call.isFinished());
        return call;
    };

    finish(send("RequestConfirmation", {device, 1000000u}), "Rejected");
    CHECK(agent->request().isEmpty());
    auto confirm = pending("RequestConfirmation", {device, 42u});
    const auto old = token();
    CHECK(agent->request().value("code").toString() == QString::number(42).rightJustified(6, '0'));
    finish(send("RequestAuthorization", {device}), "Rejected");
    CHECK(token() == old && !confirm.isFinished());
    CHECK(agent->answer(old, true, {}));
    CHECK(finish(confirm).signature().isEmpty());
    CHECK(!agent->answer(old, true, {}));

    auto key = pending("RequestPasskey", {device});
    CHECK(!agent->answer(old, true, {}));
    CHECK(!agent->answer(token(), true, "invalid"));
    CHECK(!agent->answer(token(), true, QString(7, '1')));
    CHECK(agent->answer(token(), true, QString::number(42).rightJustified(6, '0')));
    auto reply = finish(key);
    CHECK(reply.signature() == "u" && reply.arguments().first().toUInt() == 42);
    auto pin = pending("RequestPinCode", {device});
    CHECK(!agent->answer(token(), true, {}));
    CHECK(!agent->answer(token(), true, QString(17, 'a')));
    const QString pinText = QString::number(7).rightJustified(4, '0');
    CHECK(agent->answer(token(), true, pinText));
    reply = finish(pin);
    CHECK(reply.signature() == "s" && reply.arguments().first().toString() == pinText);

    finish(send("DisplayPasskey", {device, 42u, QVariant::fromValue(quint16(0))}));
    const auto display = token();
    CHECK(!display.isEmpty() && !agent->answer(display, true, {}));
    auto* deadline = agent->findChild<QTimer*>();
    CHECK(deadline && deadline->interval() >= 60000 && !agent->request().value("hasProgress").toBool());
    const auto second = QVariant::fromValue(QDBusObjectPath("/org/bluez/hci0/dev_second"));
    const auto disconnectDevice = [&](const QVariant& dev) {
        auto signal = QDBusMessage::createSignal(dev.value<QDBusObjectPath>().path(),
                                                "org.freedesktop.DBus.Properties", "PropertiesChanged");
        signal << QString("org.bluez.Device1") << QVariantMap{{"Connected", false}} << QStringList{};
        CHECK(bus.send(signal));
    };
    finish(send("DisplayPasskey", {device, 42u, QVariant::fromValue(quint16(2))}));
    CHECK(token() == display && agent->request().value("entered").toUInt() == 2);
    deadline->start(5000);
    finish(send("DisplayPasskey", {device, 77u, QVariant::fromValue(quint16(0))}));
    CHECK(display != token() && deadline->remainingTime() > 55000 && !agent->request().value("hasProgress").toBool());
    deadline->start(5000);
    const auto replacement = token();
    finish(send("DisplayPasskey", {second, 77u, QVariant::fromValue(quint16(0))}));
    CHECK(token() != replacement && deadline->remainingTime() > 55000);
    CHECK(agent->request().value("device").toString() == second.value<QDBusObjectPath>().path());
    const auto keyboard = token();
    disconnectDevice(device);
    finish(send("DisplayPasskey", {second, 77u, QVariant::fromValue(quint16(1))}));
    CHECK(agent->request().value("hasProgress").toBool());
    CHECK(keyboard == token());
    finish(send("DisplayPasskey", {second, 77u, QVariant::fromValue(quint16(0))}));
    CHECK(keyboard == token() && agent->request().value("hasProgress").toBool());
    agent->markLocal(keyboard);
    disconnectDevice(second);
    WAIT(agent->request().isEmpty());
    finish(send("DisplayPinCode", {device, pinText}));
    CHECK(agent->request().value("code").toString() == pinText && deadline->interval() >= 60000);
    auto paired = QDBusMessage::createSignal(device.value<QDBusObjectPath>().path(),
                                             "org.freedesktop.DBus.Properties", "PropertiesChanged");
    paired << QString("org.bluez.Device1") << QVariantMap{{"Paired", true}} << QStringList{};
    CHECK(bus.send(paired));
    WAIT(agent->request().isEmpty());
    // A stale display cannot block a different device's consent request.
    finish(send("DisplayPinCode", {second, pinText}));
    auto consent = pending("RequestAuthorization", {device});
    CHECK(deadline->interval() == 20000);
    agent->markLocal(token());
    disconnectDevice(second);
    finish(send("Cancel"));
    finish(consent, "Canceled");
    consent = pending("RequestAuthorization", {device});
    agent->setLocked(true);
    finish(consent, "Canceled");
    CHECK(agent->request().isEmpty());
    agent->setLocked(false);

    CHECK(bus.unregisterService("org.bluez"));
    WAIT(!agent->registered());
    CHECK(other.registerVirtualObject("/org/bluez", &manager));
    CHECK(other.registerVirtualObject(manager.devicePath, &manager));
    CHECK(other.registerService("org.bluez"));
    WAIT(agent->registered() && manager.registrations == 2);
    auto stale = send("RequestAuthorization", {device});
    WAIT(stale.isFinished());
    CHECK(stale.isError() && agent->request().isEmpty());
    const QString uuid = "0000110b-0000-1000-8000-00805f9b34fb";
    int services = 0;
    QObject::connect(agent.get(), &BluetoothAgent::serviceRefused, [&] { ++services; });
    for (int i = 0; i < 3; ++i) {
        auto service = manager.send(other, "AuthorizeService", {device, uuid});
        WAIT(agent->request().value("uuid").toString() == uuid);
        CHECK(agent->answer(token(), false, {}));
        finish(service, "Rejected");
    }
    CHECK(services == 3 && !agent->paused());

    // Local refusals do not charge the peer throttle.
    const auto selected = QVariant::fromValue(QDBusObjectPath(path));
    for (int i = 0; i < 3; ++i) {
        CHECK(agent->pairDevice(path));
        auto localRequest = manager.send(other, "RequestAuthorization", {selected});
        WAIT(!token().isEmpty());
        CHECK(agent->answer(token(), false, {}));
        finish(localRequest, "Rejected");
        agent->cancelPairing(path);
    }
    CHECK(!agent->paused());
    for (int i = 0; i < 3; ++i) {
        auto rejected = manager.send(other, "RequestAuthorization", {device});
        WAIT(!token().isEmpty());
        CHECK(agent->answer(token(), false, {}));
        finish(rejected, "Rejected");
    }
    finish(manager.send(other, "RequestAuthorization", {device}), "Rejected");
    CHECK(agent->request().isEmpty() && agent->paused());

    // A pause allows only our own pending Pair's device and BlueZ owner.
    CHECK(agent->pairDevice(path));
    finish(manager.send(other, "RequestAuthorization", {device}), "Rejected");
    finish(manager.send(bus, "RequestAuthorization", {selected}), "Rejected");
    auto localRequest = manager.send(other, "RequestAuthorization", {selected});
    WAIT(!token().isEmpty());
    CHECK(agent->answer(token(), true, {}));
    finish(localRequest);
    agent->cancelPairing(path);
    CHECK(agent->paused());
    finish(manager.send(other, "RequestAuthorization", {selected}), "Rejected");
    agent.reset();
    WAIT(manager.removals == 1);
    agent = std::make_unique<BluetoothAgent>();
    agent->setLocked(false);
    agent->setEnabled(true);
    WAIT(agent->registered());
    auto reload = manager.send(other, "RequestAuthorization", {device});
    WAIT(!token().isEmpty());
    agent.reset();
    finish(reload, "Canceled");
    WAIT(manager.removals == 2);

    // Exercise the real deadline. A D-Bus NoReply timeout does not count as cancellation.
    agent = std::make_unique<BluetoothAgent>();
    agent->setLocked(false);
    agent->setEnabled(true);
    WAIT(agent->registered());
    deadline = agent->findChild<QTimer*>();
    int refused = 0, paused = 0;
    QObject::connect(agent.get(), &BluetoothAgent::pairingRefused, [&] { ++refused; });
    QObject::connect(agent.get(), &BluetoothAgent::pairingPaused, [&] { ++paused; });
    // Losing a device clears only its own local request, without a strike.
    finish(manager.send(other, "DisplayPasskey", {device, 42u, QVariant::fromValue(quint16(0))}));
    const auto lost = token();
    agent->cancelLocal(lost);
    CHECK(!lost.isEmpty() && token() == lost);
    agent->markLocal(lost);
    agent->cancelLocal(lost);
    CHECK(token().isEmpty());
    auto removed = manager.send(other, "RequestPinCode", {device});
    WAIT(!token().isEmpty());
    agent->markLocal(token());
    agent->cancelLocal(lost);
    CHECK(!token().isEmpty());
    agent->cancelLocal(token());
    finish(removed, "Canceled");
    CHECK(!refused && !paused);

    // A local timeout is not a strike. Only the current token may claim a request.
    auto local = manager.send(other, "RequestPasskey", {device});
    WAIT(!token().isEmpty());
    CHECK(deadline && deadline->interval() == 20000);
    const auto localToken = token();
    agent->markLocal(localToken);
    deadline->start(1);
    finish(local, "Canceled");
    CHECK(!refused && !paused);
    auto timed = manager.send(other, "RequestAuthorization", {device});
    WAIT(!token().isEmpty());
    agent->markLocal(localToken);
    CHECK(deadline->interval() == 20000);
    waitFor([&] { return timed.isFinished(); }, __LINE__, 24000);
    finish(timed, "Canceled");
    CHECK(agent->request().isEmpty());

    CHECK(refused == 1 && !paused);
    // Accelerate just the remaining deadlines on the same real timer.
    finish(manager.send(other, "DisplayPinCode", {device, pinText}));
    deadline->start(1);
    WAIT(token().isEmpty());
    CHECK(refused == 2 && !paused);
    auto last = manager.send(other, "RequestPinCode", {device});
    WAIT(!token().isEmpty());
    deadline->start(1);
    finish(last, "Canceled");
    CHECK(refused == 2 && paused == 1);
    finish(manager.send(other, "RequestAuthorization", {device}), "Rejected");
    CHECK(agent->request().isEmpty() && refused == 2 && paused == 1);
    agent->setEnabled(false);
    WAIT(manager.removals == 3);
    CHECK(!agent->registered());

    agent = std::make_unique<BluetoothAgent>();
    agent->setLocked(false);
    agent->setEnabled(true);
    WAIT(agent->registered());
    // A peer hanging up before the deadline cannot reopen the card
    // indefinitely. A display disconnect followed by Cancel counts once.
    int hangupPauses = 0;
    QObject::connect(agent.get(), &BluetoothAgent::pairingPaused, [&] { ++hangupPauses; });
    for (int i = 0; i < 2; ++i) {
        auto peer = manager.send(other, "RequestPinCode", {device});
        WAIT(!token().isEmpty());
        finish(manager.send(other, "Cancel"));
        finish(peer, "Canceled");
        CHECK(!agent->paused());
    }
    finish(manager.send(other, "DisplayPinCode", {device, pinText}));
    auto gone = QDBusMessage::createSignal(device.value<QDBusObjectPath>().path(),
                                           "org.freedesktop.DBus.Properties", "PropertiesChanged");
    gone << QString("org.bluez.Device1") << QVariantMap{{"Connected", false}} << QStringList{};
    CHECK(other.send(gone));
    WAIT(token().isEmpty());
    CHECK(agent->paused() && hangupPauses == 1);
    finish(manager.send(other, "Cancel"));
    finish(manager.send(other, "RequestAuthorization", {device}), "Rejected");
    CHECK(hangupPauses == 1);
    agent.reset();
    WAIT(manager.removals == 4);
    agent = std::make_unique<BluetoothAgent>();
    agent->setLocked(false);
    agent->setEnabled(true);
    WAIT(agent->registered());
    auto released = manager.send(other, "RequestAuthorization", {device});
    WAIT(!token().isEmpty());
    finish(manager.send(other, "Release"));
    finish(released, "Canceled");
    CHECK(!agent->registered() && agent->request().isEmpty());
}

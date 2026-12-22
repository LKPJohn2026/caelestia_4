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
void waitFor(Predicate ready, int line, int ms = 3000) {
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

    QString introspect(const QString&) const override { return {}; }
    bool handleMessage(const QDBusMessage& call, const QDBusConnection& bus) override {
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

int main(int argc, char** argv) {
    CHECK(!qEnvironmentVariableIsEmpty("DBUS_SYSTEM_BUS_ADDRESS"));
    CHECK(qgetenv("DBUS_SYSTEM_BUS_ADDRESS") == qgetenv("DBUS_SESSION_BUS_ADDRESS"));
    QCoreApplication app(argc, argv);
    auto bus = QDBusConnection::connectToBus(QDBusConnection::SystemBus, "fake-bluez");
    auto other = QDBusConnection::connectToBus(QDBusConnection::SystemBus, "other");
    BlueZ manager;
    CHECK(bus.registerVirtualObject("/org/bluez", &manager));
    CHECK(bus.registerService("org.bluez"));
    const auto device = QVariant::fromValue(QDBusObjectPath("/org/bluez/hci0/dev_test"));
    auto send = [&](const QString& method, QVariantList args = {}) {
        return manager.send(bus, method, args);
    };
    auto agent = std::make_unique<BluetoothAgent>();
    CHECK(!agent->registered() && !agent->enabled());
    manager.busy = true; // Previous engine has not yet unregistered.
    agent->setEnabled(true);
    WAIT(agent->registered());
    CHECK(manager.registrations == 1 && manager.client == QDBusConnection::systemBus().baseService());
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
    finish(send("DisplayPasskey", {device, 42u, QVariant::fromValue(quint16(2))}));
    CHECK(token() == display && agent->request().value("entered").toUInt() == 2);
    finish(send("Cancel"));
    CHECK(agent->request().isEmpty());
    finish(send("DisplayPinCode", {device, pinText}));
    CHECK(agent->request().value("code").toString() == pinText);
    auto paired = QDBusMessage::createSignal(device.value<QDBusObjectPath>().path(),
                                             "org.freedesktop.DBus.Properties", "PropertiesChanged");
    paired << QString("org.bluez.Device1") << QVariantMap{{"Paired", true}} << QStringList{};
    CHECK(bus.send(paired));
    WAIT(agent->request().isEmpty());
    auto consent = pending("RequestAuthorization", {device});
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
    CHECK(other.registerService("org.bluez"));
    WAIT(agent->registered() && manager.registrations == 2);
    auto stale = send("RequestAuthorization", {device});
    WAIT(stale.isFinished());
    CHECK(stale.isError() && agent->request().isEmpty());
    const QString uuid = "0000110b-0000-1000-8000-00805f9b34fb";
    auto service = manager.send(other, "AuthorizeService", {device, uuid});
    WAIT(agent->request().value("uuid").toString() == uuid);
    CHECK(agent->answer(token(), false, {}));
    finish(service, "Rejected");
    auto reload = manager.send(other, "RequestAuthorization", {device});
    WAIT(!token().isEmpty());
    agent.reset();
    finish(reload, "Canceled");
    WAIT(manager.removals == 1);

    // Exercise the real deadline. A D-Bus NoReply timeout does not count as cancellation.
    agent = std::make_unique<BluetoothAgent>();
    agent->setLocked(false);
    agent->setEnabled(true);
    WAIT(agent->registered());
    auto timed = manager.send(other, "RequestAuthorization", {device});
    WAIT(!token().isEmpty());
    waitFor([&] { return timed.isFinished(); }, __LINE__, 24000);
    finish(timed, "Canceled");
    CHECK(agent->request().isEmpty());

    for (int i = 0; i < 3; ++i) {
        auto rejected = manager.send(other, "RequestAuthorization", {device});
        WAIT(!token().isEmpty());
        CHECK(agent->answer(token(), false, {}));
        finish(rejected, "Rejected");
    }
    finish(manager.send(other, "RequestAuthorization", {device}), "Rejected");
    CHECK(agent->request().isEmpty());
    agent->setEnabled(false);
    WAIT(manager.removals == 2);
    CHECK(!agent->registered());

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

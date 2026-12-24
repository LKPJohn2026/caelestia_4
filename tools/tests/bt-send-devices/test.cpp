#include "bluetoothsenddevices.hpp"
#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusVirtualObject>
#include <QElapsedTimer>
#include <QThread>
#include <QTimer>
#include <cstdio>
#include <cstdlib>

#define CHECK(test) do { if (!(test)) { \
    std::fprintf(stderr, "bt-send-devices failed at line %d\n", __LINE__); std::exit(1); \
} } while (false)
#define WAIT(test) do { QElapsedTimer deadline; deadline.start(); while (!(test)) { \
    CHECK(deadline.elapsed() < 15000); QCoreApplication::processEvents(); QThread::msleep(2); \
} } while (false)

// Accelerate long browsing deadlines in this test executable only. The
// OpenFile D-Bus call itself still has its normal bounded startup time.
static bool accelerate = false;
extern "C" void __real__ZN6QTimer5startEi(QTimer*, int);
extern "C" void __wrap__ZN6QTimer5startEi(QTimer* timer, int ms) {
    __real__ZN6QTimer5startEi(timer, accelerate && ms >= 60000 ? 200 : ms);
}

using Objects = QMap<QDBusObjectPath, QMap<QString, QVariantMap>>;
const QString portalName = "org.freedesktop.portal.Desktop";
const QString portalPath = "/org/freedesktop/portal/desktop";
const QString requestInterface = "org.freedesktop.portal.Request";
const QString opp = "00001105-0000-1000-8000-00805F9B34FB";

struct Fake : QDBusVirtualObject {
    Objects objects;
    QStringList requests;
    bool failLookup = false;
    bool failPicker = false;
    bool delayPicker = false;
    int lookups = 0, closes = 0;
    QDBusMessage delayed;

    QString introspect(const QString&) const override { return {}; }
    bool handleMessage(const QDBusMessage& call, const QDBusConnection& bus) override {
        if (call.interface() == "org.freedesktop.DBus.ObjectManager") {
            CHECK(call.path() == "/" && call.member() == "GetManagedObjects" && call.signature().isEmpty());
            ++lookups;
            if (lookups == 2) {
                call.setDelayedReply(true);
                delayed = call;
                return true;
            }
            if (failLookup)
                return bus.send(call.createErrorReply(QDBusError::Failed, "test"));
            return bus.send(call.createReply(QVariant::fromValue(objects)));
        }
        if (call.interface() == requestInterface && call.member() == "Close") {
            ++closes;
            return bus.send(call.createReply());
        }
        CHECK(call.interface() == "org.freedesktop.portal.FileChooser");
        CHECK(call.path() == portalPath && call.member() == "OpenFile" && call.signature() == "ssa{sv}");
        CHECK(call.arguments().at(1).toString() == "Choose");
        auto options = qdbus_cast<QVariantMap>(call.arguments().at(2));
        const auto token = options.value("handle_token").toString();
        CHECK(!token.isEmpty() && options.value("multiple").toBool());
        const QString path = portalPath + "/request/" + call.service().mid(1).replace('.', '_') + "/" + token;
        CHECK(!requests.contains(path));
        requests << path;
        if (delayPicker) {
            call.setDelayedReply(true);
            delayed = call;
            return true;
        }
        if (failPicker)
            return bus.send(call.createErrorReply(QDBusError::Failed, "test"));
        return bus.send(call.createReply(QVariant::fromValue(QDBusObjectPath(requests.last()))));
    }
};

void respond(const QDBusConnection& bus, const QString& path, uint result, const QStringList& uris) {
    auto signal = QDBusMessage::createSignal(path, requestInterface, "Response");
    signal << result << QVariantMap{{"uris", uris}};
    CHECK(bus.send(signal));
}

int main(int argc, char** argv) {
    CHECK(!qEnvironmentVariableIsEmpty("DBUS_SYSTEM_BUS_ADDRESS"));
    CHECK(!qEnvironmentVariableIsEmpty("DBUS_SESSION_BUS_ADDRESS"));
    CHECK(qgetenv("DBUS_SESSION_BUS_ADDRESS") != qgetenv("DBUS_SYSTEM_BUS_ADDRESS"));
    QCoreApplication app(argc, argv);
    Fake fake;
    auto bluez = QDBusConnection::connectToBus(QDBusConnection::SystemBus, "test-bluez");
    auto portal = QDBusConnection::connectToBus(QDBusConnection::SessionBus, "test-portal");
    CHECK(bluez.registerService("org.bluez") && bluez.registerVirtualObject("/", &fake));
    CHECK(portal.registerService(portalName) && portal.registerVirtualObject(portalPath, &fake, QDBusConnection::SubPath));
    caelestia4::native::BluetoothSendDevices devices;
    int refreshes = 0, choices = 0;
    QStringList paths;
    QString error;
    QObject::connect(&devices, &caelestia4::native::BluetoothSendDevices::refreshed, [&] { ++refreshes; });
    QObject::connect(&devices, &caelestia4::native::BluetoothSendDevices::chosen,
        [&](const QStringList& files, const QString& reason) { ++choices; paths = files; error = reason; });

    const QDBusObjectPath on("/org/bluez/hci1"), off("/org/bluez/hci0");
    const QString adapter = "org.bluez.Adapter1", device = "org.bluez.Device1";
    const QString source = "00:11:22:33:44:55", address = "AA:BB:CC:DD:EE:FF";
    fake.objects[on][adapter] = {{"Address", source}, {"Powered", true}};
    fake.objects[off][adapter] = {{"Address", "00:11:22:33:44:00"}, {"Powered", false}};
    auto add = [&](const QString& id, const QVariantMap& changes) {
        auto& entry = fake.objects[QDBusObjectPath(on.path() + "/" + id)][device];
        entry = {{"Address", address}, {"Adapter", QVariant::fromValue(on)}, {"Paired", true},
                 {"UUIDs", QStringList{opp}}};
        entry.insert(changes);
    };
    add("paired", {{"Alias", "Phone"}, {"Bonded", true}});
    add("temporary", {{"Paired", true}, {"Bonded", false}, {"Connected", true}});
    add("connected", {{"Paired", false}, {"Connected", true}});
    add("stranger", {{"Paired", false}});
    add("blocked", {{"Blocked", true}});
    add("audio", {{"UUIDs", QStringList{"0000110d-0000-1000-8000-00805f9b34fb"}}});
    add("unpowered", {{"Adapter", QVariant::fromValue(off)}});
    add("missing", {{"Address", ""}});
    devices.refresh();
    WAIT(refreshes == 1);
    CHECK(devices.available() && devices.powered() && devices.devices().size() == 3);
    auto phone = devices.devices().value(on.path() + "/paired").toMap();
    CHECK(phone.value("name") == "Phone" && phone.value("address") == address && phone.value("source") == source);
    const auto temporary = devices.devices().value(on.path() + "/temporary").toMap();
    CHECK(temporary.contains("paired") && temporary.value("paired") == false);
    const auto connected = devices.devices().value(on.path() + "/connected").toMap();
    CHECK(connected.value("name") == address);
    const bool flags = phone.value("paired") == true && connected.contains("paired") && connected.value("paired") == false;
    if (!flags) std::fprintf(stderr, "consent-3: missing pairing state\n");
    // An old reply must not repopulate the list after power went off.
    devices.refresh();
    WAIT(fake.lookups == 2);
    const auto stale = fake.delayed.createReply(QVariant::fromValue(fake.objects));
    fake.objects[on][adapter]["Powered"] = false;
    devices.refresh();
    WAIT(refreshes == 2);
    CHECK(devices.available() && !devices.powered() && devices.devices().isEmpty());
    CHECK(bluez.send(stale));
    fake.failLookup = true;
    devices.refresh();
    WAIT(refreshes == 3);
    CHECK(!devices.available() && !devices.powered() && devices.devices().isEmpty());

    const auto open = [&] {
        const int before = fake.requests.size();
        devices.chooseFiles("Choose");
        devices.chooseFiles("Choose");
        WAIT(fake.requests.size() == before + 1);
    };
    const auto choose = [&](uint result, const QStringList& uris, const QString& expectedError) {
        const int before = choices;
        open();
        // A stale response from the last request must not answer this one.
        if (fake.requests.size() > 1)
            respond(portal, fake.requests.at(fake.requests.size() - 2), 0, {"file:///tmp/stale"});
        respond(portal, fake.requests.last(), result, uris);
        WAIT(choices == before + 1);
        CHECK(error == expectedError);
        if (result != 0 || !expectedError.isEmpty()) CHECK(paths.isEmpty());
    };
    const QStringList valid{"file:///tmp/-a%20%25%252F%0A%22%27%23%3F", "file:///tmp/Ti%E1%BA%BFng"};
    choose(0, valid, {});
    CHECK(paths == QStringList({"/tmp/-a %%2F\n\"'#?", "/tmp/Tiếng"}));
    choose(1, valid, {});
    choose(2, valid, {}); // Wormhole can quit without answering.
    choose(0, {}, "file");
    for (auto bad : {"file:///tmp/%FF", "file:///tmp/a%00b", "file:relative", "file:///tmp/a#fragment",
                     "file:///tmp/a?query", "file://remote/tmp/a", "https://example.org/file", "file:///tmp/%zz"})
        choose(0, {valid.first(), bad}, "file");
    // OpenFile succeeded but the user has not yet made a choice.
    accelerate = true;
    const int browsing = choices;
    open();
    QElapsedTimer timer;
    timer.start();
    WAIT(timer.elapsed() >= 400);
    const bool stayedOpen = choices == browsing && fake.closes == 0;
    if (!stayedOpen) std::fprintf(stderr, "ux-9: chooser expired while browsing\n");
    else {
        respond(portal, fake.requests.last(), 1, {});
        WAIT(choices == browsing + 1);
    }

    // Owner loss after OpenFile is a quiet cancel. Before the reply it is an error.
    accelerate = false;
    const int pending = choices;
    open();
    CHECK(portal.unregisterService(portalName));
    WAIT(choices == pending + 1);
    CHECK(paths.isEmpty() && error.isEmpty());
    CHECK(portal.registerService(portalName));
    fake.delayPicker = true;
    open();
    CHECK(portal.unregisterService(portalName));
    WAIT(choices == pending + 2);
    CHECK(paths.isEmpty() && error == "portal");
    fake.delayPicker = false;
    CHECK(fake.closes == 0);
    CHECK(portal.registerService(portalName));
    choose(0, valid, {});
    CHECK(flags && stayedOpen);
    fake.failPicker = true;
    const int before = choices;
    open();
    WAIT(choices == before + 1);
    CHECK(paths.isEmpty() && error == "portal");
}

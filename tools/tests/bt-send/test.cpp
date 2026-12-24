#include "bluetoothsender.hpp"

#include <QCoreApplication>
#include <QDBusArgument>
#include <QDBusConnectionInterface>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusVirtualObject>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QPointer>
#include <QTemporaryDir>
#include <QThread>
#include <cstdio>
#include <cstdlib>
#include <sys/stat.h>

using caelestia4::native::BluetoothSender;

#define CHECK(condition) do { if (!(condition)) { \
    std::fprintf(stderr, "bt-send: check failed at line %d\n", __LINE__); std::exit(1); \
} } while (false)

template<typename Predicate>
void waitFor(Predicate ready, int line, int ms = 15000) {
    QElapsedTimer timer;
    timer.start();
    while (!ready()) {
        if (timer.elapsed() > ms) {
            std::fprintf(stderr, "bt-send: timeout at line %d\n", line);
            std::exit(1);
        }
        QCoreApplication::processEvents();
        QThread::msleep(2);
    }
}
#define WAIT(condition) waitFor([&] { return (condition); }, __LINE__)

static const QString source = "11:22:33:44:55:66";
static const QString destination = "AA:BB:CC:DD:EE:FF";
static const QString service = "org.bluez.obex";
static const QString root = "/org/bluez/obex";
static const QString transfer = service + ".Transfer1";
static const QString properties = "org.freedesktop.DBus.Properties";

static QVariant objectPath(const QString& path) {
    return QVariant::fromValue(QDBusObjectPath(path));
}

using Objects = QMap<QDBusObjectPath, QMap<QString, QVariantMap>>;
const QString adapter = "/org/bluez/hci1";
const QString adapterInterface = "org.bluez.Adapter1";

struct Radio : QDBusVirtualObject {
    int reads = 0;
    bool powered = true;
    QString introspect(const QString&) const override { return {}; }
    bool handleMessage(const QDBusMessage& call, const QDBusConnection& bus) override {
        CHECK(call.member() == "GetManagedObjects");
        ++reads;
        Objects objects;
        objects[QDBusObjectPath(adapter)][adapterInterface] = {{"Address", source}, {"Powered", powered}};
        return bus.send(call.createReply(QVariant::fromValue(objects)));
    }
};

// Emulate obexd's wire signatures. Each new session records its owner's
// unique bus name; all operations on that session must use the same one.
struct Obex : QDBusVirtualObject {
    int creates = 0, removes = 0, cancels = 0, gets = 0;
    QString owner, session, current;
    QStringList sent;
    QString directory, alias, originalPath;
    bool slowCancel = false, failCancel = false;
    bool hold = false, failConnect = false, refuse = false, fast = false;
    QVariantMap state;

    QString introspect(const QString&) const override { return {}; }

    bool handleMessage(const QDBusMessage& call, const QDBusConnection& bus) override {
        const auto args = call.arguments();
        if (call.member() == "CreateSession") {
            CHECK(call.path() == root && call.interface() == service + ".Client1");
            CHECK(call.signature() == "sa{sv}" && args.at(0).toString() == destination);
            const auto options = qdbus_cast<QVariantMap>(args.at(1));
            CHECK(options.value("Source") == source && options.value("Target") == "opp");
            owner = call.service();
            CHECK(owner != QDBusConnection::sessionBus().baseService());
            session = root + "/client/session" + QString::number(++creates);
            if (hold) {
                call.setDelayedReply(true);
                return true;
            }
            if (failConnect)
                return bus.send(call.createErrorReply(service + ".Error.Failed", "Unable to find service record"));
            return bus.send(call.createReply(objectPath(session)));
        }
        CHECK(call.service() == owner);
        if (call.member() == "RemoveSession") {
            CHECK(call.path() == root && call.interface() == service + ".Client1");
            CHECK(call.signature() == "o" && args.first().value<QDBusObjectPath>().path() == session);
            ++removes;
            return bus.send(call.createReply());
        }
        if (call.member() == "SendFile") {
            CHECK(call.path() == session && call.interface() == service + ".ObjectPush1");
            CHECK(call.signature() == "s");
            const QString path = args.first().toString();
            CHECK(QFileInfo(path).isAbsolute());
            alias = path;
            const auto original = originalPath.isEmpty() ? directory + "/" + QFileInfo(path).fileName() : originalPath;
            struct stat actual{}, expected{};
            CHECK(!::stat(QFile::encodeName(path), &actual) && !::stat(QFile::encodeName(original), &expected));
            CHECK(actual.st_dev == expected.st_dev && actual.st_ino == expected.st_ino);
            QFile file(path);
            CHECK(file.open(QIODevice::ReadOnly) && file.readAll() == "01234567");
            sent.append(original);
            if (refuse)
                return bus.send(call.createErrorReply(service + ".Error.Failed", "Forbidden"));
            current = session + "/transfer" + QString::number(sent.size());
            state = {{"Status", "queued"}, {"Session", objectPath(session)},
                     {"Size", QVariant::fromValue(quint64(8))}};
            auto reply = call.createReply();
            reply << objectPath(current) << state;
            CHECK(bus.send(reply));
            // A small file can finish before the client watches the path.
            if (fast) state["Status"] = "complete";
            return true;
        }
        CHECK(call.path() == current);
        if (call.member() == "GetAll") {
            CHECK(call.interface() == properties && args.first().toString() == transfer);
            ++gets;
            return bus.send(call.createReply(QVariant::fromValue(state)));
        }
        CHECK(call.interface() == transfer && call.member() == "Cancel" && args.isEmpty());
        ++cancels;
        if (failCancel) return bus.send(call.createErrorReply(service + ".Error.Failed", "abort failed"));
        if (slowCancel) {
            call.setDelayedReply(true);
            QTimer::singleShot(5500, Qt::PreciseTimer, this, [bus, call] { bus.send(call.createReply()); });
            return true;
        }
        return bus.send(call.createReply());
    }

    void update(const QDBusConnection& bus, const QString& status, quint64 bytes) const {
        auto signal = QDBusMessage::createSignal(current, properties, "PropertiesChanged");
        signal << transfer << QVariantMap{{"Status", status}, {"Transferred", bytes}} << QStringList{};
        CHECK(bus.send(signal));
    }
};

static QVariantMap row(const BluetoothSender& sender, int i = 0) {
    return sender.transfers().value(i).toMap();
}

static void put(const QString& path) {
    QFile file(path);
    CHECK(file.open(QIODevice::WriteOnly | QIODevice::NewOnly));
    CHECK(file.write("01234567") == 8);
}

int main(int argc, char** argv) {
    CHECK(!qEnvironmentVariableIsEmpty("DBUS_SESSION_BUS_ADDRESS"));
    CHECK(qgetenv("DBUS_SYSTEM_BUS_ADDRESS") == qgetenv("DBUS_SESSION_BUS_ADDRESS"));
    QCoreApplication app(argc, argv);
    qDBusRegisterMetaType<QMap<QString, QVariantMap>>();
    qDBusRegisterMetaType<Objects>();
    Radio radio;
    auto system = QDBusConnection::systemBus();
    CHECK(system.registerVirtualObject("/", &radio));
    CHECK(system.registerService("org.bluez"));
    Obex server;
    auto bus = QDBusConnection::connectToBus(QDBusConnection::SessionBus, "fake-obex");
    auto other = QDBusConnection::sessionBus();
    CHECK(bus.registerVirtualObject(root, &server, QDBusConnection::SubPath));
    CHECK(bus.registerService(service));

    QTemporaryDir dir;
    CHECK(dir.isValid());
    server.directory = dir.path();
    const auto first = dir.filePath("-a' \"\n%20 $d");
    const auto second = dir.filePath("ảnh.txt");
    put(first);
    put(second);
    {
        BluetoothSender sender;
        CHECK(sender.transfers().isEmpty());
        CHECK(!sender.send(source, destination, {}));
        CHECK(!sender.send(source, "invalid", {first}));
        QCoreApplication::processEvents();
        CHECK(server.creates == 0);
        CHECK(sender.send(source, destination, {first, second}));
        WAIT(server.gets == 1);
        CHECK(server.sent == QStringList{first});
        CHECK(sender.transfers().size() == 2);
        const QString id = row(sender)["id"].toString();
        CHECK(!id.isEmpty() && id != row(sender, 1)["id"].toString());
        CHECK(row(sender)["incoming"] == false && row(sender)["device"] == destination);
        CHECK(row(sender)["name"] == QFileInfo(first).fileName() && row(sender)["size"].toLongLong() == 8);
        server.update(bus, "active", 4);
        WAIT(row(sender)["status"] == "active" && row(sender)["transferred"].toLongLong() == 4);
        server.update(other, "complete", 8); // unrelated bus peer must not advance the queue
        server.update(bus, "active", 6);
        WAIT(row(sender)["transferred"].toLongLong() == 6);
        CHECK(server.sent.size() == 1);
        server.fast = true;
        server.update(bus, "complete", 8);
        WAIT(row(sender, 1)["status"] == "complete");
        CHECK(row(sender)["status"] == "complete" && server.sent.last() == second);
        WAIT(server.removes == 1);
        sender.dismiss(id);
        CHECK(sender.transfers().size() == 1);
        server.fast = false;
    }
    {
        BluetoothSender sender;
        const int creates = server.creates;
        const auto fifo = dir.filePath("pipe");
        CHECK(!::mkfifo(QFile::encodeName(fifo), 0600));
        // If a client already decoded invalid bytes to U+FFFD, never open
        // an unrelated file that actually has the replacement character.
        const auto ambiguous = dir.filePath(QString(QChar(0xfffd)));
        put(ambiguous);
        const auto link = dir.filePath("link");
        CHECK(QFile::link(first, link));
        const QStringList invalid = {"relative", dir.path(), fifo, link, dir.filePath("gone"),
                                     first + QChar(0) + "tail", ambiguous};
        CHECK(sender.invalidCount({first, dir.path(), second}) == 1);
        CHECK(sender.invalidCount(invalid) == invalid.size());
        sender.send(source, destination, invalid);
        CHECK(sender.transfers().size() == invalid.size());
        for (const auto& item : sender.transfers()) {
            CHECK(item.toMap()["status"] == "error" && item.toMap()["error"] == "file");
        }
        CHECK(server.creates == creates);
    }
    {
        BluetoothSender sender;
        server.hold = true;
        const int creates = server.creates;
        CHECK(sender.send(source, destination, {first}));
        WAIT(server.creates == creates + 1);
        CHECK(row(sender)["connecting"] == true);
        const QString owner = server.owner;
        sender.cancel(row(sender)["id"].toString());
        WAIT(row(sender)["status"] == "cancelled");
        WAIT(!bus.interface()->isServiceRegistered(owner).value());
        server.hold = false;
    }
    {
        BluetoothSender sender;
        const int gets = server.gets;
        const int sends = server.sent.size();
        CHECK(sender.send(source, destination, {first, second}));
        WAIT(server.gets == gets + 1);
        server.update(bus, "active", 1);
        WAIT(row(sender)["status"] == "active");
        sender.cancel(row(sender, 1)["id"].toString());
        CHECK(row(sender, 1)["status"] == "cancelled");
        const auto id = row(sender)["id"].toString();
        sender.cancel(id);
        sender.cancel(id);
        WAIT(server.cancels == 1);
        server.update(bus, "error", 1);
        WAIT(row(sender)["status"] == "cancelled");
        WAIT(!bus.interface()->isServiceRegistered(server.owner).value());
        CHECK(server.sent.size() == sends + 1 && server.cancels == 1);
    }
    // F2/F4/F5: verify the advertised basename, the original inode and the
    // lifetime of the private link, including Qt resource-like names.
    for (const QString& name : {QString("ảnh🙂.txt"), QString(":foo"), QString(":"), QString("runtime")}) {
        BluetoothSender sender;
        const auto path = dir.path() + "/" + name;
        put(path);
        const int gets = server.gets;
        server.originalPath = path;
        CHECK(sender.send(source, destination, {path}));
        WAIT(server.gets > gets || row(sender)["status"] == "error");
        CHECK(server.gets == gets + 1);
        CHECK(QFileInfo(server.alias).fileName() == (name == "ảnh🙂.txt" ? "ảnh_.txt" : name));
        CHECK(QFileInfo(server.alias).absolutePath().startsWith(qEnvironmentVariable("XDG_RUNTIME_DIR") + "/"));
        CHECK(!QFileInfo(server.alias).isSymLink());
        server.update(bus, "complete", 8);
        WAIT(row(sender)["status"] == "complete");
        server.originalPath.clear();
    }
    // F3: a peer can acknowledge wrong bytes. Check the descriptor even
    // when the path no longer names it. Metadata-only changes are allowed.
    for (int change = 0; change < 4; ++change) {
        BluetoothSender sender;
        const auto file = dir.filePath(QString("edit-%1").arg(change));
        put(file);
        const int gets = server.gets;
        CHECK(sender.send(source, destination, {file}));
        WAIT(server.gets == gets + 1);
        server.update(bus, "active", 2);
        WAIT(row(sender)["transferred"].toInt() == 2);
        if (change == 3) {
            CHECK(QFile::rename(file, file + ".moved"));
            CHECK(QFile::setPermissions(file + ".moved", QFile::ReadOwner));
        } else {
            QFile writer(file);
            CHECK(writer.open(QIODevice::ReadWrite));
            if (change == 0) CHECK(writer.resize(1));
            if (change == 1) CHECK(writer.resize(12));
            if (change == 2) {
                CHECK(writer.write("abcdefgh") == 8 && writer.flush());
                const timespec times[] = {{0, UTIME_OMIT}, {1600000000, 123456789}};
                CHECK(!::futimens(writer.handle(), times));
            }
        }
        server.update(bus, "complete", 8);
        WAIT(row(sender)["status"] != "active");
        if (change == 3) {
            CHECK(row(sender)["status"] == "complete");
        } else {
            CHECK(row(sender)["status"] == "error" && row(sender)["error"] == "file");
            CHECK(row(sender)["transferred"].toInt() == 2);
        }
    }
    {
        // ux-1: obexd may not reply to Cancel until its own 5 s timer fires.
        BluetoothSender sender;
        const int gets = server.gets;
        server.slowCancel = true;
        CHECK(sender.send(source, destination, {first, second}));
        WAIT(server.gets == gets + 1);
        sender.cancel(row(sender)["id"].toString());
        CHECK(row(sender)["cancelling"] == true && row(sender)["connecting"] == false);
        const auto oldOwner = server.owner;
        waitFor([&] { return server.gets == gets + 2 || row(sender, 1)["status"] == "error"; }, __LINE__, 20000);
        CHECK(server.gets == gets + 2 && row(sender)["status"] == "cancelled");
        server.update(bus, "complete", 8);
        WAIT(row(sender, 1)["status"] == "complete");
        CHECK(server.owner != oldOwner && server.sent.last() == second);
        CHECK(row(sender)["cancelling"] == false);
        server.slowCancel = false;
    }
    {
        // ux-6: only this test accelerates the actual inactivity timer.
        BluetoothSender sender;
        const int gets = server.gets;
        CHECK(sender.send(source, destination, {first}));
        WAIT(server.gets == gets + 1);
        CHECK(!sender.send(source, destination, {second}));
        auto* batch = sender.findChild<caelestia4::native::BluetoothSendBatch*>();
        CHECK(batch);
        auto* deadline = batch->findChild<QTimer*>();
        CHECK(deadline && deadline->isActive() && deadline->interval() == 120000);
        // Longer than one of the six pauses, shorter than all of them: only a deadline that each update puts off lets
        // them pass (and long enough that a busy machine doesn't reach it in between)
        deadline->setInterval(2000);
        for (int i = 1; i <= 6; ++i) {
            QThread::msleep(400);
            server.update(bus, "active", i);
            WAIT(row(sender)["transferred"].toInt() == i);
        }
        WAIT(row(sender)["status"] == "error");
        CHECK(row(sender)["error"] == "timeout");
    }
    auto unanswered = [](BluetoothSender& sender) {
        for (auto* timer : sender.findChildren<QTimer*>()) {
            if (timer->interval() == 55000) {
                timer->setInterval(1);
                WAIT(!timer->isActive());
                return;
            }
        }
        CHECK(false);
    };
    // Transfer1 exposes the same status for refusal and unanswered PUT.
    for (bool slow : {true, false}) {
        BluetoothSender sender;
        const int gets = server.gets;
        CHECK(sender.send(source, destination, {first, second}));
        WAIT(server.gets == gets + 1);
        const auto oldOwner = server.owner;
        const auto oldSession = server.session;
        if (slow)
            unanswered(sender);
        server.update(bus, "error", 0);
        WAIT(server.gets == gets + 2);
        CHECK((server.owner != oldOwner) == slow && (server.session != oldSession) == slow);
        CHECK(server.sent.last() == second);
        server.update(bus, "complete", 8);
        WAIT(row(sender, 1)["status"] == "complete");
        CHECK(row(sender)["status"] == "error");
    }
    for (bool cancelError : {true, false}) {
        BluetoothSender sender;
        const int gets = server.gets;
        CHECK(sender.send(source, destination, {first, second}));
        WAIT(server.gets == gets + 1);
        const auto oldOwner = server.owner;
        if (cancelError) {
            server.failCancel = true;
            sender.cancel(row(sender)["id"].toString());
        } else {
            auto gone = QDBusMessage::createSignal("/", "org.freedesktop.DBus.ObjectManager", "InterfacesRemoved");
            gone << objectPath(server.session) << QStringList{service + ".Session1"};
            CHECK(bus.send(gone));
        }
        if (cancelError) {
            WAIT(server.gets == gets + 2);
            CHECK(server.owner != oldOwner && server.sent.last() == second);
            server.update(bus, "complete", 8);
            WAIT(row(sender, 1)["status"] == "complete");
        } else {
            WAIT(row(sender, 1)["status"] == "error");
            CHECK(row(sender, 1)["error"] == "interrupted" && server.gets == gets + 1);
        }
        CHECK(row(sender)["status"] == (cancelError ? "cancelled" : "error"));
        if (cancelError) CHECK(row(sender)["error"].toString().isEmpty());
        server.failCancel = false;
    }
    // B-1: obexd refuses a replacement session while closing the old channel.
    QPointer<QTimer> dropped;
    for (const QString action : {"recover", "cancel", "off", "alreadyOff", "drop", "exhaust"}) {
        BluetoothSender sender;
        const int gets = server.gets, creates = server.creates, reads = radio.reads;
        const auto sent = server.sent.size();
        CHECK(sender.send(source, destination, {first, second}));
        WAIT(server.gets == gets + 1);
        server.failConnect = true;
        radio.powered = action != "alreadyOff";
        if (action == "recover") {
            unanswered(sender);
            server.update(bus, "error", 0);
        } else {
            server.failCancel = true;
            sender.cancel(row(sender)["id"].toString());
        }
        WAIT(server.creates == creates + 2);
        WAIT(radio.reads > reads || row(sender, 1)["status"] == "error");
        if (action == "alreadyOff") {
            WAIT(row(sender, 1)["error"] == "off");
        } else {
            CHECK(row(sender, 1)["connecting"] == true);
            auto retryTimer = [&]() -> QTimer* {
                for (auto* timer : sender.findChildren<QTimer*>())
                    if (timer->isActive() && timer->interval() == 3000)
                        return timer;
                return nullptr;
            };
            WAIT(retryTimer());
            if (action == "recover") {
                // Keep the channel occupied through one real retry interval.
                waitFor([&] { return server.creates == creates + 3; }, __LINE__, 15000);
                WAIT(retryTimer());
                server.failConnect = false;
                waitFor([&] { return server.gets == gets + 2; }, __LINE__, 15000);
                CHECK(server.creates == creates + 4 && server.sent.mid(sent) == QStringList({first, second}));
                server.update(bus, "complete", 8);
                WAIT(row(sender, 1)["status"] == "complete");
            } else if (action == "cancel") {
                sender.cancel(row(sender, 1)["id"].toString());
                CHECK(row(sender, 1)["status"] == "cancelled" && !retryTimer());
            } else if (action == "off") {
                auto signal = QDBusMessage::createSignal(adapter, properties, "PropertiesChanged");
                signal << adapterInterface << QVariantMap{{"Powered", false}} << QStringList{};
                CHECK(system.send(signal));
                WAIT(row(sender, 1)["error"] == "off");
                CHECK(!retryTimer());
            } else if (action == "exhaust") {
                for (int i = 1; i <= 5; ++i) {
                    WAIT(retryTimer());
                    retryTimer()->start(1);
                    WAIT(server.creates == creates + 2 + i);
                }
                WAIT(row(sender, 1)["error"] == "connection");
            }
            if (action == "drop")
                dropped = retryTimer();
        }
        if (action != "recover")
            CHECK(server.sent.size() == sent + 1);
        server.failCancel = server.failConnect = false;
        radio.powered = true;
    }
    CHECK(!dropped); // destroying the sender also destroys its armed timer
    for (bool replace : {true, false}) {
        BluetoothSender sender;
        const int gets = server.gets;
        const int sends = server.sent.size();
        CHECK(sender.send(source, destination, {first, second}));
        WAIT(server.gets == gets + 1);
        if (replace) {
            CHECK(QFile::rename(second, dir.filePath("previous")));
            put(second); // same name, size and bytes, different inode
        } else {
            CHECK(QFile::remove(second));
        }
        server.update(bus, "complete", 8);
        WAIT(row(sender, 1)["status"] == "error");
        CHECK(row(sender, 1)["error"] == "file" && server.sent.size() == sends + 1);
    }
    {
        BluetoothSender sender;
        server.failConnect = true;
        const int creates = server.creates, reads = radio.reads;
        CHECK(sender.send(source, destination, {first}));
        WAIT(row(sender)["status"] == "error");
        CHECK(row(sender)["error"] == "connection" && server.creates == creates + 1 && radio.reads == reads);
        server.failConnect = false;
    }
    {
        BluetoothSender sender;
        server.refuse = true;
        const int creates = server.creates;
        CHECK(sender.send(source, destination, {first, first}));
        WAIT(row(sender, 1)["status"] == "error");
        CHECK(row(sender)["error"] == "refused" && row(sender, 1)["error"] == "refused");
        CHECK(server.creates == creates + 1);
        server.refuse = false;
    }
    {
        BluetoothSender sender;
        const int gets = server.gets;
        CHECK(sender.send(source, destination, {first}));
        WAIT(server.gets == gets + 1);
        server.update(bus, "error", 0);
        WAIT(row(sender)["status"] == "error");
        CHECK(!row(sender)["error"].toString().isEmpty());
    }
    {
        BluetoothSender sender;
        const int gets = server.gets;
        CHECK(sender.send(source, destination, {first}));
        WAIT(server.gets == gets + 1);
        auto gone = QDBusMessage::createSignal("/", "org.freedesktop.DBus.ObjectManager", "InterfacesRemoved");
        gone << objectPath(server.current) << QStringList{transfer};
        CHECK(bus.send(gone));
        WAIT(row(sender)["status"] == "error");
        CHECK(row(sender)["error"] == "interrupted");
    }
    {
        const int gets = server.gets;
        {
            BluetoothSender sender;
            CHECK(sender.send(source, destination, {first}));
            WAIT(server.gets == gets + 1);
        }
        // Shell exit releases the entire private session.
        WAIT(!bus.interface()->isServiceRegistered(server.owner).value());
    }
    {
        BluetoothSender sender;
        const int gets = server.gets;
        CHECK(sender.send(source, destination, {first}));
        WAIT(server.gets == gets + 1);
        CHECK(bus.unregisterService(service));
        WAIT(row(sender)["status"] == "error");
        CHECK(row(sender)["error"] == "interrupted");
    }
    {
        BluetoothSender sender;
        CHECK(sender.send(source, destination, {first}));
        WAIT(row(sender)["status"] == "error");
        CHECK(row(sender)["error"] == "unavailable");
    }
}

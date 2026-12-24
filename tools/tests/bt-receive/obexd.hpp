// A stand-in for obexd 5.88, for bt-receive/test.cpp and bt-receive-ui/obexd.cpp: its agent manager, and
// the transfers the test tells it to make.
#pragma once

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusMetaType>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusPendingCall>
#include <QDBusVirtualObject>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QThread>
#include <cstdio>
#include <cstdlib>

#define CHECK(condition) do { if (!(condition)) { \
    std::fprintf(stderr, "bt-receive: check failed at line %d\n", __LINE__); std::exit(1); \
} } while (false)

template<typename Predicate>
void waitFor(Predicate ready, int line, int ms = 15000) {
    QElapsedTimer timer;
    timer.start();
    while (!ready()) {
        if (timer.elapsed() > ms) {
            std::fprintf(stderr, "bt-receive: timeout at line %d\n", line);
            std::exit(1);
        }
        QCoreApplication::processEvents();
        QThread::msleep(1);
    }
}

#define WAIT(condition) waitFor([&] { return (condition); }, __LINE__)

void settle(int ms) {
    QElapsedTimer timer;
    timer.start();
    waitFor([&] { return timer.elapsed() >= ms; }, __LINE__, ms + 1000);
}

const QString address = "AA:BB:CC:DD:EE:FF";

struct Obexd : QDBusVirtualObject {
    struct Transfer {
        QString name, file;
        quint64 size = 0, offset = 0;
        QString status = "queued";
        bool aborted = false;
        bool sized = false; // a size of 0, for an empty file
    };

    QDBusConnection bus;
    QString root, client, agent;
    QMap<QString, Transfer> transfers;
    int registrations = 0, attempts = 0, removals = 0, cancels = 0;
    bool busy = false, deaf = false, mute = false;

    explicit Obexd(const QDBusConnection& connection) : bus(connection) {}

    void serve() {
        CHECK(bus.registerVirtualObject("/org/bluez/obex", this, QDBusConnection::SubPath));
        CHECK(bus.registerService("org.bluez.obex"));
    }

    QString introspect(const QString&) const override { return {}; }

    bool handleMessage(const QDBusMessage& call, const QDBusConnection&) override {
        const auto args = call.arguments();
        const auto error = [&](const QString& name) {
            return bus.send(call.createErrorReply("org.bluez.obex.Error." + name, QString{}));
        };
        if (call.interface() == "org.freedesktop.DBus.Properties") {
            CHECK(call.member() == "GetAll");
            if (mute) {
                call.setDelayedReply(true);
                return true;
            }
            QVariantMap values;
            const auto session = call.path().section('/', 0, 5);
            if (args.first() == "org.bluez.obex.Transfer1") {
                if (!transfers.contains(call.path()))
                    return error("Failed");
                const auto& t = transfers[call.path()];
                values = {{"Status", t.status}, {"Transferred", t.offset},
                          {"Session", QVariant::fromValue(QDBusObjectPath(session))}};
                if (!t.name.isNull())
                    values.insert("Name", t.name);
                if (t.size || t.sized)
                    values.insert("Size", t.size);
            } else {
                CHECK(args.first() == "org.bluez.obex.Session1" && call.path() == session);
                values = {{"Destination", address}, {"Root", root}};
            }
            return bus.send(call.createReply(QVariant(values)));
        }
        if (call.interface() == "org.bluez.obex.Transfer1") {
            CHECK(call.member() == "Cancel");
            ++cancels;
            if (call.service() != client)
                return error("NotAuthorized");
            transfers[call.path()].aborted = true;
            return bus.send(call.createReply());
        }
        CHECK(call.interface() == "org.bluez.obex.AgentManager1" && call.path() == "/org/bluez/obex");
        const auto path = args.first().value<QDBusObjectPath>().path();
        if (call.member() == "RegisterAgent") {
            ++attempts;
            if (busy || !client.isEmpty())
                return error("AlreadyExists");
            client = call.service();
            agent = path;
            ++registrations;
        } else {
            CHECK(call.member() == "UnregisterAgent");
            if (call.service() != client || path != agent)
                return error("DoesNotExist");
            if (deaf) {
                call.setDelayedReply(true);
                return true;
            }
            client.clear();
            ++removals;
        }
        return bus.send(call.createReply());
    }

    void changed(const QString& path, const QVariantMap& values) {
        auto signal = QDBusMessage::createSignal(path, "org.freedesktop.DBus.Properties", "PropertiesChanged");
        signal << QString("org.bluez.obex.Transfer1") << values << QStringList{};
        CHECK(bus.send(signal));
    }

    void setStatus(const QString& path, const QString& status) {
        transfers[path].status = status;
        changed(path, {{"Status", status}});
    }

    // Like opp_chkput: queued, then the question.
    QDBusPendingCall push(const QString& path, const QString& name, quint64 size) {
        transfers[path] = {.name = name, .file = {}, .size = size};
        setStatus(path, "queued");
        return ask(bus, "AuthorizePush", {QVariant::fromValue(QDBusObjectPath(path))});
    }

    QDBusPendingCall ask(const QDBusConnection& from, const QString& method, const QVariantList& args = {}) {
        auto message = QDBusMessage::createMethodCall(client, agent, "org.bluez.obex.Agent1", method);
        message.setArguments(args);
        return from.asyncCall(message, 60000);
    }

    // obexd's reading of the answer: split at the last slash, then create or truncate.
    void begin(const QString& path, const QDBusPendingCall& call) {
        CHECK(call.reply().type() == QDBusMessage::ReplyMessage && call.reply().signature() == "s");
        const auto answer = call.reply().arguments().first().toString();
        CHECK(answer.section('/', 0, -2) == root);
        CHECK(QRegularExpression("^c4-[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}$").match(answer.section('/', -1)).hasMatch());
        CHECK(!QFileInfo::exists(answer) && !QFileInfo(answer).isSymLink());
        transfers[path].file = answer;
        QFile out(answer);
        CHECK(out.open(QIODevice::WriteOnly | QIODevice::Truncate, QFile::ReadOwner | QFile::WriteOwner));
        setStatus(path, "active");
    }

    void write(const QString& path, const QByteArray& data) {
        QFile out(transfers[path].file);
        CHECK(out.open(QIODevice::Append) && out.write(data) == data.size());
        transfers[path].offset += static_cast<quint64>(data.size());
        changed(path, {{"Transferred", transfers[path].offset}});
    }

    // Like os_reset_session: an aborted or short file is deleted before the status changes.
    void end(const QString& path) {
        auto& t = transfers[path];
        const bool bad = t.aborted || ((t.size || t.sized) && t.size != t.offset);
        if (bad)
            QFile::remove(t.file);
        setStatus(path, bad ? "error" : "complete");
    }

    // The object appears, with the status it has by then.
    void announce(const QString& path, const QString& status) {
        qDBusRegisterMetaType<QMap<QString, QVariantMap>>();
        transfers[path].status = status;
        auto signal = QDBusMessage::createSignal("/", "org.freedesktop.DBus.ObjectManager", "InterfacesAdded");
        signal << QVariant::fromValue(QDBusObjectPath(path))
               << QVariant::fromValue(QMap<QString, QVariantMap>{{"org.bluez.obex.Transfer1", {{"Status", status}}}});
        CHECK(bus.send(signal));
    }

    // The session closes: its transfer goes, then itself.
    void remove(const QString& path) {
        transfers.remove(path);
        for (const bool transfer : {true, false}) {
            auto signal = QDBusMessage::createSignal("/", "org.freedesktop.DBus.ObjectManager", "InterfacesRemoved");
            signal << QVariant::fromValue(QDBusObjectPath(transfer ? path : path.section('/', 0, 5)))
                   << QStringList{"org.freedesktop.DBus.Properties",
                                  transfer ? "org.bluez.obex.Transfer1" : "org.bluez.obex.Session1"};
            CHECK(bus.send(signal));
        }
    }
};

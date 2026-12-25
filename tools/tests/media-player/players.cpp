// caelestia4: media players on the test's own D-Bus, for tools/tests/media-player. shell.qml starts it and tells it what to
// do, a line of JSON at a time: {"add": NAME, "status": "Playing", ...}, {"set": NAME, "status": "Paused"},
// {"quit": NAME}. What a player is asked to do comes out as "CALL NAME METHOD [seconds]", and it then does it, as a real
// one would
#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusVariant>
#include <QDBusVirtualObject>
#include <QJsonDocument>
#include <QJsonObject>
#include <QSocketNotifier>
#include <QTextStream>
#include <memory>
#include <map>
#include <unistd.h>

static const QString path = "/org/mpris/MediaPlayer2", app = "org.mpris.MediaPlayer2", player = app + ".Player";

class Player : public QDBusVirtualObject {
public:
    explicit Player(const QJsonObject& a)
        : name(a["add"].toString())
        , bus(QDBusConnection::connectToBus(QDBusConnection::SessionBus, name)) { // a connection of its own, as a program has
        QVariantMap meta{{"mpris:trackid", QVariant::fromValue(QDBusObjectPath("/track/1"))},
            {"xesam:title", name + " title"}, {"xesam:artist", QStringList{name + " artist"}}};
        if (a.contains("length"))
            meta["mpris:length"] = qlonglong(a["length"].toDouble() * 1000000);
        props[app] = {{"CanQuit", false}, {"CanRaise", false}, {"HasTrackList", false}, {"Identity", name},
            {"DesktopEntry", name.toLower()}, {"SupportedUriSchemes", QStringList()}, {"SupportedMimeTypes", QStringList()}};
        props[player] = {{"PlaybackStatus", a["status"].toString("Paused")}, {"Rate", 1.0}, {"MinimumRate", 1.0},
            {"MaximumRate", 1.0}, {"Volume", 1.0}, {"Metadata", meta}, {"Position", qlonglong(0)},
            {"CanGoNext", a["canNext"].toBool(true)}, {"CanGoPrevious", true}, {"CanPlay", true}, {"CanPause", true},
            {"CanSeek", true}, {"CanControl", true}};
        bus.registerVirtualObject(path, this);
        bus.registerService(app + "." + a["bus"].toString(name.toLower()));
    }
    ~Player() override { QDBusConnection::disconnectFromBus(name); }

    void setStatus(const QString& status) {
        props[player]["PlaybackStatus"] = status;
        auto changed = QDBusMessage::createSignal(path, "org.freedesktop.DBus.Properties", "PropertiesChanged");
        changed << player << QVariantMap{{"PlaybackStatus", status}} << QStringList();
        bus.send(changed);
    }

    QString introspect(const QString&) const override { return {}; }

    bool handleMessage(const QDBusMessage& m, const QDBusConnection& c) override {
        const auto args = m.arguments();
        if (m.interface() == "org.freedesktop.DBus.Properties") {
            if (m.member() == "GetAll")
                return c.send(m.createReply(QVariant(props[args[0].toString()])));
            if (m.member() == "Get")
                return c.send(m.createReply(QVariant::fromValue(QDBusVariant(props[args[0].toString()][args[1].toString()]))));
            return false;
        }
        if (m.interface() != player)
            return false;
        c.send(m.createReply());
        const auto what = m.member();
        QTextStream(stdout) << "CALL " << name << ' ' << what
            << (what == "SetPosition" ? " " + QString::number(args[1].toLongLong() / 1000000) : QString()) << Qt::endl;
        if (what == "Play" || what == "Pause")
            setStatus(what == "Play" ? "Playing" : "Paused");
        else if (what == "PlayPause")
            setStatus(props[player]["PlaybackStatus"] == "Playing" ? "Paused" : "Playing");
        return true;
    }

private:
    QString name;
    QDBusConnection bus;
    QMap<QString, QVariantMap> props;
};

int main(int argc, char** argv) {
    QCoreApplication qt(argc, argv);
    std::map<QString, std::unique_ptr<Player>> players;
    QByteArray pending;
    QSocketNotifier in(STDIN_FILENO, QSocketNotifier::Read);
    QObject::connect(&in, &QSocketNotifier::activated, [&] {
        char data[4096];
        const auto n = read(STDIN_FILENO, data, sizeof data);
        if (n <= 0)
            return qt.quit();
        pending.append(data, n);
        for (qsizetype end; (end = pending.indexOf('\n')) >= 0; pending.remove(0, end + 1)) {
            const auto a = QJsonDocument::fromJson(pending.left(end)).object();
            if (a.contains("add"))
                players[a["add"].toString()] = std::make_unique<Player>(a);
            else if (a.contains("set"))
                players[a["set"].toString()]->setStatus(a["status"].toString());
            else if (a.contains("quit"))
                players.erase(a["quit"].toString());
        }
    });
    return qt.exec();
}

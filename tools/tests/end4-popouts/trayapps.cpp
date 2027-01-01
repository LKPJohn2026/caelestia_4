// caelestia4: a few apps' tray icons for tools/tests/end4-popouts and tray-menu-twins, on the session bus this is started
// with (the test's private one): StatusNotifierItems, each with a com.canonical.dbusmenu menu of two entries unless told
// otherwise: "LABEL entry 1" and "LABEL entry 2", the second turned off (enabled: false). Each icon has a connection and a
// name of its own (org.kde.StatusNotifierItem-PID-N), as Chromium and Electron apps have; the Id is whatever it is told,
// so two icons can have the same, and the label then says whose menu it is.
// What the shell asks of an icon is seen in its Title, which starts empty: "activated N" after the Nth Activate, and
// "chose 1,1" after the first entry was chosen twice.
// Usage: trayapps ID[:KIND[:LABEL]]...   KIND: empty, nomenu or onlymenu (ItemIsMenu, an icon that can't be activated);
//        LABEL: the Id when not given. Ends by SIGTERM
#include <QCoreApplication>
#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusMetaType>
#include <QDBusObjectPath>
#include <QDBusVariant>
#include <QDBusVirtualObject>
#include <QVariantMap>
#include <memory>
#include <vector>

// com.canonical.dbusmenu's (ia{sv}av): an entry, its properties, its children (each a variant holding one of these)
struct Layout {
    int id = 0;
    QVariantMap props;
    QVariantList children;
};
Q_DECLARE_METATYPE(Layout)
QDBusArgument& operator<<(QDBusArgument& a, const Layout& l) {
    a.beginStructure();
    a << l.id << l.props << l.children;
    a.endStructure();
    return a;
}
const QDBusArgument& operator>>(const QDBusArgument& a, Layout& l) {
    a.beginStructure();
    a >> l.id >> l.props >> l.children;
    a.endStructure();
    return a;
}

class Icon : public QDBusVirtualObject {
public:
    Icon(QString path, const QString& what)
        : mPath(std::move(path)), mId(what.section(':', 0, 0)), mKind(what.section(':', 1, 1)),
          mLabel(what.section(':', 2, 2)) {
        if (this->mLabel.isEmpty()) this->mLabel = this->mId;
    }

    QString introspect(const QString&) const override { return {}; }

    bool handleMessage(const QDBusMessage& msg, const QDBusConnection& bus) override {
        const QString iface = msg.interface();
        const QString member = msg.member();
        const QVariantList args = msg.arguments();
        const bool menu = msg.path() == this->menuPath();
        if (iface == "org.freedesktop.DBus.Properties") {
            const QVariantMap all = menu ? this->menuProperties() : this->itemProperties();
            if (member == "GetAll") return bus.send(msg.createReply(QVariant(all)));
            if (member == "Get" && all.contains(args.value(1).toString()))
                return bus.send(msg.createReply(QVariant::fromValue(QDBusVariant(all.value(args.at(1).toString())))));
            return bus.send(msg.createErrorReply(QDBusError::InvalidArgs, "no such property"));
        }
        if (menu && iface == "com.canonical.dbusmenu") {
            if (member == "GetLayout")
                return bus.send(msg.createReply({QVariant::fromValue(uint(1)), QVariant::fromValue(this->layout(args.value(0).toInt()))}));
            if (member == "AboutToShow") return bus.send(msg.createReply(false));
            if (member == "Event" && args.value(1).toString() == "clicked") {
                this->mChosen << QString::number(args.value(0).toInt());
                this->sayTitle(bus);
            }
            return bus.send(msg.createReply());
        }
        if (!menu && iface == "org.kde.StatusNotifierItem") {
            if (member == "Activate") {
                this->mActivated++;
                this->sayTitle(bus);
            }
            return bus.send(msg.createReply());
        }
        return false;
    }

private:
    QString menuPath() const { return this->mPath + "/Menu"; }
    void sayTitle(const QDBusConnection& bus) const {
        bus.send(QDBusMessage::createSignal(this->mPath, "org.kde.StatusNotifierItem", "NewTitle"));
    }
    QString title() const {
        QStringList said;
        if (this->mActivated) said << QString("activated %1").arg(this->mActivated);
        if (!this->mChosen.isEmpty()) said << "chose " + this->mChosen.join(',');
        return said.join(", ");
    }
    QVariantMap itemProperties() const {
        QVariantMap all {
            {"Category", "ApplicationStatus"},
            {"Id", this->mId},
            {"Title", this->title()},
            {"Status", "Active"},
            {"IconName", "application-x-executable"},
            {"ItemIsMenu", this->mKind == "onlymenu"},
        };
        if (this->mKind != "nomenu") all.insert("Menu", QVariant::fromValue(QDBusObjectPath(this->menuPath())));
        return all;
    }
    QVariantMap menuProperties() const {
        return {{"Version", uint(3)}, {"TextDirection", "ltr"}, {"Status", "normal"}, {"IconThemePath", QStringList()}};
    }
    Layout layout(int id) const {
        if (id != 0) return {id, {{"label", this->mLabel + QString(" entry %1").arg(id)}, {"enabled", id != 2}, {"visible", true}}, {}};
        return {0, {{"children-display", "submenu"}}, {QVariant::fromValue(this->layout(1)), QVariant::fromValue(this->layout(2))}};
    }

    QString mPath;
    QString mId;
    QString mKind;
    QString mLabel;
    int mActivated = 0;
    QStringList mChosen;
};

int main(int argc, char** argv) {
    QCoreApplication app(argc, argv);
    qDBusRegisterMetaType<Layout>();
    const QStringList args = app.arguments().mid(1);
    std::vector<std::unique_ptr<Icon>> icons;
    for (const QString& what : args) {
        // A connection of its own, as an app has: the watcher takes an icon away with the connection it came from
        const QString name = QString("org.kde.StatusNotifierItem-%1-%2").arg(QCoreApplication::applicationPid()).arg(icons.size() + 1);
        QDBusConnection bus = QDBusConnection::connectToBus(QDBusConnection::SessionBus, name);
        const QString path = "/StatusNotifierItem";
        icons.push_back(std::make_unique<Icon>(path, what));
        if (!bus.registerVirtualObject(path, icons.back().get(), QDBusConnection::SubPath) || !bus.registerService(name)) {
            qCritical("trayapps: no session bus, or the name is taken");
            return 2;
        }
        // (started by the shell under test, which is the watcher)
        bus.send(QDBusMessage::createMethodCall("org.kde.StatusNotifierWatcher", "/StatusNotifierWatcher",
                                                "org.kde.StatusNotifierWatcher", "RegisterStatusNotifierItem")
                 << name);
    }
    return app.exec();
}

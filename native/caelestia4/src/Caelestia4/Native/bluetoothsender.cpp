#include "bluetoothsender.hpp"

#include <QDBusArgument>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDBusMetaType>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusServiceWatcher>
#include <QFile>
#include <QFileInfo>
#include <QRegularExpression>
#include <QStandardPaths>
#include <QTemporaryDir>
#include <QUuid>

#include <optional>
#include <utility>
#include <fcntl.h>
#include <sys/stat.h>
#include <unistd.h>

namespace caelestia4::native {
using namespace Qt::StringLiterals;

namespace {
const auto service = u"org.bluez.obex"_s;
const auto root = u"/org/bluez/obex"_s;
const auto client = service + u".Client1"_s;
const auto transfer = service + u".Transfer1"_s;
const auto properties = u"org.freedesktop.DBus.Properties"_s;
const auto queued = u"queued"_s;
const auto active = u"active"_s;
const auto complete = u"complete"_s;
const auto failed = u"error"_s;
const auto cancelled = u"cancelled"_s;

QString uuid() {
    return QUuid::createUuid().toString(QUuid::Id128);
}

QString failure(const QDBusMessage& reply, const QString& fallback) {
    const auto name = reply.errorName();
    const auto text = reply.errorMessage();
    if (name.endsWith(u".NoReply") || name.endsWith(u".Timeout"))
        return u"timeout"_s;
    if (name.endsWith(u".ServiceUnknown") || name.endsWith(u".Spawn.ExecFailed"))
        return u"unavailable"_s;
    if (name.endsWith(u".Rejected") || name.endsWith(u".Forbidden") ||
        text.contains(u"Forbidden", Qt::CaseInsensitive) || text.contains(u"rejected", Qt::CaseInsensitive))
        return u"refused"_s;
    if (text.contains(u"open file", Qt::CaseInsensitive))
        return u"file"_s;
    return fallback;
}

struct Item {
    QString id;
    QString path;
    struct stat stamp{};
};

bool inspect(Item& item) {
    const auto bytes = QFile::encodeName(item.path);
    return item.path.startsWith(u'/') && !item.path.contains(QChar::Null) &&
           !item.path.contains(QChar::ReplacementCharacter) && QFile::decodeName(bytes) == item.path &&
           ::lstat(bytes.constData(), &item.stamp) == 0 && S_ISREG(item.stamp.st_mode);
}
} // namespace

struct BluetoothSendBatch::State {
    BluetoothSender* sender;
    QList<Item> queue;
    QString source, destination;
    QString owner;
    QString session;
    QString current;
    QString earlyPath;
    QString earlyStatus;
    std::optional<QDBusConnection> bus;
    quint64 generation = 0;
    bool cancelling = false;
    int retries = 0;
    QString adapter;
    QFile file;
    std::unique_ptr<QTemporaryDir> alias;

    explicit State(BluetoothSender* parent) : sender(parent) {}

    ~State() {
        if (!bus)
            return;
        if (!session.isEmpty()) {
            auto remove = QDBusMessage::createMethodCall(owner, root, client, u"RemoveSession"_s);
            remove << QVariant::fromValue(QDBusObjectPath(session));
            bus->send(remove);
        }
        QDBusConnection::disconnectFromBus(bus->name());
    }

    // Keep the descriptor until completion so we can recheck the inode
    // obexd read even if someone renames the file during transmission.
    QString pin(const Item& item) {
        const int fd = ::open(QFile::encodeName(item.path).constData(), O_RDONLY | O_NONBLOCK | O_NOFOLLOW | O_CLOEXEC);
        if (fd < 0)
            return {};
        if (!file.open(fd, QIODevice::ReadOnly, QFileDevice::AutoCloseHandle)) {
            ::close(fd);
            return {};
        }
        struct stat st{};
        if (::fstat(fd, &st) || !S_ISREG(st.st_mode) || st.st_dev != item.stamp.st_dev ||
            st.st_ino != item.stamp.st_ino || st.st_size != item.stamp.st_size ||
            st.st_ctim.tv_sec != item.stamp.st_ctim.tv_sec || st.st_ctim.tv_nsec != item.stamp.st_ctim.tv_nsec)
            return {};
        // If the process dies mid-handoff, logout clears the leftover alias.
        const auto runtime = QStandardPaths::writableLocation(QStandardPaths::RuntimeLocation);
        if (runtime.isEmpty())
            return {};
        alias = std::make_unique<QTemporaryDir>(runtime + u"/caelestia4-bt-XXXXXX"_s);
        if (!alias->isValid())
            return {};
        // BlueZ 5.88 sizes Unicode headers by code point, then asserts
        // the same length in UTF-16. Substitute only in the advertised name.
        QString name;
        for (const auto ch : QFileInfo(item.path).fileName().toUcs4())
            name += ch > 0xffff ? QChar(u'_') : QChar(static_cast<char16_t>(ch));
        // QTemporaryDir::filePath treats leading ':' as a resource path.
        const auto path = alias->path() + u'/' + name;
        if (!QFile::link(u"/proc/%1/fd/%2"_s.arg(::getpid()).arg(fd), path))
            return {};
        return path;
    }

    bool unchanged(const struct stat& before) const {
        struct stat after{};
        return ::fstat(file.handle(), &after) == 0 && before.st_size == after.st_size &&
               before.st_mtim.tv_sec == after.st_mtim.tv_sec && before.st_mtim.tv_nsec == after.st_mtim.tv_nsec;
    }

    void unpin() {
        alias.reset();
        file.close();
    }
};

BluetoothSender::BluetoothSender(QObject* parent) : QObject(parent) {
    m_notify.setSingleShot(true);
    connect(&m_notify, &QTimer::timeout, this, &BluetoothSender::transfersChanged);
}

int BluetoothSender::invalidCount(const QStringList& paths) const {
    int count = 0;
    for (const auto& path : paths) {
        Item item{{}, path};
        if (!inspect(item))
            ++count;
    }
    return count;
}

bool BluetoothSender::send(const QString& source, const QString& destination, const QStringList& paths) {
    static const QRegularExpression address(uR"(\A(?:[0-9a-fA-F]{2}:){5}[0-9a-fA-F]{2}\z)"_s);
    if (!address.match(source).hasMatch() || !address.match(destination).hasMatch() ||
        paths.isEmpty() || paths.size() > 256)
        return false;
    for (const auto& row : std::as_const(m_rows)) {
        const auto status = row.toMap().value(u"status"_s);
        if (status == queued || status == active)
            return false;
    }
    auto* batch = new BluetoothSendBatch(this);
    batch->start(source, destination, paths);
    emit transfersChanged();
    return true;
}

void BluetoothSender::setRow(const QString& id, const QString& status, const QString& error, qint64 bytes,
        bool connecting, bool cancelling) {
    for (auto& value : m_rows) {
        auto row = value.toMap();
        if (row.value(u"id"_s) != id)
            continue;
        const bool transition = row.value(u"status"_s) != status ||
            row.value(u"connecting"_s).toBool() != connecting || row.value(u"cancelling"_s).toBool() != cancelling;
        row.insert(u"connecting"_s, connecting);
        row.insert(u"cancelling"_s, cancelling);
        row.insert(u"status"_s, status);
        row.insert(u"error"_s, error);
        if (status == complete)
            bytes = row.value(u"size"_s).toLongLong();
        if (bytes >= 0 && bytes > row.value(u"transferred"_s).toLongLong())
            row.insert(u"transferred"_s, bytes);
        value = row;
        if (transition || !m_notify.isActive())
            m_notify.start(transition ? 0 : 200);
        return;
    }
}

void BluetoothSender::cancel(const QString& id) {
    for (auto* batch : findChildren<BluetoothSendBatch*>(Qt::FindDirectChildrenOnly))
        batch->cancel(id);
}

void BluetoothSender::dismiss(const QString& id) {
    for (auto it = m_rows.begin(); it != m_rows.end(); ++it) {
        const auto row = it->toMap();
        const auto status = row.value(u"status"_s);
        if (row.value(u"id"_s) == id && status != queued && status != active) {
            m_rows.erase(it);
            emit transfersChanged();
            return;
        }
    }
}

BluetoothSendBatch::BluetoothSendBatch(BluetoothSender* sender)
    : QObject(sender), m(std::make_unique<State>(sender)) {
    m_retry.setSingleShot(true);
    m_retry.setTimerType(Qt::PreciseTimer);
    connect(&m_retry, &QTimer::timeout, this, &BluetoothSendBatch::openSession);
    m_replyWindow.setSingleShot(true);
    m_replyWindow.setTimerType(Qt::PreciseTimer);
    m_deadline.setSingleShot(true);
    m_deadline.setInterval(120000);
    connect(&m_deadline, &QTimer::timeout, this, [this] { finish(failed, u"timeout"_s); });
}

BluetoothSendBatch::~BluetoothSendBatch() = default;

void BluetoothSendBatch::start(const QString& source, const QString& destination, const QStringList& paths) {
    for (const auto& path : paths) {
        Item item{uuid(), path};
        const bool ok = inspect(item);
        m->sender->m_rows.append(QVariantMap{{u"id"_s, item.id}, {u"incoming"_s, false},
            {u"name"_s, QFileInfo(path).fileName()}, {u"device"_s, destination},
            {u"size"_s, ok ? qint64(item.stamp.st_size) : 0}, {u"transferred"_s, 0},
            {u"status"_s, ok ? queued : failed}, {u"error"_s, ok ? QString{} : u"file"_s}});
        if (ok)
            m->queue.append(item);
    }
    m->source = source;
    m->destination = destination;
    openSession();
}

void BluetoothSendBatch::waitForChannel() {
    using Interfaces = QMap<QString, QVariantMap>;
    using Objects = QMap<QDBusObjectPath, Interfaces>;
    auto bus = QDBusConnection::systemBus();
    if (m->adapter.isEmpty()) {
        qDBusRegisterMetaType<Interfaces>();
        qDBusRegisterMetaType<Objects>();
        bus.connect(u"org.bluez"_s, {}, properties, u"PropertiesChanged"_s, QStringList{u"org.bluez.Adapter1"_s},
            u"sa{sv}as"_s, this, SLOT(adapterChanged(QString,QVariantMap,QStringList,QDBusMessage)));
    }
    // Check the source adapter itself. Another powered radio cannot resume this batch.
    const auto call = QDBusMessage::createMethodCall(u"org.bluez"_s, u"/"_s,
        u"org.freedesktop.DBus.ObjectManager"_s, u"GetManagedObjects"_s);
    auto* pending = new QDBusPendingCallWatcher(bus.asyncCall(call, 3000), this);
    connect(pending, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher* result) {
        result->deleteLater();
        if (!m)
            return;
        QDBusPendingReply<Objects> reply = *result;
        if (reply.isError())
            return close(u"unavailable"_s);
        const auto objects = reply.value();
        for (auto it = objects.cbegin(); it != objects.cend(); ++it) {
            const auto adapter = it->value(u"org.bluez.Adapter1"_s);
            if (adapter.value(u"Address"_s).toString() == m->source && adapter.value(u"Powered"_s).toBool()) {
                m->adapter = it.key().path();
                m_retry.start(3000);
                return;
            }
        }
        close(u"off"_s);
    });
}

void BluetoothSendBatch::adapterChanged(const QString&, const QVariantMap& changes,
        const QStringList&, const QDBusMessage& signal) {
    if (m && m->session.isEmpty() && signal.path() == m->adapter && !changes.value(u"Powered"_s, true).toBool())
        close(u"off"_s);
}

void BluetoothSendBatch::openSession() {
    if (m->queue.isEmpty())
        return close();
    m->sender->setRow(m->queue.first().id, queued, {}, -1, true);

    m->bus.emplace(QDBusConnection::connectToBus(QDBusConnection::SessionBus, uuid()));
    if (!m->bus->isConnected())
        return close(u"unavailable"_s);

    auto call = QDBusMessage::createMethodCall(service, root, client, u"CreateSession"_s);
    call << m->destination << QVariantMap{{u"Target"_s, u"opp"_s}, {u"Source"_s, m->source}};
    auto* pending = new QDBusPendingCallWatcher(m->bus->asyncCall(call, 30000), this);
    connect(pending, &QDBusPendingCallWatcher::finished, this, [this](QDBusPendingCallWatcher* result) {
        result->deleteLater();
        if (!m)
            return;
        const auto reply = result->reply();
        if (reply.signature() != u"o") {
            const auto reason = failure(reply, u"connection"_s);
            // obexd can hold the old channel for ten seconds awaiting DISCONNECT.
            // Only retry opening a replacement session, never a file or initial connection.
            if (reason != u"connection" || !m->retries)
                return close(reason);
            --m->retries;
            QDBusConnection::disconnectFromBus(m->bus->name());
            m->bus.reset();
            return waitForChannel();
        }
        m->owner = reply.service();
        // Qt can deliver an in-process reply without a sender name.
        if (m->owner.isEmpty())
            m->owner = m->bus->interface()->serviceOwner(service).value();
        if (m->owner.isEmpty())
            return close(u"interrupted"_s);
        m->session = reply.arguments().first().value<QDBusObjectPath>().path();
        auto* watch = new QDBusServiceWatcher(service, *m->bus, QDBusServiceWatcher::WatchForOwnerChange, this);
        connect(watch, &QDBusServiceWatcher::serviceOwnerChanged, this,
                [this](const QString&, const QString& previous, const QString&) {
                    if (m && previous == m->owner)
                        close(u"interrupted"_s);
                });
        m->bus->connect(m->owner, {}, properties, u"PropertiesChanged"_s, this,
            SLOT(changed(QString,QVariantMap,QStringList,QDBusMessage)));
        m->bus->connect(m->owner, {}, u"org.freedesktop.DBus.ObjectManager"_s, u"InterfacesRemoved"_s, this,
            SLOT(removed(QDBusObjectPath,QStringList,QDBusMessage)));
        advance();
    });
}

void BluetoothSendBatch::advance() {
    if (!m || m->queue.isEmpty())
        return close();
    m->sender->setRow(m->queue.first().id, queued);
    m_replyWindow.start(55000);
    const auto filePath = m->pin(m->queue.first());
    if (filePath.isEmpty())
        return finish(failed, u"file"_s);
    auto call = QDBusMessage::createMethodCall(m->owner, m->session, service + u".ObjectPush1"_s, u"SendFile"_s);
    call << filePath;
    auto* pending = new QDBusPendingCallWatcher(m->bus->asyncCall(call, 10000), this);
    connect(pending, &QDBusPendingCallWatcher::finished, this,
            [this, generation = m->generation](QDBusPendingCallWatcher* result) {
        result->deleteLater();
        if (!m || generation != m->generation)
            return;
        m->alias.reset();
        const auto reply = result->reply();
        if (reply.signature() != u"oa{sv}") {
            const auto reason = failure(reply, u"transfer"_s);
            return finish(failed, reason);
        }
        m->current = reply.arguments().first().value<QDBusObjectPath>().path();
        if (m->earlyPath == m->current)
            return finish(m->earlyStatus, m->earlyStatus == failed ? u"transfer"_s : QString{});
        m_deadline.start();
        // Reconcile progress that raced the SendFile reply.
        auto get = QDBusMessage::createMethodCall(m->owner, m->current, properties, u"GetAll"_s);
        get << transfer;
        auto* query = new QDBusPendingCallWatcher(m->bus->asyncCall(get, 10000), this);
        connect(query, &QDBusPendingCallWatcher::finished, this, [this, generation](QDBusPendingCallWatcher* result2) {
            result2->deleteLater();
            if (!m || generation != m->generation || m->cancelling)
                return;
            const auto snapshot = result2->reply();
            if (snapshot.signature() != u"a{sv}")
                return finish(failed, u"interrupted"_s);
            update(qdbus_cast<QVariantMap>(snapshot.arguments().first()));
        });
        update(qdbus_cast<QVariantMap>(reply.arguments().at(1)));
    });
}

void BluetoothSendBatch::update(const QVariantMap& changes) {
    if (!m)
        return;
    const auto status = changes.value(u"Status"_s).toString();
    // The peer can finish before obexd processes our cancellation.
    if (status == complete)
        return finish(complete);
    if (m->cancelling)
        return;
    if (status == failed)
        return finish(failed, u"transfer"_s);
    if (status == active || changes.contains(u"Transferred"_s)) {
        m_deadline.start();
        m->sender->setRow(m->queue.first().id, active, {}, changes.value(u"Transferred"_s).toLongLong());
    }
}

void BluetoothSendBatch::changed(const QString& interface, const QVariantMap& changes,
        const QStringList&, const QDBusMessage& signal) {
    if (!m || signal.service() != m->owner || interface != transfer)
        return;
    if (signal.path() == m->current) {
        update(changes);
    } else if (m->alias && signal.path().startsWith(m->session + u"/transfer")) {
        // A tiny file may already have vanished by GetAll. Save its final
        // status only until SendFile confirms the transfer's exact path.
        const auto status = changes.value(u"Status"_s).toString();
        if (status == complete || status == failed) {
            m->earlyPath = signal.path();
            m->earlyStatus = status;
        }
    }
}

void BluetoothSendBatch::removed(const QDBusObjectPath& path, const QStringList& interfaces,
        const QDBusMessage& signal) {
    if (!m || signal.service() != m->owner)
        return;
    if (path.path() == m->session)
        return close(u"interrupted"_s);
    if (path.path() == m->current && interfaces.contains(transfer))
        finish(m->cancelling ? cancelled : failed, m->cancelling ? QString{} : u"interrupted"_s);
}

void BluetoothSendBatch::finish(const QString& status, const QString& error) {
    const auto item = m->queue.takeFirst();
    // obexd can acknowledge a truncated file or a mix of old and new bytes.
    if (status == complete && !m->unchanged(item.stamp))
        m->sender->setRow(item.id, failed, u"file"_s);
    else
        m->sender->setRow(item.id, status, status == cancelled ? QString{} : error);
    // BlueZ 5.88 exposes only "error" for both an ordinary refusal and
    // a 60 s unanswered PUT. Cancel even returns success on a 5 s abort
    // timeout. Reconnect conservatively near either limit: a late reply
    // can otherwise append the next file to the previous one.
    const bool reconnect = error == u"timeout" || error == u"interrupted" ||
        ((error == u"transfer" || status == cancelled) && m_replyWindow.remainingTime() <= 0);
    if (reconnect && !m->queue.isEmpty()) {
        // obexd reuses sessions by bus owner. Keep the original inspected
        // items and row IDs, but use a fresh connection for the remaining queue.
        auto* next = new BluetoothSendBatch(m->sender);
        next->m->source = m->source;
        next->m->destination = m->destination;
        next->m->queue.swap(m->queue);
        next->m->retries = 5;
        close();
        next->openSession();
        return;
    }
    ++m->generation;
    m_deadline.stop();
    m->current.clear();
    m->earlyPath.clear();
    m->cancelling = false;
    m->unpin();
    QTimer::singleShot(0, this, &BluetoothSendBatch::advance);
}

void BluetoothSendBatch::close(const QString& error) {
    if (!m)
        return;
    for (const auto& item : m->queue) {
        m->sender->setRow(item.id, m->cancelling ? cancelled : failed, m->cancelling ? QString{} : error);
        m->cancelling = false;
    }
    m_deadline.stop();
    m_retry.stop();
    m.reset();
    deleteLater();
}

void BluetoothSendBatch::cancel(const QString& id) {
    if (!m)
        return;
    for (qsizetype i = 0; i < m->queue.size(); ++i) {
        if (m->queue.at(i).id != id)
            continue;
        if (i || m->current.isEmpty()) {
            m->sender->setRow(id, cancelled);
            m->queue.removeAt(i);
            if (m->queue.isEmpty() || (!i && m->alias))
                close(u"interrupted"_s);
            else if (!i && m->session.isEmpty())
                m->sender->setRow(m->queue.first().id, queued, {}, -1, true);
            return;
        }
        if (m->cancelling)
            return;
        m->cancelling = true;
        m_deadline.stop();
        m_replyWindow.start(4000);
        m->sender->setRow(id, active, {}, -1, false, true);
        auto call = QDBusMessage::createMethodCall(m->owner, m->current, transfer, u"Cancel"_s);
        // obexd itself waits five seconds for an unanswered OBEX abort.
        auto* pending = new QDBusPendingCallWatcher(m->bus->asyncCall(call, 10000), this);
        connect(pending, &QDBusPendingCallWatcher::finished, this,
                [this, generation = m->generation](QDBusPendingCallWatcher* result) {
            result->deleteLater();
            if (!m || m->generation != generation)
                return;
            if (result->isError())
                return finish(cancelled, u"interrupted"_s);
            finish(cancelled);
        });
        return;
    }
}

} // namespace caelestia4::native

#include "bluetoothreceiver.hpp"

#include <QDBusConnectionInterface>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QDBusVirtualObject>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QLoggingCategory>
#include <QStandardPaths>
#include <QUuid>
#include <QtConcurrentRun>

#include <algorithm>
#include <cerrno>
#include <climits>
#include <cstdio>
#include <fcntl.h>
#include <sys/sendfile.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <unistd.h>

namespace caelestia4::native {

using namespace Qt::StringLiterals;

Q_LOGGING_CATEGORY(lcReceiver, "caelestia4.native.bluetoothreceiver", QtWarningMsg)

namespace {

const auto obex = u"org.bluez.obex"_s;
const auto transferInterface = u"org.bluez.obex.Transfer1"_s;
const auto sessionInterface = u"org.bluez.obex.Session1"_s;
const auto properties = u"org.freedesktop.DBus.Properties"_s;

// obexd accepts the file on any other error, so nothing here may answer with one.
QDBusMessage rejection(const QDBusMessage& call) {
    return call.createErrorReply(u"org.bluez.obex.Error.Rejected"_s, QString{});
}

QDBusMessage managerCall(const QString& owner, const QString& method, const QString& path) {
    auto call = QDBusMessage::createMethodCall(owner, u"/org/bluez/obex"_s, u"org.bluez.obex.AgentManager1"_s, method);
    call << QVariant::fromValue(QDBusObjectPath(path));
    return call;
}

// The name of the n-th file called this: "photo.jpg", "photo (2).jpg"... in at most 255 bytes.
QString numbered(const QString& name, int n) {
    auto dot = name.lastIndexOf(u'.');
    if (dot > 4 && name.first(dot).endsWith(u".tar", Qt::CaseInsensitive))
        dot -= 4;
    auto extension = dot > 0 ? name.sliced(dot) : QString{};
    // "Mr. Smith's letter" has no extension
    if (extension.toUtf8().size() > 32 || extension.contains(u' '))
        extension.clear();
    const auto suffix = n > 1 ? u" (%1)"_s.arg(n) : QString{};
    auto stem = name.chopped(extension.size());
    auto bytes = stem.toUtf8();
    auto room = 255 - extension.toUtf8().size() - suffix.size();
    if (bytes.size() > room) {
        while ((bytes.at(room) & 0xC0) == 0x80)
            --room;
        stem = QString::fromUtf8(bytes.first(room));
        while (stem.endsWith(u' ') || stem.endsWith(u'.'))
            stem.chop(1);
    }
    return stem + suffix + extension;
}

QString cleanName(const QString& raw) {
    QString name;
    for (const char32_t c : raw.toUcs4()) {
        const auto category = QChar::category(c);
        const bool bidi = c == 0x061C || c == 0x200E || c == 0x200F || (c >= 0x202A && c <= 0x202E) ||
                          (c >= 0x2066 && c <= 0x2069);
        if (c != U'/' && !bidi && category != QChar::Other_Control && category != QChar::Separator_Line &&
            category != QChar::Separator_Paragraph)
            name += QChar::fromUcs4(c);
    }
    const auto strip = [](QChar c) {
        return c == u'.' || c.isSpace();
    };
    while (!name.isEmpty() && strip(name.front()))
        name.removeFirst();
    while (!name.isEmpty() && strip(name.back()))
        name.chop(1);
    return name.isEmpty() ? u"file"_s : numbered(name, 1);
}

// obexd's root as a canonical path, or empty when it is not a folder that only we can write to.
QString usableRoot(const QString& root) {
    const auto path = QDir::isAbsolutePath(root) ? QFileInfo(root).canonicalFilePath() : QString{};
    struct stat info{};
    if (path.isEmpty() || lstat(QFile::encodeName(path).constData(), &info) != 0 || !S_ISDIR(info.st_mode) ||
        info.st_uid != geteuid() || (info.st_mode & (S_IWGRP | S_IWOTH)))
        return {};
    return path;
}

// False only when it is known not to fit. A folder that is still to be created counts as its parent.
bool fits(const QString& folder, quint64 size) {
    struct statvfs info{};
    auto path = folder;
    while (statvfs(QFile::encodeName(path).constData(), &info) != 0) {
        if (errno != ENOENT || path.size() < 2)
            return true;
        path = QFileInfo(path).path();
    }
    // Some FUSE filesystems report nothing
    return info.f_frsize == 0 || info.f_blocks == 0 || size / info.f_frsize < info.f_bavail;
}

struct Descriptor {
    const int fd;

    explicit Descriptor(int value)
        : fd(value) {}

    ~Descriptor() {
        if (fd >= 0)
            close(fd);
    }

    Q_DISABLE_COPY_MOVE(Descriptor)
};

struct Saved {
    QString name; // empty on failure
    QString path;
    QString reason;
};

QString reasonFor(int error) {
    switch (error) {
    case ENOSPC:
    case EDQUOT:
        return u"full"_s;
    case EACCES:
    case EPERM:
    case EROFS:
    case ENOENT:
    case ENOTDIR:
        return u"folder"_s;
    default:
        return u"save"_s;
    }
}

bool unsupported(int error) {
    return error == EINVAL || error == ENOSYS || error == EOPNOTSUPP;
}

// Give a file its first free name in the folder, never replacing one. Empty, with errno set, on failure.
QString claimName(int fromFolder, const QByteArray& from, int folder, const QString& name, bool link) {
    for (int n = 1; n < 10000; ++n) {
        const auto candidate = numbered(name, n);
        const auto to = QFile::encodeName(candidate);
        const auto result = link ? linkat(fromFolder, from.constData(), folder, to.constData(), 0)
                                 : renameat2(fromFolder, from.constData(), folder, to.constData(), RENAME_NOREPLACE);
        if (result == 0)
            return candidate;
        if (errno != EEXIST)
            return {};
    }
    return {};
}

bool copyAll(int from, int to, off_t size) {
    for (off_t done = 0; done < size;) {
        const auto count = sendfile(to, from, &done, static_cast<size_t>(size - done));
        if (count == 0)
            errno = EIO;
        if (count == 0 || (count < 0 && errno != EINTR))
            return false;
    }
    return fsync(to) == 0;
}

// Another program that can write to the folder may have put its own file under this name.
bool isNamed(int file, int folder, const QByteArray& name) {
    struct stat opened{};
    struct stat named{};
    return fstat(file, &opened) == 0 && fstatat(folder, name.constData(), &named, AT_SYMLINK_NOFOLLOW) == 0 &&
           opened.st_dev == named.st_dev && opened.st_ino == named.st_ino;
}

// Through a hidden file, so an incomplete copy never has the final name.
QString copyInto(int source, off_t size, int folder, const QByteArray& temporary, const QString& name) {
    const Descriptor copy(openat(folder, temporary.constData(), O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0600));
    if (copy.fd < 0)
        return {};
    QString result;
    if (copyAll(source, copy.fd, size)) {
        result = claimName(folder, temporary, folder, name, false);
        if (result.isEmpty() && unsupported(errno))
            result = claimName(folder, temporary, folder, name, true);
    }
    auto error = errno;
    // The caller deletes the received file next, so the name must be on the copy that was synced.
    if (!result.isEmpty() && !isNamed(copy.fd, folder, QFile::encodeName(result))) {
        result.clear();
        error = EIO;
    }
    if (isNamed(copy.fd, folder, temporary)) // not after a rename
        unlinkat(folder, temporary.constData(), 0);
    errno = error;
    return result;
}

// Runs on a worker thread. Whatever fails, the received file stays where obexd wrote it.
Saved saveFile(const QString& file, const QString& destination, bool create, const QString& name, quint64 size,
    bool sized) {
    const auto path = QFile::encodeName(file);
    // O_NONBLOCK: a FIFO in its place must not hang the thread
    const Descriptor source(open(path.constData(), O_RDONLY | O_NOFOLLOW | O_NONBLOCK | O_CLOEXEC));
    struct stat info{};
    if (source.fd < 0 || fstat(source.fd, &info) != 0 || !S_ISREG(info.st_mode) || info.st_uid != geteuid())
        return { {}, {}, u"save"_s };
    // obexd can call a file complete when the link dropped
    if (sized && static_cast<quint64>(info.st_size) != size)
        return { {}, {}, u"interrupted"_s };
    fchmod(source.fd, 0600);

    if (create)
        QDir().mkpath(destination);
    const Descriptor folder(open(QFile::encodeName(destination).constData(), O_RDONLY | O_DIRECTORY | O_CLOEXEC));
    if (!QDir::isAbsolutePath(destination) || folder.fd < 0)
        return { {}, {}, u"folder"_s };

    // obexd doesn't sync: after a crash the final name could be on an incomplete file.
    if (fsync(source.fd) != 0)
        return { {}, {}, reasonFor(errno) };

    auto result = claimName(AT_FDCWD, path, folder.fd, name, false);
    if (result.isEmpty() && (errno == EXDEV || unsupported(errno))) {
        const auto temporary = "." + path.sliced(path.lastIndexOf('/') + 1) + ".part";
        result = copyInto(source.fd, info.st_size, folder.fd, temporary, name);
        if (!result.isEmpty()) {
            // The new name must be on disk before the other copy goes. Some filesystems can't sync a folder.
            if (fsync(folder.fd) == 0 || unsupported(errno))
                unlink(path.constData());
        }
    }
    if (result.isEmpty())
        return { {}, {}, reasonFor(errno) };
    return { result, QDir(destination).filePath(result), {} };
}

} // namespace

// Rejects whatever the receiver does not take. It outlives the receiver: until obexd has confirmed
// UnregisterAgent a request can be on its way, and QtDBus would answer it with
// UnknownObject, which obexd takes as consent.
class ReceiverEndpoint final : public QDBusVirtualObject {
public:
    explicit ReceiverEndpoint(BluetoothReceiver* receiver)
        : m_receiver(receiver) {}

    QString introspect(const QString&) const override {
        return u"<interface name=\"org.bluez.obex.Agent1\">"
               "<method name=\"Release\"/><method name=\"Cancel\"/>"
               "<method name=\"AuthorizePush\"><arg direction=\"in\" type=\"o\"/>"
               "<arg direction=\"out\" type=\"s\"/></method></interface>"_s;
    }

    bool handleMessage(const QDBusMessage& call, const QDBusConnection& bus) override {
        if (call.interface() != u"org.bluez.obex.Agent1")
            return false;
        call.setDelayedReply(true);
        if (!m_receiver || !m_receiver->handle(call))
            bus.send(rejection(call));
        return true;
    }

    void retire(QDBusConnection bus, const QString& path, const QString& owner) {
        m_receiver = nullptr;
        auto remove = [this, bus, path]() mutable {
            bus.unregisterObject(path);
            deleteLater();
        };
        if (owner.isEmpty())
            return remove();
        auto* pending = new QDBusPendingCallWatcher(
            bus.asyncCall(managerCall(owner, u"UnregisterAgent"_s, path), INT_MAX), this);
        connect(pending, &QDBusPendingCallWatcher::finished, this, remove);
    }

private:
    BluetoothReceiver* m_receiver;
};

BluetoothReceiver::BluetoothReceiver(QObject* parent, const ReceiverTiming& timing)
    : QObject(parent)
    , m_timing(timing)
    , m_path(u"/org/caelestia4/obex/"_s + QUuid::createUuid().toString(QUuid::Id128))
    , m_endpoint(new ReceiverEndpoint(this)) {
    m_timeout.setSingleShot(true);
    m_timeout.setTimerType(Qt::PreciseTimer);
    connect(&m_timeout, &QTimer::timeout, this, [this] {
        refuse(u"timeout"_s);
    });
    m_retry.setSingleShot(true);
    connect(&m_retry, &QTimer::timeout, this, &BluetoothReceiver::activate);
    m_progress.setSingleShot(true);
    connect(&m_progress, &QTimer::timeout, this, &BluetoothReceiver::transfersChanged);
    m_watcher.setWatchMode(QDBusServiceWatcher::WatchForOwnerChange);
    connect(&m_watcher, &QDBusServiceWatcher::serviceOwnerChanged, this,
        [this](const QString&, const QString&, const QString& owner) {
            changeOwner(owner);
        });
}

BluetoothReceiver::~BluetoothReceiver() {
    blockSignals(true);
    refuse();
    if (m_bus)
        m_endpoint->retire(*m_bus, m_path, m_owner);
    else
        delete m_endpoint;
}

void BluetoothReceiver::setEnabled(bool enabled) {
    if (m_enabled == enabled)
        return;
    if (enabled) {
        // The object and the owner watch stay after this: accepted files are followed
        // to their end when receiving is turned off, and late requests still get a refusal.
        if (!m_bus) {
            auto bus = QDBusConnection::sessionBus();
            if (!bus.isConnected() || !bus.registerVirtualObject(m_path, m_endpoint))
                return;
            m_bus.emplace(bus);
            m_watcher.setConnection(bus);
            m_watcher.addWatchedService(obex);
        }
        m_enabled = true;
        activate();
    } else {
        m_enabled = false;
        ++m_generation;
        m_retry.stop();
        refuse();
        // Queue unregister even during registration, on the same connection and path.
        if (!m_owner.isEmpty())
            m_bus->send(managerCall(m_owner, u"UnregisterAgent"_s, m_path));
        setState(false, false);
    }
    emit enabledChanged();
}

void BluetoothReceiver::activate() {
    const auto owner = m_bus->interface()->serviceOwner(obex).value();
    if (owner.isEmpty()) {
        // The watcher reports the new owner. Without obexd installed this just fails.
        auto call = QDBusMessage::createMethodCall(u"org.freedesktop.DBus"_s, u"/org/freedesktop/DBus"_s,
            u"org.freedesktop.DBus"_s, u"StartServiceByName"_s);
        call << obex << 0U;
        m_bus->asyncCall(call);
    } else if (owner == m_owner) {
        registerAgent(3);
    } else {
        changeOwner(owner);
    }
}

void BluetoothReceiver::changeOwner(const QString& owner) {
    if (owner == m_owner)
        return;
    const auto generation = ++m_generation;
    const auto subscribe = [this](bool on) {
        const auto manager = u"org.freedesktop.DBus.ObjectManager"_s;
        const QStringList match{ transferInterface };
        const auto* const changed = SLOT(propertiesChanged(QString, QVariantMap, QStringList, QDBusMessage));
        const auto* const added = SLOT(interfacesAdded(QDBusMessage));
        const auto* const removed = SLOT(interfacesRemoved(QDBusObjectPath, QStringList, QDBusMessage));
        if (on) {
            m_bus->connect(m_owner, {}, properties, u"PropertiesChanged"_s, match, u"sa{sv}as"_s, this, changed);
            m_bus->connect(m_owner, {}, manager, u"InterfacesAdded"_s, this, added);
            m_bus->connect(m_owner, {}, manager, u"InterfacesRemoved"_s, this, removed);
        } else {
            m_bus->disconnect(m_owner, {}, properties, u"PropertiesChanged"_s, match, u"sa{sv}as"_s, this, changed);
            m_bus->disconnect(m_owner, {}, manager, u"InterfacesAdded"_s, this, added);
            m_bus->disconnect(m_owner, {}, manager, u"InterfacesRemoved"_s, this, removed);
        }
    };
    if (!m_owner.isEmpty())
        subscribe(false);
    m_owner = owner;
    m_rootReported = false;
    if (!owner.isEmpty())
        subscribe(true);

    // The old obexd took its transfers with it.
    QStringList gone = m_cancelled.keys();
    for (const auto& row : std::as_const(m_rows))
        if (!row.transfer.isEmpty())
            gone.append(row.transfer);
    refuse();
    setState(false, false);
    for (const auto& transfer : std::as_const(gone))
        transferEnded(transfer);

    if (!m_enabled || generation != m_generation)
        return;
    if (owner.isEmpty())
        m_retry.start(m_timing.retry);
    else
        registerAgent(3);
}

void BluetoothReceiver::registerAgent(int retries) {
    m_retry.stop();
    const auto generation = ++m_generation;
    auto* pending =
        new QDBusPendingCallWatcher(m_bus->asyncCall(managerCall(m_owner, u"RegisterAgent"_s, m_path)), this);
    connect(pending, &QDBusPendingCallWatcher::finished, this,
        [this, generation, retries](QDBusPendingCallWatcher* result) {
            result->deleteLater();
            if (generation != m_generation)
                return;
            const bool exists = result->error().name() == u"org.bluez.obex.Error.AlreadyExists";
            if (exists && retries && !m_conflict) {
                // The previous engine can still be registered during a reload.
                QTimer::singleShot(500, this, [this, generation, retries] {
                    if (generation == m_generation)
                        registerAgent(retries - 1);
                });
                return;
            }
            if (result->isError())
                m_retry.start(m_timing.retry);
            setState(!result->isError(), exists);
        });
}

void BluetoothReceiver::setState(bool registered, bool conflict) {
    const bool registeredDiffers = m_registered != registered;
    const bool conflictDiffers = m_conflict != conflict;
    m_registered = registered;
    m_conflict = conflict;
    if (registeredDiffers)
        emit registeredChanged();
    if (conflictDiffers)
        emit conflictChanged();
}

void BluetoothReceiver::setLocked(bool locked) {
    if (m_locked == locked)
        return;
    m_locked = locked;
    if (locked)
        refuse(u"locked"_s);
    emit lockedChanged();
}

void BluetoothReceiver::setFolder(const QString& folder) {
    if (m_folder == folder)
        return;
    m_folder = folder;
    emit folderChanged();
}

QString BluetoothReceiver::destination() const {
    return m_folder.isEmpty() ? QStandardPaths::writableLocation(QStandardPaths::DownloadLocation) : m_folder;
}

// Returns false for the endpoint to reject the call.
bool BluetoothReceiver::handle(const QDBusMessage& call) {
    if (!m_enabled || call.service() != m_owner)
        return false;
    const auto method = call.member();
    if (method == u"Release" || method == u"Cancel") {
        m_bus->send(call.createReply());
        refuse();
        if (method == u"Release") {
            ++m_generation;
            setState(false, false);
            if (m_enabled)
                m_retry.start(m_timing.retry);
        }
        return true;
    }
    if (method != u"AuthorizePush" || call.signature() != u"o")
        return false;

    const auto transfer = call.arguments().first().value<QDBusObjectPath>().path();
    // A session has one file at a time, so a new one means the last one is over.
    transferEnded(transfer);
    if (m_locked || m_pending) {
        // obexd handles messages in order: it still has the name when it gets this
        // read, sent just before the refusal.
        const auto reason = m_locked ? u"locked"_s : u"busy"_s;
        readDetails(transfer, [this, reason](const Details& details) {
            emit refused(details.name, details.address, reason);
        });
        return false;
    }

    m_pending = call;
    m_timeout.start(m_timing.answer);
    const auto generation = ++m_pendingGeneration;
    readDetails(transfer, [this, generation](const Details& details) {
        if (generation != m_pendingGeneration)
            return;
        m_root = usableRoot(details.root);
        if (!details.valid || m_root.isEmpty()) {
            qCWarning(lcReceiver) << "refused a file: obexd's transfer details or its folder are not usable";
            refuse();
            reportRoot(details.root);
            return;
        }
        if (details.size > 0 && !(fits(m_root, details.size) && fits(destination(), details.size))) {
            refuse();
            emit refused(details.name, details.address, u"space"_s);
            return;
        }
        m_request = {
            { u"token"_s, QUuid::createUuid().toString(QUuid::WithoutBraces) },
            { u"session"_s, details.session },
            { u"address"_s, details.address },
            { u"name"_s, details.name },
            { u"size"_s, details.size },
            { u"sized"_s, details.sized },
        };
        emit requestChanged();
    });
    return true;
}

void BluetoothReceiver::readDetails(const QString& transfer, const std::function<void(const Details&)>& done) {
    const auto session = transfer.section(u'/', 0, -2);
    const auto read = [this](const QString& path, const QString& interface) {
        auto call = QDBusMessage::createMethodCall(m_owner, path, properties, u"GetAll"_s);
        call << interface;
        return m_bus->asyncCall(call, 10000);
    };
    auto* first = new QDBusPendingCallWatcher(read(transfer, transferInterface), this);
    auto* second = new QDBusPendingCallWatcher(read(session, sessionInterface), this);
    const auto finished = [first, second, session, done] {
        if (!first->isFinished() || !second->isFinished())
            return;
        first->disconnect();
        second->disconnect();
        first->deleteLater();
        second->deleteLater();
        const QDBusPendingReply<QVariantMap> file = *first;
        const QDBusPendingReply<QVariantMap> peer = *second;
        Details details;
        if (!file.isError() && !peer.isError()) {
            const auto fileValues = file.value();
            const auto peerValues = peer.value();
            details.valid = fileValues.value(u"Session"_s).value<QDBusObjectPath>().path() == session;
            details.session = session;
            details.address = peerValues.value(u"Destination"_s).toString();
            details.root = peerValues.value(u"Root"_s).toString();
            details.name = cleanName(fileValues.value(u"Name"_s).toString());
            // Missing when unknown. An empty file has a size of 0.
            details.sized = fileValues.contains(u"Size"_s);
            details.size = fileValues.value(u"Size"_s).toULongLong();
        }
        done(details);
    };
    connect(first, &QDBusPendingCallWatcher::finished, this, finished);
    connect(second, &QDBusPendingCallWatcher::finished, this, finished);
}

void BluetoothReceiver::finish(const QDBusMessage& response) {
    m_timeout.stop();
    ++m_pendingGeneration;
    m_bus->send(response);
    m_pending.reset();
    m_root.clear();
    if (m_request.isEmpty())
        return;
    m_request.clear();
    emit requestChanged();
}

void BluetoothReceiver::refuse(const QString& reason) {
    if (!m_pending)
        return;
    const auto request = m_request;
    finish(rejection(*m_pending));
    if (!reason.isEmpty())
        emit refused(request.value(u"name"_s).toString(), request.value(u"address"_s).toString(), reason);
}

void BluetoothReceiver::reportRoot(const QString& root) {
    struct stat info{};
    if (m_rootReported || !QDir::isAbsolutePath(root) || stat(QFile::encodeName(root).constData(), &info) != 0 ||
        !(info.st_mode & (S_IWGRP | S_IWOTH)))
        return;
    m_rootReported = true;
    emit rootUnsafe(root);
}

// obexd began a file nobody accepted. It may be done with the question that is still open here: after a
// stall of the shell the request and this arrive together.
void BluetoothReceiver::stopUnasked(const QString& transfer) {
    // Files being sent are on the same service, under /client. Only the agent may cancel.
    if (!m_registered || !transfer.startsWith(u"/org/bluez/obex/server/") || m_cancelled.contains(transfer))
        return;
    qCWarning(lcReceiver) << "obexd began to receive a file that was not accepted here: cancelling it";
    m_cancelled.insert(transfer, {});
    m_bus->send(QDBusMessage::createMethodCall(m_owner, transfer, transferInterface, u"Cancel"_s));
    if (m_pending && m_pending->arguments().first().value<QDBusObjectPath>().path() == transfer)
        refuse(u"timeout"_s);
}

bool BluetoothReceiver::answer(const QString& token, bool accept) {
    if (m_locked || m_request.isEmpty() || token != m_request.value(u"token"_s).toString())
        return false;
    if (!accept) {
        refuse();
        return true;
    }
    // obexd overwrites what it finds there, following links.
    const auto file = m_root + u"/c4-"_s + token;
    struct stat info{};
    if (usableRoot(m_root) != m_root || lstat(QFile::encodeName(file).constData(), &info) == 0 || errno != ENOENT) {
        qCWarning(lcReceiver) << "refused a file: obexd's folder is not usable";
        const auto root = m_root;
        refuse();
        reportRoot(root);
        return false;
    }
    m_rows.append({
        .id = token,
        .transfer = m_pending->arguments().first().value<QDBusObjectPath>().path(),
        .file = file,
        .name = m_request.value(u"name"_s).toString(),
        .address = m_request.value(u"address"_s).toString(),
        .status = u"queued"_s,
        .error = {},
        .size = m_request.value(u"size"_s).toULongLong(),
        .sized = m_request.value(u"sized"_s).toBool(),
    });
    auto reply = m_pending->createReply();
    reply << file;
    // The row first: with neither a question nor a row, the window would close and open again.
    rowsChanged();
    finish(reply);
    return true;
}

QVariantList BluetoothReceiver::transfers() const {
    QVariantList list;
    for (const auto& row : m_rows) {
        list.append(QVariantMap{
            { u"id"_s, row.id },
            { u"incoming"_s, true },
            { u"name"_s, row.name },
            { u"device"_s, row.address },
            { u"size"_s, row.size },
            { u"sized"_s, row.sized },
            { u"root"_s, QFileInfo(row.file).path() },
            { u"transferred"_s, row.transferred },
            { u"status"_s, row.status },
            { u"error"_s, row.error },
        });
    }
    return list;
}

void BluetoothReceiver::rowsChanged() {
    m_progress.stop();
    emit transfersChanged();
}

BluetoothReceiver::Row* BluetoothReceiver::liveRow(const QString& transfer) {
    for (auto& row : m_rows)
        if (!row.transfer.isEmpty() && row.transfer == transfer)
            return &row;
    return nullptr;
}

void BluetoothReceiver::propertiesChanged(
    const QString& interface, const QVariantMap& changed, const QStringList&, const QDBusMessage& signal) {
    if (interface != transferInterface || signal.service() != m_owner)
        return;
    const auto status = changed.value(u"Status"_s).toString();
    auto* const row = liveRow(signal.path());
    if (!row) {
        const auto cancelled = m_cancelled.constFind(signal.path());
        if (status == u"complete" && cancelled != m_cancelled.constEnd() && cancelled->isEmpty())
            qCWarning(lcReceiver) << "too late to cancel: obexd kept that file in its folder, under the sender's name";
        if (status == u"complete" || status == u"error")
            transferEnded(signal.path());
        else if (status == u"active")
            stopUnasked(signal.path());
        return;
    }
    row->size = changed.value(u"Size"_s, row->size).toULongLong();
    row->sized = row->sized || changed.contains(u"Size"_s);
    row->transferred = changed.value(u"Transferred"_s, row->transferred).toULongLong();
    if (status == u"complete") {
        save(*row);
    } else if (status == u"error") {
        // obexd has deleted the partial file, so this is the space it had
        const bool full = row->size > 0 && !fits(QFileInfo(row->file).path(), row->size);
        fail(*row, full ? u"space"_s : u"interrupted"_s);
    } else if (status == u"active") {
        row->status = status;
        rowsChanged();
    } else if (!m_progress.isActive()) {
        m_progress.start(m_timing.progress);
    }
}

// A file sent without an OBEX CONNECT can be active by the time obexd announces its transfer: no
// PropertiesChanged says so then.
void BluetoothReceiver::interfacesAdded(const QDBusMessage& signal) {
    if (signal.service() != m_owner || signal.signature() != u"oa{sa{sv}}")
        return;
    const auto path = signal.arguments().first().value<QDBusObjectPath>().path();
    const auto interfaces = qdbus_cast<QMap<QString, QVariantMap>>(signal.arguments().at(1));
    if (interfaces.value(transferInterface).value(u"Status"_s) == u"active"_s && !liveRow(path))
        stopUnasked(path);
}

void BluetoothReceiver::interfacesRemoved(
    const QDBusObjectPath& path, const QStringList& interfaces, const QDBusMessage& signal) {
    if (signal.service() != m_owner)
        return;
    if (interfaces.contains(transferInterface))
        transferEnded(path.path());
    if (interfaces.contains(sessionInterface))
        emit sessionEnded(path.path());
}

// obexd is done with the file on this path, without having called it complete.
void BluetoothReceiver::transferEnded(const QString& transfer) {
    // obexd deletes a cancelled file, unless it had completed it already.
    const auto file = m_cancelled.take(transfer);
    if (!file.isEmpty())
        unlink(QFile::encodeName(file).constData());
    if (auto* const row = liveRow(transfer))
        fail(*row, u"interrupted"_s);
}

void BluetoothReceiver::fail(Row& row, const QString& reason) {
    row.transfer.clear();
    row.status = reason == u"cancelled" ? reason : u"error"_s;
    row.error = reason;
    const auto ended = row; // a handler can dismiss it
    rowsChanged();
    emit failed(ended.id, ended.name, ended.address, reason);
}

void BluetoothReceiver::save(Row& row) {
    row.transfer.clear();
    row.status = u"saving"_s;
    if (row.size > 0)
        row.transferred = row.size;
    QtConcurrent::run(saveFile, row.file, destination(), m_folder.isEmpty(), row.name, row.size, row.sized)
        .then(this, [this, id = row.id](const Saved& saved) {
            const auto found = std::find_if(m_rows.begin(), m_rows.end(), [&id](const Row& candidate) {
                return candidate.id == id;
            });
            if (found == m_rows.end())
                return;
            if (saved.name.isEmpty()) {
                fail(*found, saved.reason);
                return;
            }
            found->name = saved.name;
            found->status = u"complete"_s;
            const auto address = found->address;
            rowsChanged();
            emit received(id, saved.name, saved.path, address);
        });
    rowsChanged();
}

void BluetoothReceiver::cancel(const QString& id) {
    for (auto& row : m_rows) {
        if (row.id != id || row.transfer.isEmpty())
            continue;
        m_bus->send(QDBusMessage::createMethodCall(m_owner, row.transfer, transferInterface, u"Cancel"_s));
        m_cancelled.insert(row.transfer, row.file);
        fail(row, u"cancelled"_s);
        return;
    }
}

void BluetoothReceiver::dismiss(const QString& id) {
    const auto removed = m_rows.removeIf([&id](const Row& row) {
        return row.id == id && row.status != u"queued" && row.status != u"active" && row.status != u"saving";
    });
    if (removed)
        rowsChanged();
}

} // namespace caelestia4::native

#include "bluetoothreceiver.hpp"
#include "obexd.hpp"

#include <QCoreApplication>
#include <QDBusConnection>
#include <QDBusConnectionInterface>
#include <QDir>
#include <QElapsedTimer>
#include <QFile>
#include <QFileInfo>
#include <QStandardPaths>
#include <QThread>
#include <atomic>
#include <cerrno>
#include <cstdio>
#include <cstdlib>
#include <memory>
#include <sys/stat.h>
#include <unistd.h>

using caelestia4::native::BluetoothReceiver;
using caelestia4::native::ReceiverTiming;

// Stands between the receiver and the kernel, to hold a move, to be a filesystem
// without RENAME_NOREPLACE, and to be a disk that fails.
std::atomic_bool holdMoves = false;
std::atomic_int heldMoves = 0;
std::atomic_int renameError = 0;

extern "C" int __real_renameat2(int, const char*, int, const char*, unsigned);
extern "C" int __wrap_renameat2(int from, const char* a, int to, const char* b, unsigned flags) {
    CHECK(flags == RENAME_NOREPLACE);
    ++heldMoves;
    while (holdMoves)
        QThread::msleep(1);
    --heldMoves;
    if (const int error = renameError) {
        errno = error;
        return -1;
    }
    return __real_renameat2(from, a, to, b, flags);
}

std::atomic_int fileSyncError = 0;
std::atomic_int folderSyncError = 0;
std::atomic_bool replaceCopy = false;

extern "C" int __real_fsync(int);
extern "C" int __wrap_fsync(int fd) {
    struct stat info{};
    CHECK(fstat(fd, &info) == 0);
    if (const int error = S_ISDIR(info.st_mode) ? folderSyncError : fileSyncError) {
        errno = error;
        return -1;
    }
    const int result = __real_fsync(fd);
    // Another program puts its own file in the place of the synced copy.
    const auto path = QFile::symLinkTarget(QString("/proc/self/fd/%1").arg(fd));
    if (replaceCopy && path.endsWith(".part")) {
        QFile other(path);
        CHECK(other.remove() && other.open(QIODevice::WriteOnly) && other.write("other") == 5);
    }
    return result;
}

int lateWarnings = 0;

QByteArray contents(const QString& path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll() : "<unreadable>";
}

int main(int argc, char** argv) {
    CHECK(!qEnvironmentVariableIsEmpty("DBUS_SESSION_BUS_ADDRESS"));
    CHECK(qgetenv("DBUS_SYSTEM_BUS_ADDRESS") == qgetenv("DBUS_SESSION_BUS_ADDRESS"));
    QCoreApplication app(argc, argv);
    const auto home = QDir::homePath();
    const auto elsewhere = qEnvironmentVariable("OTHER");
    CHECK(QStandardPaths::writableLocation(QStandardPaths::DownloadLocation).startsWith(home));

    qInstallMessageHandler([](QtMsgType, const QMessageLogContext&, const QString& text) {
        lateWarnings += text.contains("too late to cancel");
        std::fprintf(stderr, "%s\n", qPrintable(text));
    });

    // obexd accepts by itself at 60 s.
    CHECK(ReceiverTiming{}.answer == 45000 && ReceiverTiming{}.retry == 30000);
    const ReceiverTiming quick{.answer = 4000, .retry = 300, .progress = 200};

    auto first = QDBusConnection::connectToBus(QDBusConnection::SessionBus, "obexd-1");
    auto second = QDBusConnection::connectToBus(QDBusConnection::SessionBus, "obexd-2");
    Obexd obexd(first);
    obexd.root = QFileInfo(home).canonicalFilePath() + "/cache/obexd";
    CHECK(QDir().mkpath(obexd.root));

    const QString session = "/org/bluez/obex/server/session0";
    const QString one = session + "/transfer0", two = "/org/bluez/obex/server/session1/transfer1";

    // Nothing touches the bus before enabling. Enabling activates obexd.
    auto receiver = std::make_unique<BluetoothReceiver>(nullptr, quick);
    CHECK(!receiver->enabled() && receiver->locked() && !receiver->registered() && !receiver->conflict());
    settle(100);
    CHECK(!QFileInfo::exists(home + "/activated"));
    receiver->setEnabled(true);
    WAIT(QFileInfo::exists(home + "/activated"));

    struct Event { QString signal, id, name, address, last; };
    QList<Event> events;
    const auto watch = [&] {
        auto* r = receiver.get();
        QObject::connect(r, &BluetoothReceiver::received,
            [&](const QString& id, const QString& name, const QString& path, const QString& device) {
                events.append({"received", id, name, device, path});
            });
        QObject::connect(r, &BluetoothReceiver::failed,
            [&](const QString& id, const QString& name, const QString& device, const QString& reason) {
                events.append({"failed", id, name, device, reason});
            });
        QObject::connect(r, &BluetoothReceiver::refused,
            [&](const QString& name, const QString& device, const QString& reason) {
                events.append({"refused", {}, name, device, reason});
            });
    };
    watch();
    const auto event = [&](int line) {
        waitFor([&] { return !events.isEmpty(); }, line);
        return events.takeFirst();
    };
#define EVENT() event(__LINE__)
    const auto token = [&] { return receiver->request().value("token").toString(); };
    const auto rejected = [&](const QDBusPendingCall& call, int line) {
        waitFor([&] { return call.isFinished(); }, line);
        if (call.reply().errorName() != "org.bluez.obex.Error.Rejected") {
            std::fprintf(stderr, "bt-receive: not rejected at line %d\n", line);
            std::exit(1);
        }
    };
#define REJECTED(call) rejected(call, __LINE__)
    const auto row = [&](const QString& id) {
        for (const auto& value : receiver->transfers())
            if (value.toMap().value("id") == id)
                return value.toMap();
        return QVariantMap{};
    };
    int updates = 0;
    QObject::connect(receiver.get(), &BluetoothReceiver::transfersChanged, [&] { ++updates; });
    // Accept a file and let obexd open it. Returns its id.
    const auto accept = [&](const QString& path, const QString& name, quint64 size) {
        const auto call = obexd.push(path, name, size);
        WAIT(!token().isEmpty());
        const auto id = token();
        const auto before = updates;
        // Never neither a question nor a row, or the window closes and opens again.
        const auto cleared = QObject::connect(receiver.get(), &BluetoothReceiver::requestChanged, [&] {
            CHECK(token().isEmpty() && updates > before && row(id).value("status") == "queued");
        });
        CHECK(!call.isFinished() && receiver->answer(id, true) && token().isEmpty() && updates > before);
        QObject::disconnect(cleared);
        CHECK(row(id).value("status") == "queued" && row(id).value("incoming").toBool());
        WAIT(call.isFinished());
        obexd.begin(path, call);
        WAIT(row(id).value("status") == "active");
        return id;
    };
    const auto deliver = [&](const QString& name, const QByteArray& data) {
        const auto id = accept(one, name, static_cast<quint64>(data.size()));
        obexd.write(one, data);
        obexd.end(one);
        return id;
    };

    // Another program holds the agent. That is a conflict, retried until it lets go.
    obexd.busy = true;
    obexd.serve();
    WAIT(receiver->conflict());
    CHECK(!receiver->registered() && obexd.attempts == 4);
    WAIT(obexd.attempts >= 6);
    CHECK(receiver->conflict());
    // Files are the other program's business then.
    obexd.setStatus(one, "active");
    settle(50);
    CHECK(obexd.cancels == 0);
    obexd.busy = false;
    WAIT(receiver->registered());
    CHECK(!receiver->conflict() && obexd.registrations == 1);
    CHECK(obexd.client == QDBusConnection::sessionBus().baseService());

    // Locked: refused at once, and the notice still has the name.
    REJECTED(obexd.push(one, "a.txt", 5));
    auto e = EVENT();
    CHECK(e.signal == "refused" && e.name == "a.txt" && e.address == address && e.last == "locked");
    CHECK(token().isEmpty());
    receiver->setLocked(false);

    // Only obexd may ask.
    REJECTED(obexd.ask(second, "AuthorizePush", {QVariant::fromValue(QDBusObjectPath(one))}));
    REJECTED(obexd.ask(first, "AuthorizePush", {QString("wrong type")}));
    REJECTED(obexd.ask(first, "Unknown"));
    CHECK(token().isEmpty() && events.isEmpty());

    // One question at a time; reject.
    auto call = obexd.push(one, "../..//.b\u202Egpj.exe\n", 5);
    WAIT(!token().isEmpty());
    auto request = receiver->request();
    CHECK(request.value("name") == "bgpj.exe" && request.value("address") == address);
    CHECK(request.value("size") == 5 && request.value("session") == session);
    REJECTED(obexd.push(two, "c.txt", 5));
    e = EVENT();
    CHECK(e.name == "c.txt" && e.last == "busy");
    CHECK(!receiver->answer("other", true) && !receiver->answer("", false) && !call.isFinished());
    REJECTED(obexd.ask(second, "Cancel"));
    CHECK(token() == request.value("token"));
    CHECK(receiver->answer(token(), false));
    REJECTED(call);
    CHECK(!receiver->answer(request.value("token").toString(), true) && receiver->transfers().isEmpty());

    // Lock, disable, timeout (also when obexd does not describe the file), and the peer giving up.
    call = obexd.push(one, "a.txt", 0);
    WAIT(!token().isEmpty());
    const auto stale = token();
    receiver->setLocked(true);
    REJECTED(call);
    CHECK(EVENT().last == "locked" && !receiver->answer(stale, true));
    receiver->setLocked(false);
    call = obexd.push(one, "a.txt", 0);
    WAIT(!token().isEmpty());
    receiver->setEnabled(false);
    REJECTED(call);
    CHECK(!receiver->registered() && token().isEmpty());
    WAIT(obexd.removals == 1);
    receiver->setEnabled(true);
    WAIT(receiver->registered() && obexd.registrations == 2);
    call = obexd.push(one, "a.txt", 0);
    WAIT(!token().isEmpty());
    REJECTED(call);
    e = EVENT();
    CHECK(e.name == "a.txt" && e.last == "timeout" && token().isEmpty());
    obexd.mute = true;
    REJECTED(obexd.push(one, "a.txt", 0));
    CHECK(EVENT().last == "timeout");
    obexd.mute = false;
    call = obexd.push(one, "a.txt", 0);
    WAIT(!token().isEmpty());
    obexd.ask(first, "Cancel");
    WAIT(token().isEmpty());
    REJECTED(call);
    CHECK(events.isEmpty());

    // Too large, and roots that cannot be trusted.
    REJECTED(obexd.push(one, "big.iso", quint64(1) << 60));
    e = EVENT();
    CHECK(e.name == "big.iso" && e.last == "space");
    QStringList unsafe;
    QObject::connect(receiver.get(), &BluetoothReceiver::rootUnsafe, [&](const QString& path) { unsafe.append(path); });
    const auto root = obexd.root;
    for (const QString& bad : {QString(), QString("relative"), QString("/proc"), root + "/missing"}) {
        obexd.root = bad;
        REJECTED(obexd.push(one, "a.txt", 5));
    }
    obexd.root = root;
    for (const mode_t mode : {0770, 0707}) {
        CHECK(chmod(QFile::encodeName(root).constData(), mode) == 0);
        REJECTED(obexd.push(one, "a.txt", 5));
    }
    CHECK(chmod(QFile::encodeName(root).constData(), 0700) == 0);
    CHECK(token().isEmpty() && events.isEmpty());
    CHECK(unsafe == QStringList{root}); // said once, and only for the folder others can write to

    // The answered path must be free when the question is answered.
    call = obexd.push(one, "a.txt", 5);
    WAIT(!token().isEmpty());
    const auto taken = root + "/c4-" + token();
    CHECK(QFile::link("/nowhere", taken));
    CHECK(!receiver->answer(token(), true));
    REJECTED(call);
    CHECK(QFile::remove(taken) && receiver->transfers().isEmpty());

    // Downloads is created. Names are cleaned, kept short and never replace a file.
    const auto downloads = QStandardPaths::writableLocation(QStandardPaths::DownloadLocation);
    QDir().rmdir(downloads);
    auto id = deliver("photo.tar.gz", "first");
    e = EVENT();
    CHECK(e.signal == "received" && e.id == id && e.address == address && e.last == downloads + "/photo.tar.gz");
    CHECK(contents(e.last) == "first");
    struct stat info{};
    CHECK(stat(QFile::encodeName(e.last).constData(), &info) == 0 && (info.st_mode & 0777) == 0600);
    CHECK(row(id).value("status") == "complete" && row(id).value("device") == address);
    receiver->dismiss(id);
    CHECK(receiver->transfers().isEmpty());
    const QString longName = QString(200, QChar(0x1EC7)) + ".jpeg"; // three bytes each
    const std::pair<QString, QString> names[] = {
        {"photo.tar.gz", "photo (2).tar.gz"}, {"photo.tar.gz", "photo (3).tar.gz"},
        {QString(), "file"}, {" ... ", "file (2)"}, {".bashrc", "bashrc"}, {"notes", "notes"}, {"notes", "notes (2)"},
        {"Mr. Smith. ", "Mr. Smith"}, {"Mr. Smith", "Mr. Smith (2)"},
        {"a\tb\u2066c\u2028.txt", "abc.txt"}, {QString::fromUtf8("ti\u1EBFng Vi\u1EC7t \U0001F600.png"), QString::fromUtf8("ti\u1EBFng Vi\u1EC7t \U0001F600.png")},
        {longName, QString(83, QChar(0x1EC7)) + ".jpeg"}, {longName, QString(82, QChar(0x1EC7)) + " (2).jpeg"},
    };
    for (const auto& [sent, saved] : names) {
        deliver(sent, "data");
        e = EVENT();
        CHECK(e.signal == "received" && e.last == downloads + "/" + saved && e.name == saved);
        CHECK(contents(e.last) == "data" && e.name.toUtf8().size() <= 255);
    }
    CHECK(contents(downloads + "/photo.tar.gz") == "first");

    // An empty file has a size, 0. That isn't the same as none.
    for (const bool sized : {true, false}) {
        call = obexd.push(one, "empty.txt", 0);
        obexd.transfers[one].sized = sized;
        WAIT(!token().isEmpty());
        CHECK(receiver->request().value("sized") == sized && receiver->request().value("size") == 0);
        id = token();
        CHECK(receiver->answer(id, true));
        WAIT(call.isFinished());
        obexd.begin(one, call);
        obexd.end(one);
        e = EVENT();
        CHECK(e.signal == "received" && QFileInfo(e.last).size() == 0 && row(id).value("sized") == sized);
    }

    // Several files on one Transfer1 path while the first is still being moved.
    holdMoves = true;
    const auto left = accept(one, "same.txt", 5);
    obexd.write(one, "11111");
    obexd.end(one);
    WAIT(heldMoves == 1);
    CHECK(row(left).value("status") == "saving"); // no Cancel any more
    receiver->dismiss(left);
    const auto right = accept(one, "same.txt", 7);
    receiver->cancel(left); // too late, and not the other file
    CHECK(obexd.cancels == 0);
    obexd.write(one, "222");
    WAIT(row(right).value("transferred") == 3);
    CHECK(row(left).value("transferred") == 5 && row(left).value("size") == 5);
    receiver->dismiss(right); // still running
    obexd.write(one, "2222");
    obexd.end(one);
    WAIT(heldMoves == 2);
    CHECK(events.isEmpty());
    holdMoves = false;
    WAIT(events.size() == 2);
    for (const auto& item : std::as_const(events))
        CHECK(item.signal == "received" && contents(item.last) == (item.id == left ? "11111" : "2222222"));
    CHECK(events[0].id != events[1].id && events[0].last != events[1].last);
    events.clear();

    // Progress reaches QML at most about five times a second.
    id = accept(one, "slow.bin", 1000);
    updates = 0;
    QElapsedTimer elapsed;
    elapsed.start();
    for (int i = 0; i < 100; ++i) {
        obexd.write(one, QByteArray(10, 'x'));
        settle(5);
    }
    CHECK(updates >= 1 && updates <= elapsed.elapsed() / quick.progress + 1);

    // Cancel: from the agent's connection, and it never turns into complete.
    receiver->cancel(id);
    e = EVENT();
    CHECK(e.signal == "failed" && e.id == id && e.last == "cancelled" && row(id).value("status") == "cancelled");
    WAIT(obexd.cancels == 1);
    CHECK(obexd.transfers[one].aborted);
    // It crossed obexd's own "complete": the file they cancelled does not stay behind.
    auto file = obexd.transfers[one].file;
    CHECK(QFileInfo::exists(file));
    obexd.setStatus(one, "complete");
    WAIT(!QFileInfo::exists(file));
    receiver->cancel(id);
    settle(50);
    CHECK(events.isEmpty() && obexd.cancels == 1 && row(id).value("status") == "cancelled");

    // Cancelled before obexd began: its late start is that file's, already being cancelled.
    call = obexd.push(one, "early.txt", 5);
    WAIT(!token().isEmpty());
    id = token();
    CHECK(receiver->answer(id, true));
    receiver->cancel(id);
    CHECK(EVENT().last == "cancelled");
    WAIT(obexd.cancels == 2 && call.isFinished());
    obexd.begin(one, call);
    obexd.end(one);
    settle(50);
    CHECK(events.isEmpty() && obexd.cancels == 2);

    // obexd took a file without asking (--auto-accept): cancelled, not shown, not moved. A question about
    // another file stays, and files being sent are left alone.
    const auto unasked = root + "/unasked.txt";
    QFile written(unasked);
    CHECK(written.open(QIODevice::WriteOnly) && written.write("data") == 4 && written.flush());
    const auto rows = receiver->transfers();
    call = obexd.push(two, "asked.txt", 5);
    WAIT(!token().isEmpty());
    obexd.setStatus("/org/bluez/obex/client/session0/transfer0", "active");
    obexd.transfers[one] = {.name = "unasked.txt", .file = unasked, .size = 4};
    obexd.setStatus(one, "queued");
    obexd.setStatus(one, "active");
    WAIT(obexd.cancels == 3 && obexd.transfers[one].aborted);
    obexd.setStatus(one, "complete");
    settle(50);
    CHECK(obexd.cancels == 3 && events.isEmpty() && receiver->transfers() == rows && contents(unasked) == "data");
    CHECK(!QFileInfo::exists(downloads + "/unasked.txt") && !call.isFinished());

    // The shell was stuck, and obexd stopped waiting: with the question still open, and with
    // both arriving at once.
    obexd.setStatus(two, "active");
    waitFor([&] { return call.isFinished(); }, __LINE__, quick.answer / 2); // not by the timer
    REJECTED(call);
    e = EVENT();
    CHECK(e.name == "asked.txt" && e.last == "timeout" && token().isEmpty());
    WAIT(obexd.cancels == 4 && obexd.transfers[two].aborted);
    call = obexd.push(two, "stuck.txt", 5);
    obexd.setStatus(two, "active");
    waitFor([&] { return call.isFinished(); }, __LINE__, quick.answer / 2); // not by the timer
    REJECTED(call);
    CHECK(EVENT().last == "timeout");
    WAIT(obexd.cancels == 5);
    obexd.setStatus(two, "complete");
    settle(50);
    CHECK(events.isEmpty() && token().isEmpty() && receiver->transfers() == rows);

    // Active when obexd announces it, as without an OBEX CONNECT.
    obexd.announce("/org/bluez/obex/client/session0/transfer0", "active");
    obexd.announce(one, "queued");
    settle(50);
    CHECK(obexd.cancels == 5);
    obexd.announce(one, "active");
    WAIT(obexd.cancels == 6 && obexd.transfers[one].aborted);
    CHECK(lateWarnings == 2);
    obexd.setStatus(one, "error");

    // The sender hangs up while the question is open: obexd takes the file by itself, and a small one is
    // complete before the Cancel. It stays in the root, and only the log says so.
    call = obexd.push(one, "unasked.txt", 4);
    WAIT(!token().isEmpty());
    obexd.ask(first, "Cancel");
    obexd.setStatus(one, "active");
    obexd.setStatus(one, "complete");
    WAIT(obexd.cancels == 7 && lateWarnings == 3);
    REJECTED(call);
    CHECK(events.isEmpty() && token().isEmpty() && receiver->transfers() == rows && contents(unasked) == "data");
    CHECK(!QFileInfo::exists(downloads + "/unasked.txt"));

    // Session gone, a failed transfer, and a new question on the path of an unfinished one.
    id = accept(one, "gone.txt", 0);
    obexd.write(one, "part");
    file = obexd.transfers[one].file;
    QStringList ended;
    QObject::connect(receiver.get(), &BluetoothReceiver::sessionEnded, [&](const QString& path) { ended.append(path); });
    obexd.remove(one);
    e = EVENT();
    WAIT(ended == QStringList{session});
    CHECK(e.id == id && e.last == "interrupted" && row(id).value("error") == "interrupted");
    obexd.setStatus(one, "complete");
    settle(50);
    CHECK(events.isEmpty() && row(id).value("status") == "error" && contents(file) == "part");
    id = accept(one, "short.txt", 9);
    obexd.write(one, "part");
    obexd.end(one);
    e = EVENT();
    CHECK(e.id == id && e.last == "interrupted");
    id = accept(one, "lost.txt", 9);
    call = obexd.push(one, "next.txt", 9);
    e = EVENT();
    CHECK(e.id == id && e.last == "interrupted");
    WAIT(!token().isEmpty());
    CHECK(receiver->answer(token(), false));
    REJECTED(call);

    // "Complete", but short: the data stays with obexd.
    id = accept(one, "short.txt", 9);
    obexd.write(one, "part");
    file = obexd.transfers[one].file;
    obexd.setStatus(one, "complete");
    e = EVENT();
    CHECK(e.id == id && e.last == "interrupted" && contents(file) == "part");
    CHECK(!QFileInfo::exists(downloads + "/short.txt"));

    // Something else in the file's place.
    const auto victim = home + "/victim";
    QFile owned(victim);
    CHECK(owned.open(QIODevice::WriteOnly) && owned.write("mine") == 4 && owned.flush());
    for (const bool fifo : {false, true}) {
        id = accept(one, "planted.txt", 0);
        file = obexd.transfers[one].file;
        CHECK(QFile::remove(file));
        if (fifo)
            CHECK(mkfifo(QFile::encodeName(file).constData(), 0600) == 0);
        else
            CHECK(QFile::link(victim, file));
        obexd.setStatus(one, "complete");
        e = EVENT();
        CHECK(e.id == id && e.last == "save" && !QFileInfo(downloads + "/planted.txt").isSymLink());
        CHECK(!QFileInfo::exists(downloads + "/planted.txt") && contents(victim) == "mine");
    }

    // The data must be on disk before the file gets its name.
    fileSyncError = EIO;
    id = deliver("unsynced.txt", "kept");
    file = obexd.transfers[one].file;
    e = EVENT();
    CHECK(e.id == id && e.last == "save" && contents(file) == "kept");
    CHECK(!QFileInfo::exists(downloads + "/unsynced.txt"));
    fileSyncError = 0;

    // Folders that do not work keep the data in obexd's root.
    QFile plain(home + "/plain");
    CHECK(plain.open(QIODevice::WriteOnly) && QDir().mkdir(home + "/closed"));
    CHECK(chmod(QFile::encodeName(home + "/closed").constData(), 0500) == 0);
    QStringList folders{home + "/missing", home + "/plain", "relative"};
    if (geteuid() != 0)
        folders.append(home + "/closed");
    for (const auto& folder : std::as_const(folders)) {
        receiver->setFolder(folder);
        id = deliver("kept.txt", "kept");
        file = obexd.transfers[one].file;
        e = EVENT();
        CHECK(e.id == id && e.last == "folder" && contents(file) == "kept");
        CHECK(row(id).value("status") == "error" && row(id).value("root") == root);
    }
    CHECK(!QFileInfo::exists(home + "/missing"));

    // A folder with spaces and other letters, on another filesystem, without NOREPLACE, and full.
    const auto folder = elsewhere + QString::fromUtf8("/T\u1EA3i v\u1EC1 \u00E9t\u00E9");
    CHECK(QDir().mkdir(folder));
    receiver->setFolder(folder);
    struct stat here{}, there{};
    CHECK(stat(QFile::encodeName(root).constData(), &here) == 0);
    CHECK(stat(QFile::encodeName(folder).constData(), &there) == 0);
    if (here.st_dev == there.st_dev)
        std::fprintf(stderr, "bt-receive: only one filesystem here, so no copy between two\n");
    const QByteArray large(3000000, 'z');
    int copies = 0;
    for (const int error : {0, 0, EINVAL, EINVAL}) {
        renameError = error;
        deliver("big.bin", large);
        file = obexd.transfers[one].file;
        e = EVENT();
        CHECK(e.signal == "received" && !QFileInfo::exists(file));
        CHECK(e.last == folder + (++copies == 1 ? QString("/big.bin") : QString("/big (%1).bin").arg(copies)));
        CHECK(contents(e.last) == large);
        CHECK(stat(QFile::encodeName(e.last).constData(), &info) == 0 && (info.st_mode & 0777) == 0600);
    }
    for (const int error : {ENOSPC, EIO}) {
        renameError = error;
        deliver("kept.txt", "kept");
        file = obexd.transfers[one].file;
        CHECK(EVENT().last == (error == EIO ? "save" : "full") && contents(file) == "kept");
    }
    // The new name may not be on disk: the copy in the root stays. Unless the filesystem can never tell.
    renameError = EINVAL;
    for (const int error : {EIO, EINVAL}) {
        folderSyncError = error;
        deliver("big.bin", large);
        file = obexd.transfers[one].file;
        CHECK(EVENT().signal == "received" && QFileInfo::exists(file) == (error == EIO));
        ++copies;
    }
    folderSyncError = 0;
    CHECK(QDir(folder).entryList(QDir::Files | QDir::Hidden).size() == copies);
    // The copy was replaced before it got its name, by a rename or a link: the received file is not deleted, and
    // neither is the other program's.
    replaceCopy = true;
    for (const int error : {0, EINVAL}) {
        if (!error && here.st_dev == there.st_dev)
            continue;
        renameError = error;
        const QString name = error ? "linked.txt" : "renamed.txt";
        deliver(name, "received");
        file = obexd.transfers[one].file;
        CHECK(EVENT().last == "save" && contents(file) == "received" && contents(folder + "/" + name) == "other");
        const auto temporary = folder + "/." + QFileInfo(file).fileName() + ".part";
        CHECK(QFileInfo::exists(temporary) == (error != 0));
    }
    replaceCopy = false;
    renameError = 0;
    receiver->setFolder({});

    // Turning it off does not lose an accepted file.
    id = accept(one, "after.txt", 4);
    receiver->setEnabled(false);
    WAIT(obexd.removals == 2);
    obexd.write(one, "data");
    obexd.end(one);
    e = EVENT();
    CHECK(e.id == id && e.signal == "received" && contents(e.last) == "data");
    receiver->setEnabled(true);
    WAIT(receiver->registered());

    // obexd restarts under another connection, mid-file and mid-question.
    id = accept(one, "restart.txt", 9);
    call = obexd.push(two, "a.txt", 5);
    WAIT(!token().isEmpty());
    CHECK(QFile::remove(home + "/activated"));
    Obexd next(second);
    next.root = root;
    CHECK(first.unregisterService("org.bluez.obex"));
    WAIT(!receiver->registered() && token().isEmpty());
    REJECTED(call);
    e = EVENT();
    CHECK(e.id == id && e.last == "interrupted");
    WAIT(QFileInfo::exists(home + "/activated")); // it is started again
    next.serve();
    WAIT(receiver->registered() && next.registrations == 1);
    // The new one may be told again that its folder isn't safe.
    CHECK(unsafe.size() == 1 && chmod(QFile::encodeName(root).constData(), 0770) == 0);
    REJECTED(next.push(one, "a.txt", 5));
    CHECK(chmod(QFile::encodeName(root).constData(), 0700) == 0 && unsafe.size() == 2);
    REJECTED(obexd.push(one, "a.txt", 5)); // the old one no longer counts
    CHECK(token().isEmpty());

    // Released: register again.
    next.ask(second, "Release");
    next.client.clear();
    WAIT(!receiver->registered());
    WAIT(receiver->registered() && next.registrations == 2);

    // Reload with a question open. A request that crosses UnregisterAgent must not get QtDBus's
    // UnknownObject, which obexd takes for a yes.
    events.clear();
    call = next.push(one, "a.txt", 5);
    WAIT(!token().isEmpty());
    next.deaf = true;
    receiver.reset();
    REJECTED(call);
    REJECTED(next.push(one, "b.txt", 5));
    CHECK(events.isEmpty());
    next.deaf = false;

    // A disabled receiver that goes, and one that was never enabled.
    next.client.clear();
    receiver = std::make_unique<BluetoothReceiver>(nullptr, quick);
    receiver->setLocked(false);
    receiver->setEnabled(true);
    WAIT(receiver->registered());
    call = next.push(one, "a.txt", 5);
    receiver->setEnabled(false);
    receiver.reset();
    REJECTED(call);
    WAIT(next.removals == 1);
    receiver = std::make_unique<BluetoothReceiver>();
    receiver.reset();
}

#include "core/fileoperations.hpp"
#include <QDir>
#include <QFile>
#include <QGuiApplication>
#include <QTemporaryDir>
#include <QThread>
#include <QStandardPaths>
#include <cstdio>
#include <atomic>
#include <cerrno>
#include <sys/stat.h>
#include <unistd.h>
#include <QRegularExpression>

// Only the test executable sees these failures, never the packaged app.
static bool stopAfterHop = false;
static QByteArray firstHop;
static std::atomic_bool unsupported = false;
static std::atomic_bool failSync = false;
extern "C" int __real_renameat2(int, const char*, int, const char*, unsigned);
extern "C" int __wrap_renameat2(int source, const char* from, int target, const char* to, unsigned flags) {
    const QByteArray path(from);
    if (stopAfterHop) {
        if (firstHop.isEmpty())
            firstHop = to;
        else {
            // Leave the first hop on disk, as if interrupted before publication.
            errno = EIO;
            return -1;
        }
    }
    if (path.endsWith("/from/blocked-trash") || path.endsWith("/from/unsynced")) {
        errno = EXDEV;
        return -1;
    }
    if (unsupported && flags) {
        errno = EOPNOTSUPP;
        return -1;
    }
    return __real_renameat2(source, from, target, to, flags);
}

extern "C" int __wrap_syncfs(int) {
    if (!failSync)
        return 0;
    errno = EIO;
    return -1;
}

static void put(const QString& path, const QByteArray& data = "old") {
    QFile file(path);
    if (!file.open(QIODevice::NewOnly | QIODevice::WriteOnly) || file.write(data) != data.size())
        qFatal("Fixture creation failed");
}

static bool has(const QString& path, const QByteArray& data = "old") {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) && file.readAll() == data;
}

int main(int argc, char** argv) {
    QTemporaryDir home(QDir::currentPath() + "/atlas-test-XXXXXX");
    if (!home.isValid())
        return 2;
    for (auto key : {"HOME", "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_RUNTIME_DIR", "XDG_CACHE_HOME"})
        qputenv(key, home.path().toUtf8());
    qputenv("QT_QPA_PLATFORM", "offscreen");
    QGuiApplication app(argc, argv);
    auto* op = atlas::core::FileOperations::instance();
    auto wait = [&] {
        while (op->progress()->running()) {
            app.processEvents();
            QThread::msleep(1);
        }
    };
    int failures = 0;
    auto check = [&](bool ok, const char* what) {
        if (!ok) {
            std::fprintf(stderr, "FAIL %s\n", what);
            ++failures;
        }
    };

    const auto a = home.path() + "/from/";
    const auto b = home.path() + "/to/";
    if (!QDir().mkpath(a + "folder") || !QDir().mkpath(b + "folder"))
        return 2;
    put(a + "move.txt", "new");
    put(b + "move.txt");
    op->moveFiles({a + "move.txt"}, b);
    wait();
    check(has(b + "move.txt"), "move overwrote original");
    check(has(b + "move (2).txt", "new"), "move did not number incoming file");
    op->undo();
    wait();
    check(has(a + "move.txt", "new") && has(b + "move.txt"), "undo numbered move");
    put(a + "copy.txt", "new");
    put(b + "copy.txt");
    put(b + "copy (2).txt");
    op->copyFiles({a + "copy.txt"}, b);
    wait();
    check(has(b + "copy.txt") && has(b + "copy (2).txt"), "copy overwrote original");
    check(has(b + "copy (3).txt", "new"), "copy did not skip occupied number");

    QTemporaryDir other;
    if (!other.isValid()) return 2;
    put(a + "cross", "new");
    put(other.filePath("cross"));
    op->moveFiles({a + "cross"}, other.path());
    wait();
    check(has(other.filePath("cross")) && has(other.filePath("cross (2)"), "new") &&
          !QFileInfo::exists(a + "cross"), "temporary filesystem move");
    op->undo();
    wait();
    check(has(a + "cross", "new") && has(other.filePath("cross")), "temporary filesystem undo");

    put(a + "partial", "new");
    put(b + "partial.atlas-partial");
    op->copyFiles({a + "partial"}, b);
    wait();
    check(has(b + "partial.atlas-partial"), "copy removed existing temporary name");
    check(has(b + "partial", "new"), "copy using fresh temporary name");

    put(a + "folder/f", "new");
    put(b + "folder/f");
    op->moveFiles({a + "folder"}, b);
    wait();
    check(has(b + "folder/f"), "folder merge overwrote child");
    check(has(b + "folder (2)/f", "new"), "numbered folder");

    put(a + "item", "new");
    if (!QFile::link(a + "absent", b + "item"))
        return 2;
    op->copyFiles({a + "item"}, b);
    wait();
    check(QFileInfo(b + "item").isSymLink(), "copy removed dangling link");
    check(has(b + "item (2)", "new"), "numbered copy beside dangling link");

    put(a + "new.txt");
    op->createFile(a, "new.txt", "new");
    check(has(a + "new.txt"), "create overwrote original");
    check(has(a + "new (2).txt", "new"), "numbered creation");
    put(a + "rename", "new");
    put(a + "taken");
    op->renameFile(a + "rename", "taken");
    check(has(a + "taken"), "rename overwrote original");
    check(has(a + "taken (2)", "new"), "numbered rename");

    put(a + "first", "one");
    put(a + "second", "two");
    op->bulkRename({a + "first", a + "second"}, {"second", "first"});
    check(has(a + "second", "one") && has(a + "first", "two"), "batch swap");
    op->undo();
    check(has(a + "first", "one") && has(a + "second", "two"), "undo batch swap");
    op->redo();
    check(has(a + "second", "one") && has(a + "first", "two"), "redo batch swap");

    put(a + "undo", "new");
    op->moveFiles({a + "undo"}, b);
    wait();
    put(a + "undo");
    op->undo();
    wait();
    check(has(a + "undo"), "undo move overwrote original");
    check(has(a + "undo (2)", "new"), "numbered undo");
    op->redo();
    wait();
    check(has(a + "undo") && has(b + "undo", "new"), "redo moved wrong file");

    put(a + "restored", "new");
    op->moveToTrash({a + "restored"});
    wait();
    put(a + "restored");
    op->undo();
    wait();
    check(has(a + "restored"), "restore overwrote original");
    check(has(a + "restored (2)", "new"), "numbered restore");
    if (!QStandardPaths::findExecutable("rsync").isEmpty()) {
        op->setTransferEngine(atlas::core::FileOperations::RsyncEngine);
        put(a + "sync", "new");
        put(b + "sync");
        op->moveFiles({a + "sync"}, b);
        wait();
        check(has(b + "sync"), "rsync move overwrote original");
        check(has(b + "sync (2)", "new") && !QFileInfo::exists(a + "sync"), "numbered rsync move");
    }

    if (!QStandardPaths::findExecutable("tar").isEmpty() && !QStandardPaths::findExecutable("gzip").isEmpty()) {
        put(a + "member", "new");
        put(b + "member");
        put(b + "taken.tar.gz");
        op->createArchive({a + "member"}, b + "taken.tar.gz", "tar.gz");
        wait();
        check(has(b + "taken.tar.gz"), "archive creation overwrote original");
        check(QFileInfo::exists(b + "taken (2).tar.gz"), "numbered archive creation");
        op->createArchive({a + "member"}, a + "fresh.tar.gz", "tar.gz");
        wait();
        op->extractArchive(a + "fresh.tar.gz", b);
        wait();
        check(has(b + "member"), "archive extraction overwrote original");
        check(has(b + "member (2)", "new"), "numbered archive extraction");
    }
    using atlas::core::FileOperations;
    bool succeeded = false;
    QString status;
    QObject::connect(op, &FileOperations::operationFinished, &app, [&](bool ok, const QString& text) {
        succeeded = ok;
        status = text;
    });

    // A source-consuming custom command must keep its output even on failure.
    op->setTransferEngine(FileOperations::CustomEngine);
    put(a + "custom1");
    put(a + "custom2");
    op->setCustomCommand("mv -- %F %d && echo x >> calls; exit 1");
    op->copyFiles({a + "custom1", a + "custom2"}, b);
    wait();
    check(!succeeded && has(b + "custom1") && has(b + "custom2") && has(b + "calls", "x\n"),
          "L1 custom command lost data or did not run once at destination");

    op->setTransferEngine(FileOperations::StandardEngine);
    const QString trash = home.filePath("Trash/files/");
    const QString info = home.filePath("Trash/info/");
    const QString blocked = a + "blocked-trash";
    if (!QDir().mkpath(blocked + "/locked")) return 2;
    put(blocked + "/locked/child");
    if (::chmod(QFile::encodeName(blocked + "/locked"), 0555)) return 2;
    op->moveToTrash({blocked});
    wait();
    check(!succeeded && status.contains("blocked-trash") && has(trash + "blocked-trash/locked/child") &&
          QFile::exists(info + "blocked-trash.trashinfo"), "L2 missing metadata or source removal warning");
    ::chmod(QFile::encodeName(blocked + "/locked"), 0755);
    op->restoreFromTrash(info + "blocked-trash.trashinfo");
    check(has(a + "blocked-trash (2)/locked/child"), "L2 published trash was not restorable");

    op->createDirectory(a, "populated");
    put(a + "populated/child");
    op->undo();
    wait();
    check(has(trash + "populated/child"), "L3 undo discarded folder contents");
    op->redo();
    wait();
    check(has(a + "populated/child"), "L3 redo lost folder contents");
    op->createFile(a, "edited", "");
    QFile edited(a + "edited");
    if (!edited.open(QIODevice::WriteOnly) || edited.write("changed") != 7) return 2;
    edited.close();
    op->undo();
    wait();
    check(has(trash + "edited", "changed"), "L3 undo discarded edited file");
    op->redo();
    wait();
    check(has(a + "edited", "changed"), "L3 redo lost edits");
    op->createFile(a, "replaced", "");
    if (!QFile::rename(a + "replaced", a + "previous")) return 2;
    put(a + "replaced", "");
    op->undo();
    wait();
    check(has(trash + "replaced", ""), "L3 undo discarded replacement inode");

    put(a + "unsynced");
    failSync = true;
    op->moveFiles({a + "unsynced"}, b);
    wait();
    failSync = false;
    check(!succeeded && has(a + "unsynced"), "L4 source lost after failed sync");

    // Alias the parent to simulate two spellings resolving to a single entry.
    if (!QFile::link(QDir::cleanPath(a), home.filePath("FROM"))) return 2;
    put(a + "case.txt");
    op->renameFile(a + "case.txt", "../FROM/case.txt");
    check(succeeded && has(a + "case.txt") && !QFile::exists(a + "case (2).txt"),
          "B1 same entry was numbered");

    unsupported = true;
    put(a + "remote");
    op->copyFiles({a + "remote"}, b);
    wait();
    check(has(b + "remote"), "B2 copy without rename flags");
    op->renameFile(a + "remote", "renamed");
    check(has(a + "renamed"), "B2 rename without rename flags");
    put(a + "remote-move");
    op->moveFiles({a + "remote-move"}, b);
    wait();
    check(has(b + "remote-move") && !QFile::exists(a + "remote-move"), "B2 move without rename flags");
    op->extractArchive(a + "fresh.tar.gz", b);
    wait();
    check(has(b + "member (3)", "new"), "B2 extract without rename flags");
    if (!QDir().mkdir(a + "unsupported-dir")) return 2;
    op->copyFiles({a + "unsupported-dir"}, b);
    wait();
    check(!succeeded && status.contains("filesystem") && QFileInfo(a + "unsupported-dir").isDir(),
          "B2 unsupported directory needs an explanation");
    unsupported = false;

    const auto oldPath = qgetenv("PATH");
    const auto realRsync = QStandardPaths::findExecutable("rsync");
    if (realRsync.isEmpty()) return 2;
    const auto wrapper = home.filePath("rsync");
    put(wrapper, "#!/bin/sh\necho x >> \"$HOME/rsync-count\"\nexec \"$REAL_RSYNC\" \"$@\"\n");
    if (::chmod(QFile::encodeName(wrapper), 0700)) return 2;
    qputenv("PATH", QFile::encodeName(home.path()) + ":" + oldPath);
    qputenv("REAL_RSYNC", QFile::encodeName(realRsync));
    op->setTransferEngine(FileOperations::RsyncEngine);
    put(a + "r1");
    put(a + "r2");
    put(b + "r2", "keep");
    op->copyFiles({a + "r1", a + "r2"}, b);
    wait();
    check(has(b + "r1") && has(b + "r2", "keep") && has(b + "r2 (2)") && has(home.filePath("rsync-count"), "x\n"),
          "B3 expected one rsync invocation per batch");
    qputenv("PATH", oldPath);
    op->setTransferEngine(FileOperations::StandardEngine);

    if (!QDir().mkdir(a + "special") || ::mkfifo(QFile::encodeName(a + "special/fifo"), 0600)) return 2;
    put(a + "special/regular");
    op->copyFiles({a + "special"}, b);
    wait();
    check(has(b + "special/regular") && !QFile::exists(b + "special/fifo") &&
          status.contains("skipped", Qt::CaseInsensitive), "B4 special entry blocked copy or went unreported");

    check(!op->completedTasks().isEmpty() &&
          op->completedTasks().first().toMap().value("message").toString().contains("skipped"),
          "B4 skip warning missing from Operations");
    if (!QFile::link(a + "absent", trash + "broken")) return 2;
    op->emptyTrash();
    wait();
    check(!QFileInfo(trash + "broken").isSymLink(), "M1 dangling link left in trash");

    if (!QDir().mkdir(b + "New Folder")) return 2;
    put(a + "selected");
    QString created;
    const bool returned = QMetaObject::invokeMethod(op, "createDirectory", Q_RETURN_ARG(QString, created),
                                                    Q_ARG(QString, b), Q_ARG(QString, QString("New Folder")));
    if (returned && !created.isEmpty()) {
        op->moveFiles({a + "selected"}, created);
        wait();
    }
    check(has(b + "New Folder (2)/selected") && !QFile::exists(b + "New Folder/selected"),
          "M8 move must target the newly created folder");
    QFile mainQml(QString::fromLocal8Bit(argv[1]));
    if (!mainQml.open(QIODevice::ReadOnly)) return 2;
    check(QRegularExpression(R"(\b(\w+)\s*=\s*FileOperations\.createDirectory\(pendingDrop\.dest,\s*text\)[^}]*FileOperations\.moveFiles\(pendingDrop\.sources,\s*\1\))")
              .match(QString::fromUtf8(mainQml.readAll())).hasMatch(), "M8 QML ignored actual folder path");

    // A missing creation must not keep older history out of reach.
    put(a + "older");
    op->renameFile(a + "older", "later");
    op->createFile(a, "gone", "");
    if (!QFile::remove(a + "gone")) return 2;
    status.clear();
    op->undo();
    wait();
    check(!succeeded && status.contains("gone"), "N1 missing undo was not reported");
    op->undo();
    wait();
    check(has(a + "older"), "N1 missing file blocked an older undo");

    // Queue two redos, then remove the trashed creation needed by the first.
    op->createDirectory(a, "history");
    put(a + "history/edited");
    op->createFile(a, "next", "");
    op->undo();
    wait();
    op->undo();
    wait();
    op->emptyTrash();
    wait();
    status.clear();
    op->redo();
    check(!succeeded && status.contains("history"), "N1 missing redo was not reported");
    op->redo();
    check(QFileInfo::exists(a + "next") && !op->canRedo(), "N1 emptied trash blocked next redo");

    put(a + "visible");
    put(a + "visible.atlas-rename-0", "reserved");
    stopAfterHop = true;
    op->renameFile(a + "visible", "../FROM/visible");
    stopAfterHop = false;
    check(!succeeded && has(a + "visible.atlas-rename-0", "reserved") &&
          has(a + "visible.atlas-rename-1") && status.contains("visible.atlas-rename-1"),
          "N3 interrupted rename needs an exclusive visible recovery name");

    return failures ? 1 : 0;
}

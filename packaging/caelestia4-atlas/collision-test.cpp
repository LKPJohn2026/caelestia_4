#include "core/fileoperations.hpp"
#include <QDir>
#include <QProcess>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QFile>
#include <QGuiApplication>
#include <QTemporaryDir>
#include <QThread>
#include <QStandardPaths>
#include <cstdio>
#include <atomic>
#include <functional>
#include <cerrno>
#include <ctime>
#include <fcntl.h>
#include <sys/stat.h>
#include <sys/vfs.h>
#include <linux/magic.h>
#include <unistd.h>
#include <QRegularExpression>

// Only the test executable sees these failures, never the packaged app.
// Simulate coarse FAT times and a cache eviction without privileged mounts.
// For hard links give the initial ctime a distinct value even on fast runs.
enum class Fixture { Normal, Fat, Exfat, Recent, Links };
static std::atomic<Fixture> fixture = Fixture::Normal;
static std::atomic_bool staged = false;
static QByteArray savePath;
static time_t recentTime;
static void fixtureStat(struct stat* st) {
    if (fixture == Fixture::Fat || fixture == Fixture::Exfat) {
        st->st_ctim = st->st_mtim;
        if (fixture == Fixture::Exfat && staged) st->st_ino ^= 1;
    } else if (fixture == Fixture::Recent) {
        st->st_ctim = {recentTime, 0};
    } else if (fixture == Fixture::Links && !staged) {
        st->st_ctim = st->st_mtim;
    }
}
extern "C" int __real_lstat(const char*, struct stat*);
extern "C" int __real_fstat(int, struct stat*);
extern "C" int __real_fstatat(int, const char*, struct stat*, int);
extern "C" int __real_fstatfs(int, struct statfs*);
extern "C" int __wrap_lstat(const char* path, struct stat* st) {
    const int result = __real_lstat(path, st);
    if (!result) {
        fixtureStat(st);
        if (!savePath.isEmpty() && savePath == path) {
            if (::rename((savePath + ".saved").constData(), path)) qFatal("Save by rename failed");
            savePath.clear();
        }
    }
    return result;
}
extern "C" int __wrap_fstat(int fd, struct stat* st) {
    const int result = __real_fstat(fd, st);
    if (!result) fixtureStat(st);
    return result;
}
extern "C" int __wrap_fstatat(int fd, const char* path, struct stat* st, int flags) {
    const int result = __real_fstatat(fd, path, st, flags);
    if (!result) fixtureStat(st);
    return result;
}
extern "C" int __wrap_fstatfs(int fd, struct statfs* fs) {
    const int result = __real_fstatfs(fd, fs);
    if (!result && (fixture == Fixture::Recent || fixture == Fixture::Links)) fs->f_type = EXT4_SUPER_MAGIC;
    if (!result && fixture == Fixture::Fat) fs->f_type = MSDOS_SUPER_MAGIC;
    if (!result && fixture == Fixture::Exfat) fs->f_type = EXFAT_SUPER_MAGIC;
    return result;
}

// Slow only the verification loop so the GUI thread can cancel after
// observing partial progress. Count reads to catch a late cancellation
// that preserves the files but still reads both all the way to EOF.
static std::atomic_bool slowCheck = false;
static std::atomic_int checkReads = 0;
extern "C" ssize_t __real_read(int, void*, size_t);
extern "C" ssize_t __wrap_read(int fd, void* data, size_t size) {
    if (slowCheck && size == 128 * 1024) {
        ++checkReads;
        QThread::msleep(20);
    }
    return __real_read(fd, data, size);
}

static std::atomic_bool denyTimes = false;
static std::atomic_int deniedFiles = 0, deniedPaths = 0;
extern "C" int __real_futimens(int, const timespec*);
extern "C" int __real_utimensat(int, const char*, const timespec*, int);
extern "C" int __wrap_futimens(int fd, const timespec* times) {
    if (!denyTimes) return __real_futimens(fd, times);
    ++deniedFiles;
    errno = EPERM;
    return -1;
}
extern "C" int __wrap_utimensat(int fd, const char* path, const timespec* times, int flags) {
    if (!denyTimes) return __real_utimensat(fd, path, times, flags);
    ++deniedPaths;
    errno = EPERM;
    return -1;
}
static bool stopAfterHop = false;
static QByteArray firstHop;
static std::atomic_bool unsupported = false;
static std::atomic_bool failFolder = false;
static std::atomic_bool replaceFolder = false;
static std::atomic_bool fillFolder = false;
extern "C" int __real_renameat(int, const char*, int, const char*);
extern "C" int __wrap_renameat(int source, const char* from, int target, const char* to) {
    if (replaceFolder) {
        if (::unlinkat(target, to, AT_REMOVEDIR) != 0 || ::mkdirat(target, to, 0700) != 0)
            qFatal("Unable to replace test reservation");
        errno = EIO;
        return -1;
    }
    if (failFolder) {
        errno = EIO;
        return -1;
    }
    if (fillFolder && ::mkdirat(target, QByteArray(to).append("/concurrent").constData(), 0700) != 0)
        return -1;
    return __real_renameat(source, from, target, to);
}
static std::atomic_bool failSync = false;
// Run once at the staging flush, before publication or source removal.
// The worker executes the edit synchronously; the test need not race a timer.
static std::function<void()> afterCopy;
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
    if (((path.contains("/from/p5-") || path.contains("/from/p6-")) && !path.contains("/.atlas-")) ||
        path.endsWith("/Trash/files/p6-restore") || path.endsWith("/from/blocked-trash") || path.endsWith("/from/unsynced") ||
        path.endsWith("/from/f1-standard") || (path.endsWith("/from/f1-rsync") && !path.contains("/.atlas-")) ||
        path.endsWith("/from/g1-move") || path.endsWith("/from/f1-trash") || path.endsWith("/from/f1-single")) {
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
    if (afterCopy) {
        auto edit = std::move(afterCopy);
        afterCopy = {};
        edit();
    }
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

    // F1: equal-size writes can fit inside a single timestamp second.
    // Use fixed nanoseconds rather than the speed or precision of the clock.
    auto stamp = [](const QString& path, long ns) {
        const timespec times[] = {{0, UTIME_OMIT}, {1600000000, ns}};
        if (::utimensat(AT_FDCWD, QFile::encodeName(path), times, AT_SYMLINK_NOFOLLOW))
            qFatal("Could not set fixture timestamp");
    };
    auto originalTime = [](const QString& path) {
        struct stat st{};
        return ::lstat(QFile::encodeName(path), &st) == 0 &&
               st.st_mtim.tv_sec == 1600000000 && st.st_mtim.tv_nsec == 123456789;
    };
    auto editFile = [](const QString& path, const QByteArray& data) {
        QFile file(path);
        if (!file.open(QIODevice::WriteOnly | QIODevice::ExistingOnly | QIODevice::Truncate) ||
            file.write(data) != data.size() || !file.flush())
            qFatal("Could not edit fixture");
    };
    op->setTransferEngine(FileOperations::StandardEngine);
    // Swap a regular file after lstat and before open. Copy the saved data
    // with its own timestamp and retire the opened version on a move.
    for (bool moving : {false, true}) {
        const QString name = moving ? "p5-save-move" : "p5-save-copy";
        put(a + name);
        put(a + name + ".saved", "new");
        stamp(a + name + ".saved", 123456789);
        savePath = QFile::encodeName(a + name);
        if (moving) op->moveFiles({a + name}, b);
        else op->copyFiles({a + name}, b);
        wait();
        check(savePath.isEmpty() && succeeded && has(b + name, "new") && originalTime(b + name)
              && (moving ? !QFile::exists(a + name) : has(a + name, "new")), qPrintable(name));
        savePath.clear();
    }

    for (const QString& name : {QString("p5-fat"), QString("p5-exfat"), QString("p5-links"),
                                QString("p5-recent"), QString("p5-rsync"), QString("p5-trash")}) {
        const bool trashing = name == "p5-trash";
        const bool links = name == "p5-links";
        const bool eviction = name == "p5-exfat";
        const QString src = a + name + "/";
        const QString dst = (trashing ? home.filePath("Trash/files/") : b) + name + "/";
        if (!QDir().mkpath(src)) return 2;
        for (auto leaf : {"file", "sibling"}) {
            put(src + leaf);
            stamp(src + leaf, 0);
        }
        if (links && (::link(QFile::encodeName(src + "file"), QFile::encodeName(src + "alias")) ||
                      ::link(QFile::encodeName(src + "sibling"), QFile::encodeName(src + "other")))) return 2;
        op->setTransferEngine(name == "p5-rsync" ? FileOperations::RsyncEngine : FileOperations::StandardEngine);
        staged = false;
        recentTime = ::time(nullptr);
        fixture = links ? Fixture::Links : eviction ? Fixture::Exfat :
                  name == "p5-recent" ? Fixture::Recent : Fixture::Fat;
        afterCopy = [&] {
            staged = true;
            if (!eviction) {
                editFile(src + "file", "new");
                stamp(src + "file", 0);
            }
        };
        if (trashing) op->moveToTrash({a + name});
        else op->moveFiles({a + name}, b);
        wait();
        fixture = Fixture::Normal;
        if (!staged) qFatal("Expected a staged move");
        check(succeeded && has(dst + "file") && has(dst + "sibling") && !QFile::exists(src + "sibling") &&
              (eviction ? !QFileInfo::exists(a + name) : has(src + "file", "new") && status.contains("kept")) &&
              (!links || (has(src + "alias", "new") && has(dst + "alias") && has(dst + "other") &&
                          !QFile::exists(src + "other"))), qPrintable(name));
    }
    op->setTransferEngine(FileOperations::StandardEngine);

    // Comparison happens after publication. Cancel from the event loop,
    // then repeat the same kind of move to check that Cancel is reset.
    const QByteArray payload(1024 * 1024, 'x');
    for (const QString& name : {QString("p6-standard"), QString("p6-rsync"), QString("p6-trash"), QString("p6-restore")}) {
        const bool trashing = name == "p6-trash";
        const bool restoring = name == "p6-restore";
        const QString dst = trashing || restoring ? home.filePath("Trash/files/") : b;
        op->setTransferEngine(name == "p6-rsync" ? FileOperations::RsyncEngine : FileOperations::StandardEngine);
        auto move = [&](const QString& item) {
            put(a + item, payload);
            status.clear();
            QStringList selection{a + item};
            if (!restoring && item == name) {
                put(a + name + "-pending");
                selection << a + name + "-pending";
            }
            if (trashing || restoring) op->moveToTrash(selection);
            else op->moveFiles(selection, b);
            wait();
        };
        if (restoring) move(name);
        bool cancelled = false;
        auto* progress = op->progress();
        const auto connection = QObject::connect(progress, &atlas::core::FileOperationProgress::progressChanged,
            &app, [&] {
                if (!cancelled && progress->running() && progress->progress() > 0 && progress->progress() < 1 &&
                    progress->statusText().contains("Checking the copy of " + name)) {
                    cancelled = true;
                    op->cancelOperation();
                }
            });
        fixture = Fixture::Fat;
        checkReads = 0;
        slowCheck = true;
        if (restoring) {
            op->restoreFromTrash(home.filePath("Trash/info/" + name + ".trashinfo"));
            wait();
        } else {
            move(name);
        }
        slowCheck = false;
        QObject::disconnect(connection);
        if (!restoring)
            check(has(a + name + "-pending") && !QFileInfo::exists(dst + name + "-pending"),
                  "Cancel processed a later selection");
        if (trashing || restoring)
            check(QFileInfo::exists(home.filePath("Trash/info/" + name + ".trashinfo")), "Lost Trash metadata");
        check(cancelled && checkReads > 0 && checkReads < 16 &&
              status.contains("Check cancelled. Everything not yet moved stays in the source; the copy is complete.") &&
              has(a + name, payload) && has(dst + name, payload), qPrintable(name));
        const auto next = name + "-next";
        move(next);
        check(succeeded && !QFileInfo::exists(a + next) && has(dst + next, payload), qPrintable(next));
        if (restoring) {
            op->restoreFromTrash(home.filePath("Trash/info/" + next + ".trashinfo"));
            wait();
            check(succeeded && has(a + next, payload) && !QFileInfo::exists(dst + next), "Restore after cancellation");
        }
        fixture = Fixture::Normal;
    }
    op->setTransferEngine(FileOperations::StandardEngine);

    // G1: the destination accepts data but refuses explicit modification times.
    put(a + "g1-file");
    put(a + "g1-move");
    if (!QDir().mkdir(a + "g1-dir") || !QFile::link(a + "g1-file", a + "g1-link")) return 2;
    denyTimes = true;
    op->copyFiles({a + "g1-file"}, b);
    wait();
    check(succeeded && has(b + "g1-file") && deniedFiles == 1, "G1 file copy failed on EPERM");
    op->copyFiles({a + "g1-dir"}, b);
    wait();
    check(succeeded && QFileInfo(b + "g1-dir").isDir() && deniedPaths == 1, "G1 folder copy failed on EPERM");
    op->copyFiles({a + "g1-link"}, b);
    wait();
    check(succeeded && QFileInfo(b + "g1-link").isSymLink() && deniedPaths == 2, "G1 link copy failed on EPERM");
    op->moveFiles({a + "g1-move"}, b);
    wait();
    denyTimes = false;
    check(succeeded && has(b + "g1-move") && !QFileInfo::exists(a + "g1-move") && deniedFiles == 2,
          "G1 cross-device move failed on EPERM");

    put(a + "f1-single");
    stamp(a + "f1-single", 123456789);
    op->copyFiles({a + "f1-single"}, b);
    wait();
    check(originalTime(b + "f1-single"), "F1 plain copy lost mtime");
    afterCopy = [&] { editFile(a + "f1-single", "edited"); };
    op->moveFiles({a + "f1-single"}, b);
    wait();
    check(has(a + "f1-single", "edited") && has(b + "f1-single (2)"), "F1 edited standalone file lost");
    check(status.contains("kept") && status.contains("f1-single"), "F1 retained standalone file not reported");

    for (const QString& name : {QString("f1-standard"), QString("f1-rsync"), QString("f1-trash")}) {
        const bool trashing = name == "f1-trash";
        op->setTransferEngine(name == "f1-rsync" ? FileOperations::RsyncEngine : FileOperations::StandardEngine);
        const QString src = a + name + "/nested/";
        const QString dst = (trashing ? home.filePath("Trash/files/") : b) + name + "/nested/";
        if (!QDir().mkpath(src)) return 2;
        for (auto leaf : {"regular", "edited", "twice", "replaced", "deleted"}) {
            put(src + leaf);
            stamp(src + leaf, 123456789);
        }
        if (!QFile::link(a + "missing-original", src + "link")) return 2;
        status.clear();
        afterCopy = [&, src] {
            editFile(src + "edited", "new content");
            editFile(src + "twice", "abc");
            stamp(src + "twice", 123456790);
            editFile(src + "twice", "xyz");
            stamp(src + "twice", 123456791);
            // Same size and timestamp, different inode. Retain the new object.
            put(src + "replacement", "new");
            stamp(src + "replacement", 123456789);
            if (::rename(QFile::encodeName(src + "replacement"), QFile::encodeName(src + "replaced")) ||
                !QFile::remove(src + "deleted") || !QFile::link(a + "missing-current", src + "replacement") ||
                ::rename(QFile::encodeName(src + "replacement"), QFile::encodeName(src + "link")))
                qFatal("Could not replace fixture");
            put(src + "added", "added");
        };
        if (trashing)
            op->moveToTrash({a + name});
        else
            op->moveFiles({a + name}, b);
        wait();
        if (afterCopy) qFatal("F1 staging hook did not run");
        const auto verify = [&](bool ok, const char* what) {
            check(ok, qPrintable(name + ": " + what));
        };
        verify(status.contains("5 items were kept in the source because they changed or could not be copied") &&
               status.count(QRegularExpression("edited|twice|replaced|link|added")) == 3, "retained edit count not reported");
        verify(has(src + "edited", "new content") && has(dst + "edited"), "edit lost");
        verify(has(src + "twice", "xyz") && has(dst + "twice"), "subsecond edits lost");
        verify(has(src + "replaced", "new") && has(dst + "replaced"), "replacement inode lost");
        verify(has(src + "added", "added") && !QFile::exists(dst + "added"), "addition lost");
        verify(!QFile::exists(src + "deleted") && has(dst + "deleted"), "deleted file resurrected or staged copy lost");
        verify(QFile::symLinkTarget(src + "link") == a + "missing-current" &&
               QFile::symLinkTarget(dst + "link") == a + "missing-original", "retargeted symlink lost");
        verify(!QFile::exists(src + "regular") && has(dst + "regular"), "unchanged sibling left behind");
        verify(originalTime(dst + "regular"), "destination mtime lost");
        op->undo();
        wait();
        verify(has(src + "edited", "new content") && has(src + "added", "added") &&
               has(a + name + " (2)/nested/edited") && !QFile::exists(dst + "edited"),
               "undo did not preserve both versions");
    }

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
    wait();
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
    // A filesystem without rename flags still supports exclusive mkdir.
    if (!QDir().mkdir(a + "tree") || !QDir().mkdir(b + "tree")) return 2;
    put(a + "tree/new", "new");
    put(b + "tree/old");
    op->copyFiles({a + "tree"}, b);
    wait();
    check(succeeded && has(b + "tree/old") && has(b + "tree (2)/new", "new"),
          "N4 folder copy must preserve existing tree");
    op->moveFiles({a + "tree"}, b);
    wait();
    check(succeeded && has(b + "tree (3)/new", "new") && !QFileInfo::exists(a + "tree"),
          "N4 folder move without rename flags");
    op->renameFile(b + "tree (3)", "renamed-tree");
    check(succeeded && has(b + "renamed-tree/new", "new"), "N4 single folder rename");
    op->bulkRename({b + "renamed-tree"}, {"bulk-tree"});
    check(succeeded && has(b + "bulk-tree/new", "new"), "N4 bulk folder rename");

    if (!QDir().mkdir(a + "to-trash")) return 2;
    put(a + "to-trash/child");
    op->moveToTrash({a + "to-trash"});
    wait();
    check(succeeded && has(trash + "to-trash/child"), "N4 folder to trash");
    op->restoreFromTrash(info + "to-trash.trashinfo");
    wait();
    check(succeeded && has(a + "to-trash/child") && !QFileInfo::exists(info + "to-trash.trashinfo"),
          "N4 restore folder from trash");

    if (!QDir().mkdir(a + "packed")) return 2;
    put(a + "packed/content");
    op->createArchive({a + "packed"}, a + "packed.tar.gz", "tar.gz");
    wait();
    op->extractArchive(a + "packed.tar.gz", b);
    wait();
    check(succeeded && has(b + "packed/content"), "N4 extract directory");

    failFolder = true;
    op->renameFile(a + "packed", "failed");
    failFolder = false;
    check(!succeeded && has(a + "packed/content") && !QFileInfo::exists(a + "failed"),
          "N4 failed publication must release empty reservation");
    fillFolder = true;
    op->renameFile(a + "packed", "claimed");
    fillFolder = false;
    check(!succeeded && has(a + "packed/content") && QFileInfo(a + "claimed/concurrent").isDir(),
          "N4 never replace or clean another writer's contents");
    replaceFolder = true;
    op->renameFile(a + "packed", "replaced-reservation");
    replaceFolder = false;
    check(!succeeded && has(a + "packed/content") && QFileInfo(a + "replaced-reservation").isDir(),
          "N4 failed rename must not clean a different empty directory");
    if (!QDir().mkdir(a + "cross-folder")) return 2;
    put(a + "cross-folder/data");
    op->moveFiles({a + "cross-folder"}, other.path());
    wait();
    check(succeeded && !QFileInfo::exists(a + "cross-folder") && has(other.filePath("cross-folder/data")),
          "N4 failed directory rename must preserve EXDEV for staged move");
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
    wait();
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

    // H1: before the restore callback runs, neither stack may be popped.
    put(a + "before");
    op->renameFile(a + "before", "after");
    op->moveToTrash({a + "after"});
    wait();
    op->createFile(a, "later-redo", "");
    op->undo();
    op->undo(); // start restoring "after"
    const QString busy = "Wait for the current operation to finish";
    op->undo();
    check(!succeeded && status == busy, "H1 busy undo did not warn");
    status.clear();
    op->redo();
    check(!succeeded && status == busy && !QFileInfo::exists(a + "later-redo"), "H1 busy redo ran");
    wait();
    op->undo();
    check(has(a + "before"), "H1 lost the older undo");
    op->redo();
    op->redo();
    wait();
    op->redo();
    check(QFileInfo::exists(a + "later-redo"), "H1 lost the later redo");

    // The stub is the only executable on PATH. No call may reach a real shell.
    const auto originalPath = qgetenv("PATH");
    const auto bin = home.filePath("stub");
    if (!QDir().mkdir(bin)) return 2;
    qputenv("PATH", QFile::encodeName(bin));
    int warnings = 0;
    QObject::connect(op, &FileOperations::transferWarning, &app, [&] { ++warnings; });
    auto send = [&](const QStringList& files, const QString& error) {
        warnings = 0;
        status.clear();
        op->sendBluetooth(files);
        QElapsedTimer timer;
        timer.start();
        while (!op->findChildren<QProcess*>(QString(), Qt::FindDirectChildrenOnly).empty()) {
            if (timer.elapsed() > 7000) qFatal("Bluetooth picker did not finish");
            app.processEvents();
            QCoreApplication::sendPostedEvents(nullptr, QEvent::DeferredDelete);
            QThread::msleep(1);
        }
        check(error.isEmpty() ? warnings == 0 : warnings == 1 && !succeeded && status.contains(error),
              "Bluetooth picker warning");
    };
    send({a + "one"}, "Start the caelestia4 shell");
    const auto stub = bin + "/qs";
    put(stub, R"(#!/bin/sh
[ "$#" = 7 ] && [ "$1 $2 $3 $4 $5 $6" = "-c ii ipc call bluetoothSend choose" ] || exit 2
printf '%s' "$7" > "$HOME/arguments"
echo "$RESULT"
exit "$CODE"
)");
    if (!QFile::setPermissions(stub, QFile::ReadOwner | QFile::ExeOwner)) return 2;
    qputenv("CODE", "0");
    qputenv("RESULT", "ok");
    send({a + QChar::ReplacementCharacter}, "UTF-8");
    send({"relative"}, "absolute");
    send({a + QString(131072, 'x')}, "fewer");
    check(!QFile::exists(home.filePath("arguments")), "Invalid paths reached Bluetooth picker");
    const QStringList paths{a + "-'quote\"\n%2F $() ;", a + "tiếng Việt"};
    send(paths, {});
    QFile args(home.filePath("arguments"));
    check(args.open(QIODevice::ReadOnly) && QJsonDocument::fromJson(args.readAll()).object().value("paths").toArray() ==
          QJsonArray::fromStringList(paths), "Bluetooth needs one object containing the original paths");
    qputenv("RESULT", "busy");
    send(paths, "busy");
    qputenv("RESULT", "invalid");
    send(paths, "local files");
    qputenv("CODE", "1");
    send(paths, "Start the caelestia4 shell");
    qputenv("PATH", originalPath);

    return failures ? 1 : 0;
}

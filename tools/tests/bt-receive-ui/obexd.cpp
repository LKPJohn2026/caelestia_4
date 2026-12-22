// The other side of native.qml: a phone that sends files, and an obexd that does what a real one does.
#include "../bt-receive/obexd.hpp"

#include <QDir>

int main(int argc, char** argv) {
    QCoreApplication app(argc, argv);
    Obexd obexd(QDBusConnection::sessionBus());
    obexd.root = QFileInfo(QDir::homePath()).canonicalFilePath() + "/.cache/obexd";
    CHECK(QDir().mkpath(obexd.root));
    obexd.serve();
    const auto arrived = [&](const QString& name) {
        return QFileInfo::exists(QDir::homePath() + "/Downloads/" + name);
    };
    const QString one = "/org/bluez/obex/server/session0/transfer0", two = "/org/bluez/obex/server/session1/transfer1";

    // A name that points elsewhere, and a size. It pauses halfway for the progress to show.
    waitFor([&] { return QFileInfo::exists(QDir::homePath() + "/ready"); }, __LINE__, 15000);
    auto call = obexd.push(one, "../holiday photo.jpg", 300000);
    waitFor([&] { return call.isFinished(); }, __LINE__, 15000);
    obexd.begin(one, call);
    obexd.write(one, QByteArray(100000, 'a'));
    settle(700);
    obexd.write(one, QByteArray(200000, 'b'));
    obexd.end(one);
    WAIT(arrived("holiday photo.jpg"));

    // The next one of that session, of unknown size: accepted without a question.
    call = obexd.push(one, "notes.txt", 0);
    WAIT(call.isFinished());
    obexd.begin(one, call);
    obexd.write(one, "notes");
    obexd.end(one);
    WAIT(arrived("notes.txt"));

    // That session closes. A session is asked about again, even under the same path.
    obexd.remove(one);
    call = obexd.push(one, "third.txt", 5);
    waitFor([&] { return call.isFinished(); }, __LINE__, 15000);
    CHECK(call.reply().errorName() == "org.bluez.obex.Error.Rejected");

    // Started without a question.
    obexd.transfers[two] = {.name = "unasked.txt", .file = {}, .size = 5};
    obexd.setStatus(two, "queued");
    obexd.setStatus(two, "active");
    WAIT(obexd.cancels == 1 && obexd.transfers[two].aborted);
    obexd.setStatus(two, "error");
    settle(2000); // the last row leaves
    // native.qml ends when this leaves the bus.
}

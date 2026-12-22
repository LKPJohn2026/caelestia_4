// The answer an application gets for a chosen file must lead back to exactly that file.
#include "portal/filechooserportal.hpp"
#include <QCoreApplication>
#include <QDBusPendingCallWatcher>
#include <QDBusPendingReply>
#include <QTimer>
#include <QUrl>
#include <cstdio>

int main(int argc, char** argv) {
    QCoreApplication app(argc, argv);
    QTimer::singleShot(10000, &app, [] { std::puts("FAIL: no answer"); std::exit(1); });
    const QStringList paths{ "/tmp/plain.txt", "/tmp/two words.pdf", "/tmp/report%20final.pdf", "/tmp/100% done",
        "/tmp/C# notes", "/tmp/what?.txt", "/tmp/a\"b'c", "/tmp/new\nline", "/tmp/a[1];b", QString::fromUtf8("/tmp/Bản tải về/ảnh 🙂.jpg") };
    auto server = QDBusConnection::sessionBus();
    QObject object;
    auto* portal = new wormhole::portal::FileChooserPortal(&object);
    if (!server.registerObject("/test", &object, QDBusConnection::ExportAdaptors)) return 1;
    QObject::connect(portal, &wormhole::portal::FileChooserPortal::openFileRequested, &app,
        [&](const QString& handle) { portal->finishRequest(handle, 0, { { "uris", QVariant(QVariantList(paths.begin(), paths.end())) } }); });

    auto client = QDBusConnection::connectToBus(QDBusConnection::SessionBus, "client");
    auto call = QDBusMessage::createMethodCall(server.baseService(), "/test", "org.freedesktop.impl.portal.FileChooser", "OpenFile");
    call << QVariant::fromValue(QDBusObjectPath("/request/1")) << "" << "" << "" << QVariantMap{};
    QDBusPendingCallWatcher watcher(client.asyncCall(call));
    QObject::connect(&watcher, &QDBusPendingCallWatcher::finished, &app, [&] {
        const QDBusPendingReply<uint, QVariantMap> reply = watcher;
        const auto uris = reply.isError() ? QStringList{} : reply.argumentAt<1>().value("uris").toStringList();
        bool ok = uris.size() == paths.size();
        for (qsizetype i = 0; ok && i < uris.size(); ++i) {
            const auto url = QUrl::fromEncoded(uris[i].toUtf8(), QUrl::StrictMode);
            if (!url.isValid() || url.toLocalFile() != paths[i]) {
                std::printf("FAIL: %s -> %s\n", qPrintable(paths[i]), qPrintable(uris[i]));
                ok = false;
            }
        }
        std::puts(ok ? "PASS" : "FAIL");
        std::exit(ok ? 0 : 1);
    });
    return app.exec();
}

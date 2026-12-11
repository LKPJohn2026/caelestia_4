#pragma once

#include <qbytearray.h>
#include <qhash.h>
#include <qjsvalue.h>
#include <qobject.h>
#include <qqmlintegration.h>
#include <qstring.h>
#include <qstringlist.h>

#include <functional>

class QJSEngine;
class QQmlEngine;

namespace caelestia4::native {

class HyprRequest;

// Request/reply on Hyprland's request socket ($XDG_RUNTIME_DIR/hypr/$HYPRLAND_INSTANCE_SIGNATURE/.socket.sock)
// without forking hyprctl. One connection per request; the reply is read until Hyprland closes the socket,
// so replies larger than one read chunk arrive whole. Callbacks always run later, on the GUI thread.
class HyprIpc : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    Q_PROPERTY(bool available READ available CONSTANT)

public:
    explicit HyprIpc(QJSEngine* engine, QObject* parent = nullptr);

    static HyprIpc* create(QQmlEngine* qmlEngine, QJSEngine* jsEngine);

    [[nodiscard]] bool available() const;

    // Raw command, e.g. "j/layers" or "getoption general:gaps_in"; cb(ok, reply)
    Q_INVOKABLE void request(const QString& cmd, const QJSValue& cb);
    // Sends "j/" + cmd; cb(ok, data, raw). ok=false and data=undefined when the reply is not JSON
    Q_INVOKABLE void requestJson(const QString& cmd, const QJSValue& cb);
    // One connection: "[[BATCH]]" + cmds joined with ";"; cb(ok, replies) with the reply split on "\n\n\n"
    Q_INVOKABLE void requestBatch(const QStringList& cmds, const QJSValue& cb);

private:
    using Done = std::function<void(bool, const QByteArray&)>;

    void send(const QString& cmd, Done done);
    void invoke(const QJSValue& cb, const QJSValueList& args) const;
    void onFinished(HyprRequest* req);

    QJSEngine* m_engine;
    QString m_socketPath;
    bool m_available;
};

} // namespace caelestia4::native

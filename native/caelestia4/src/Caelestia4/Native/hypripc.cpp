#include "hypripc.hpp"

#include <qdir.h>
#include <qfileinfo.h>
#include <qjsengine.h>
#include <qjsonarray.h>
#include <qjsondocument.h>
#include <qjsonobject.h>
#include <qjsonvalue.h>
#include <qlist.h>
#include <qlocalsocket.h>
#include <qloggingcategory.h>
#include <qqmlengine.h>
#include <qtimer.h>

#include <algorithm>
#include <unistd.h>
#include <utility>

namespace caelestia4::native {

Q_LOGGING_CATEGORY(lcHyprIpc, "caelestia4.native.hypripc", QtWarningMsg)

namespace {

constexpr int kTimeoutMs = 3000;


} // namespace

// One connection: write the command, collect every chunk, finish exactly once when the peer closes
// (success if anything arrived), on a socket error, or after the timeout.
class HyprRequest : public QObject {
    Q_OBJECT

public:
    HyprRequest(QString key, QByteArray payload, QObject* parent)
        : QObject(parent)
        , m_key(std::move(key))
        , m_payload(std::move(payload))
        , m_socket(new QLocalSocket(this))
        , m_timer(new QTimer(this)) {
        m_timer->setSingleShot(true);
        m_timer->setTimerType(Qt::PreciseTimer);
        connect(m_timer, &QTimer::timeout, this, [this] {
            qCWarning(lcHyprIpc) << "request timed out:" << m_key;
            finish(false);
        });
        connect(m_socket, &QLocalSocket::connected, this, [this] {
            m_socket->write(m_payload);
            m_socket->flush();
        });
        connect(m_socket, &QLocalSocket::readyRead, this, [this] {
            m_buffer += m_socket->readAll();
        });
        connect(m_socket, &QLocalSocket::disconnected, this, [this] {
            finish(true);
        });
        connect(m_socket, &QLocalSocket::errorOccurred, this, [this](QLocalSocket::LocalSocketError err) {
            // PeerClosed is the normal end of a reply; the data decides success
            finish(err == QLocalSocket::PeerClosedError);
        });
    }

    // Separate from the constructor: connecting can fail synchronously (a stale socket file gives
    // ConnectionRefused, a removed one ServerNotFound) and emit finished() at once, so the caller must
    // have connected finished() first or the waiters would never run.
    void start(const QString& path) {
        m_timer->start(kTimeoutMs);
        m_socket->connectToServer(path);
    }

    [[nodiscard]] const QString& key() const { return m_key; }
    [[nodiscard]] bool ok() const { return m_ok; }
    [[nodiscard]] const QByteArray& reply() const { return m_buffer; }

    QList<std::function<void(bool, const QByteArray&)>> waiters;

signals:
    void finished(caelestia4::native::HyprRequest* req);

private:
    void finish(bool peerClosed) {
        if (m_done)
            return;
        m_done = true;
        m_timer->stop();
        if (m_socket->bytesAvailable() > 0)
            m_buffer += m_socket->readAll();
        m_ok = peerClosed && !m_buffer.isEmpty();
        m_socket->disconnect(this);
        m_socket->abort();
        emit finished(this);
    }

    QString m_key;
    QByteArray m_payload;
    QLocalSocket* m_socket;
    QTimer* m_timer;
    QByteArray m_buffer;
    bool m_done = false;
    bool m_ok = false;
};

HyprIpc::HyprIpc(QJSEngine* engine, QObject* parent)
    : QObject(parent)
    , m_engine(engine)
    , m_available(false) {
    const auto sig = qEnvironmentVariable("HYPRLAND_INSTANCE_SIGNATURE");
    auto runtime = qEnvironmentVariable("XDG_RUNTIME_DIR");
    if (runtime.isEmpty())
        runtime = QStringLiteral("/run/user/") + QString::number(getuid());
    if (!sig.isEmpty()) {
        m_socketPath = QDir(runtime).filePath(QStringLiteral("hypr/") + sig + QStringLiteral("/.socket.sock"));
        m_available = QFileInfo::exists(m_socketPath);
    }
}

HyprIpc* HyprIpc::create(QQmlEngine* qmlEngine, QJSEngine* jsEngine) {
    Q_UNUSED(qmlEngine)
    return new HyprIpc(jsEngine);
}

bool HyprIpc::available() const {
    return m_available;
}

void HyprIpc::request(const QString& cmd, const QJSValue& cb) {
    send(cmd, [this, cb](bool ok, const QByteArray& reply) {
            invoke(cb, { QJSValue(ok), QJSValue(QString::fromUtf8(reply)) });
        });
}

void HyprIpc::requestJson(const QString& cmd, const QJSValue& cb) {
    const auto full = QStringLiteral("j/") + cmd;
    send(full, [this, cb](bool ok, const QByteArray& reply) {
        const auto raw = QString::fromUtf8(reply);
        QJSValue data;
        if (ok) {
            QJsonParseError err{};
            const auto doc = QJsonDocument::fromJson(reply, &err);
            if (err.error == QJsonParseError::NoError && m_engine) {
                data = doc.isArray() ? m_engine->toScriptValue(doc.array()) : m_engine->toScriptValue(doc.object());
            } else {
                ok = false;
            }
        }
        invoke(cb, { QJSValue(ok), data, QJSValue(raw) });
    });
}

void HyprIpc::requestBatch(const QStringList& cmds, const QJSValue& cb) {
    const auto count = cmds.size();
    send(QStringLiteral("[[BATCH]]") + cmds.join(QLatin1Char(';')),
        [this, cb, count](bool ok, const QByteArray& reply) {
            QStringList parts;
            if (ok) {
                parts = QString::fromUtf8(reply).split(QStringLiteral("\n\n\n"));
                // tolerate a trailing separator
                while (parts.size() > count && !parts.isEmpty() && parts.constLast().isEmpty())
                    parts.removeLast();
            }
            QJSValue arr = m_engine ? m_engine->toScriptValue(parts) : QJSValue();
            invoke(cb, { QJSValue(ok), arr });
        });
}

void HyprIpc::send(const QString& cmd, Done done) {
    if (!m_available) {
        // keep callbacks asynchronous even when there is nothing to talk to
        QTimer::singleShot(0, this, [done = std::move(done)] {
            done(false, QByteArray());
        });
        return;
    }

    // Every call gets its own connection (about 0.04 ms each). Identical requests are not merged: a read sent
    // right after a change (switchxkblayout, a config reload) must not get the reply of one sent before it.
    auto* req = new HyprRequest(cmd, cmd.toUtf8(), this);
    req->waiters.append(std::move(done));
    // Queued: a connect that fails synchronously must still call back later, never inside request()
    connect(
        req, &HyprRequest::finished, this,
        [this](HyprRequest* r) {
            onFinished(r);
        },
        Qt::QueuedConnection);
    req->start(m_socketPath);
}

void HyprIpc::onFinished(HyprRequest* req) {
    const auto waiters = std::exchange(req->waiters, {});
    const bool ok = req->ok();
    const QByteArray reply = req->reply();
    req->deleteLater();
    for (const auto& w : waiters)
        w(ok, reply);
}

void HyprIpc::invoke(const QJSValue& cb, const QJSValueList& args) const {
    if (!cb.isCallable())
        return;
    const auto result = cb.call(args);
    if (result.isError())
        qCWarning(lcHyprIpc) << "callback threw:" << result.toString();
}

} // namespace caelestia4::native

#include "hypripc.moc"

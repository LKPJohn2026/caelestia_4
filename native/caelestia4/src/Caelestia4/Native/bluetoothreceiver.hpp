#pragma once

#include <qqmlintegration.h>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QDBusServiceWatcher>
#include <QHash>
#include <QList>
#include <QTimer>
#include <QVariantMap>
#include <functional>
#include <optional>

namespace caelestia4::native {

class ReceiverEndpoint;

// Milliseconds. Only C++ (the test) can pass other values: QML uses the defaults.
struct ReceiverTiming {
    // obexd accepts the file by itself after 60 s without an answer.
    int answer = 45000;
    int retry = 30000;
    int progress = 200;
};

// Receives files sent over Bluetooth, as obexd's agent on the session bus. Importing the module contacts
// nothing: the shell binds locked, then opts in with enabled.
// obexd writes each file to <its root>/c4-<uuid>. What a crash or a reload leaves there is never moved or
// deleted: nobody can tell any more whether it is whole.
// A file obexd starts to receive without our yes (it stopped waiting, or runs with --auto-accept) is
// cancelled, never announced and never moved. That can come too late. When the sender hangs up while the
// question is open, obexd takes the file whatever we answer, also while locked; a small file is then complete
// before our Cancel. It stays in obexd's root under the sender's name, in place of any file of that name there,
// and only the log says so.
class BluetoothReceiver : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    Q_PROPERTY(bool locked READ locked WRITE setLocked NOTIFY lockedChanged)
    Q_PROPERTY(bool registered READ registered NOTIFY registeredChanged)
    Q_PROPERTY(bool conflict READ conflict NOTIFY conflictChanged)
    Q_PROPERTY(QVariantMap request READ request NOTIFY requestChanged)
    Q_PROPERTY(QVariantList transfers READ transfers NOTIFY transfersChanged)
    Q_PROPERTY(QString folder READ folder WRITE setFolder NOTIFY folderChanged)

public:
    explicit BluetoothReceiver(QObject* parent = nullptr, const ReceiverTiming& timing = {});
    ~BluetoothReceiver() override;

    bool enabled() const { return m_enabled; }

    bool locked() const { return m_locked; }

    bool registered() const { return m_registered; }

    // Another program is obexd's agent
    bool conflict() const { return m_conflict; }

    QVariantMap request() const { return m_request; }

    // size: 0 with sized false when the sender didn't give it. root: obexd's folder.
    // status: queued, active, saving (obexd is done, so cancel() does nothing), complete, error, cancelled
    QVariantList transfers() const;

    // Empty: the Downloads folder, created when missing. Any other folder must exist.
    QString folder() const { return m_folder; }

    void setEnabled(bool enabled);
    void setLocked(bool locked);
    void setFolder(const QString& folder);
    Q_INVOKABLE bool answer(const QString& token, bool accept);
    Q_INVOKABLE void cancel(const QString& id);
    Q_INVOKABLE void dismiss(const QString& id);

signals:
    void enabledChanged();
    void lockedChanged();
    void registeredChanged();
    void conflictChanged();
    void requestChanged();
    void transfersChanged();
    void folderChanged();
    void received(const QString& id, const QString& name, const QString& path, const QString& address);
    // reason: cancelled, interrupted, space (obexd ran out and deleted the file); or, with the data still in
    // obexd's root: full (no space to save it), folder, save
    void failed(const QString& id, const QString& name, const QString& address, const QString& reason);
    void refused(const QString& name, const QString& address, const QString& reason);
    // Files are refused because others can write to obexd's folder. Once for each start of obexd.
    void rootUnsafe(const QString& path); // not "root": QML would take it for the id
    // obexd closed this session (the path in request.session)
    void sessionEnded(const QString& session);

private slots:
    void propertiesChanged(const QString& interface, const QVariantMap& changed, const QStringList& invalidated,
        const QDBusMessage& signal);
    void interfacesAdded(const QDBusMessage& signal);
    void interfacesRemoved(const QDBusObjectPath& path, const QStringList& interfaces, const QDBusMessage& signal);

private:
    friend class ReceiverEndpoint;

    struct Details {
        bool valid = false;
        QString session;
        QString address;
        QString name;
        QString root;
        quint64 size = 0;
        bool sized = false;
    };

    struct Row {
        QString id;
        // Transfer1 path. obexd uses it again for the session's next file, so it is
        // cleared as soon as obexd is done with this one.
        QString transfer;
        QString file;
        QString name;
        QString address;
        QString status;
        QString error;
        quint64 size = 0;
        quint64 transferred = 0;
        bool sized = false;
    };

    void activate();
    void changeOwner(const QString& owner);
    void registerAgent(int retries);
    void setState(bool registered, bool conflict);
    bool handle(const QDBusMessage& call);
    void readDetails(const QString& transfer, const std::function<void(const Details&)>& done);
    void finish(const QDBusMessage& response);
    void refuse(const QString& reason = {});
    void reportRoot(const QString& root);
    void stopUnasked(const QString& transfer);
    Row* liveRow(const QString& transfer);
    void transferEnded(const QString& transfer);
    void save(Row& row);
    void fail(Row& row, const QString& reason);
    void rowsChanged();
    QString destination() const;

    const ReceiverTiming m_timing;
    const QString m_path;
    ReceiverEndpoint* m_endpoint;
    std::optional<QDBusConnection> m_bus;
    QDBusServiceWatcher m_watcher;
    QString m_owner;
    bool m_rootReported = false;
    quint64 m_generation = 0;
    bool m_enabled = false;
    bool m_locked = true;
    bool m_registered = false;
    bool m_conflict = false;
    QTimer m_retry{ this };

    std::optional<QDBusMessage> m_pending;
    quint64 m_pendingGeneration = 0;
    QTimer m_timeout{ this };
    QVariantMap m_request;
    QString m_root;

    QList<Row> m_rows;
    QHash<QString, QString> m_cancelled; // Transfer1 path -> file, empty for one nobody accepted
    QTimer m_progress{ this };
    QString m_folder;
};

} // namespace caelestia4::native

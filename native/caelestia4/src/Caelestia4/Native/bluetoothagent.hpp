#pragma once

#include <qqmlintegration.h>

#include <QDBusConnection>
#include <QDBusMessage>
#include <QDBusServiceWatcher>
#include <QElapsedTimer>
#include <QTimer>
#include <QVariantMap>
#include <optional>

namespace caelestia4::native {

class AgentEndpoint;

// The shell binds locked before opting in. Importing the module must never contact BlueZ.
class BluetoothAgent : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(bool enabled READ enabled WRITE setEnabled NOTIFY enabledChanged)
    Q_PROPERTY(bool locked READ locked WRITE setLocked NOTIFY lockedChanged)
    Q_PROPERTY(bool registered READ registered NOTIFY registeredChanged)
    Q_PROPERTY(QVariantMap request READ request NOTIFY requestChanged)

public:
    explicit BluetoothAgent(QObject* parent = nullptr);
    ~BluetoothAgent() override;

    bool enabled() const { return m_enabled; }

    bool locked() const { return m_locked; }

    bool registered() const { return m_registered; }

    QVariantMap request() const { return m_request; }

    void setEnabled(bool enabled);
    void setLocked(bool locked);
    Q_INVOKABLE bool pairDevice(const QString& path);
    Q_INVOKABLE void cancelPairing(const QString& path);
    Q_INVOKABLE bool paused() const;
    Q_INVOKABLE void markLocal(const QString& token);
    Q_INVOKABLE void cancelLocal(const QString& token);
    Q_INVOKABLE bool answer(const QString& token, bool accept, const QString& input);

signals:
    void enabledChanged();
    void lockedChanged();
    void registeredChanged();
    void requestChanged();
    void pairFinished(const QString& path, bool success);
    void serviceRefused();
    void pairingRefused();
    void pairingPaused();

private slots:
    void deviceChanged(const QString& interface, const QVariantMap& changed, const QStringList& invalidated,
        const QDBusMessage& signal);

private:
    friend class AgentEndpoint;
    void changeOwner(const QString& owner);
    void registerAgent(int retries);
    void stop();
    void cancel(bool peerEnded = false);
    void refuse(const QDBusMessage& response, bool silent = false);
    void finish(const QDBusMessage& response);
    bool handle(const QDBusMessage& call);
    bool displayOnly() const;
    void watchDevice(bool on);

    AgentEndpoint* m_endpoint;
    std::optional<QDBusConnection> m_bus;
    QDBusServiceWatcher m_watcher;
    QString m_owner;
    const QString m_path;
    quint64 m_generation = 0;
    quint64 m_pairGeneration = 0;
    QString m_pairPath;
    QString m_pairOwner;
    bool m_enabled = false;
    bool m_registered = false;
    bool m_locked = true;
    QTimer m_timeout{ this };
    bool m_local = false;
    QDBusMessage m_pending;
    QVariantMap m_request;
    QElapsedTimer m_window;
    int m_rejects = 0;
};

} // namespace caelestia4::native

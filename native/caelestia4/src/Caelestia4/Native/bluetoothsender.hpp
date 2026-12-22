#pragma once

#include <QDBusMessage>
#include <QDBusObjectPath>
#include <QTimer>
#include <QVariantList>
#include <qqmlintegration.h>

#include <memory>

namespace caelestia4::native {

class BluetoothSender;

// Each session owns a distinct session-bus connection. Dropping that
// connection also cancels a pending CreateSession with no object path yet.
class BluetoothSendBatch final : public QObject {
    Q_OBJECT
public:
    explicit BluetoothSendBatch(BluetoothSender* sender);
    ~BluetoothSendBatch() override;
    void start(const QString& source, const QString& destination, const QStringList& paths);
    void cancel(const QString& id);

private slots:
    void adapterChanged(const QString& interface, const QVariantMap& changes, const QStringList& invalidated,
        const QDBusMessage& signal);
    void changed(const QString& interface, const QVariantMap& changes, const QStringList& invalidated,
        const QDBusMessage& signal);
    void removed(const QDBusObjectPath& path, const QStringList& interfaces, const QDBusMessage& signal);

private:
    struct State;
    std::unique_ptr<State> m;
    QTimer m_deadline{ this };
    QTimer m_replyWindow{ this };
    QTimer m_retry{ this };
    void waitForChannel();
    void openSession();
    void advance();
    void update(const QVariantMap& properties);
    void finish(const QString& status, const QString& error = {});
    void close(const QString& error = {});
};

class BluetoothSender final : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON
    Q_PROPERTY(QVariantList transfers READ transfers NOTIFY transfersChanged)

public:
    explicit BluetoothSender(QObject* parent = nullptr);
    QVariantList transfers() const { return m_rows; }
    Q_INVOKABLE int invalidCount(const QStringList& paths) const;
    Q_INVOKABLE bool send(const QString& source, const QString& destination, const QStringList& paths);
    Q_INVOKABLE void cancel(const QString& id);
    Q_INVOKABLE void dismiss(const QString& id);

signals:
    void transfersChanged();

private:
    friend class BluetoothSendBatch;
    void setRow(const QString& id, const QString& status, const QString& error = {}, qint64 bytes = -1,
        bool connecting = false, bool cancelling = false);
    QVariantList m_rows;
    QTimer m_notify;
};

} // namespace caelestia4::native

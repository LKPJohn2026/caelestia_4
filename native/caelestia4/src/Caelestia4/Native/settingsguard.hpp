#pragma once

#include <QByteArray>
#include <QObject>
#include <QString>
#include <qqmlintegration.h>

namespace caelestia4::native {

// What modules/common/SettingsFile.qml needs so that a settings file it can't read is never lost: whether Quickshell's
// JsonAdapter takes the file (it reads with QJsonDocument, and JSON.parse in QML accepts and refuses other files: text
// that isn't UTF-8, a raw tab in a string), and copies of it, byte for byte, with the file's own permissions.
class SettingsGuard : public QObject {
    Q_OBJECT
    QML_ELEMENT

public:
    explicit SettingsGuard(QObject* parent = nullptr);

    Q_INVOKABLE bool readable(const QByteArray& data) const;

    // The last copy of the file at path that could be read: $XDG_STATE_HOME/caelestia4/settings-copies, where the
    // Caelestia plugin keeps shell.json's too (Settings/settingsfile.cpp). Empty when there is none, or it is damaged
    Q_INVOKABLE QByteArray goodCopy(const QString& path) const;
    Q_INVOKABLE bool keepGoodCopy(const QString& path, const QByteArray& data) const;

    // Writes data beside path as NAME.broken-DATE and returns that path; empty when data is, or it couldn't be written
    Q_INVOKABLE QString keepDamaged(const QString& path, const QByteArray& data) const;
};

} // namespace caelestia4::native

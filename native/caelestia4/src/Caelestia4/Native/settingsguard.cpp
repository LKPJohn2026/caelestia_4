#include "settingsguard.hpp"

#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonDocument>
#include <QSaveFile>

namespace caelestia4::native {

using Qt::StringLiterals::operator""_s;

namespace {

QString copyPath(const QString& path) {
    auto state = qEnvironmentVariable("XDG_STATE_HOME");
    if (state.isEmpty())
        state = QDir::homePath() + u"/.local/state"_s;
    auto name = QFileInfo(path).absoluteFilePath();
    return state + u"/caelestia4/settings-copies/"_s + name.replace(u'/', u'%');
}

QByteArray contents(const QString& path) {
    QFile file(path);
    return file.open(QIODevice::ReadOnly) ? file.readAll() : QByteArray();
}

// With the permissions of the file it is a copy of: a private file has private copies
bool write(const QString& to, const QByteArray& data, const QString& like) {
    QSaveFile file(to);
    if (!QDir().mkpath(QFileInfo(to).absolutePath()) || !file.open(QIODevice::WriteOnly))
        return false;
    if (QFile::exists(like))
        file.setPermissions(QFile::permissions(like));
    return file.write(data) == data.size() && file.commit();
}

} // namespace

SettingsGuard::SettingsGuard(QObject* parent)
    : QObject(parent) {}

bool SettingsGuard::readable(const QByteArray& data) const {
    return QJsonDocument::fromJson(data).isObject();
}

QByteArray SettingsGuard::goodCopy(const QString& path) const {
    const auto data = contents(copyPath(path));
    return readable(data) ? data : QByteArray();
}

bool SettingsGuard::keepGoodCopy(const QString& path, const QByteArray& data) const {
    const auto copy = copyPath(path);
    return contents(copy) == data || write(copy, data, path);
}

QString SettingsGuard::keepDamaged(const QString& path, const QByteArray& data) const {
    if (data.isEmpty())
        return {};
    const auto base = path + u".broken-"_s + QDateTime::currentDateTime().toString(u"yyyyMMdd-hhmmss"_s);
    auto copy = base;
    for (int i = 2; QFile::exists(copy); ++i)
        copy = base + u'-' + QString::number(i);
    return write(copy, data, path) ? copy : QString();
}

} // namespace caelestia4::native

#pragma once

#include <qobject.h>
#include <qqmlintegration.h>
#include <qstring.h>
#include <qstringlist.h>

namespace caelestia4::native {

// The font that draws Han characters, kana and Hangul: none of the shell's own fonts has them. One code point (直, 骨)
// can have a Japanese, a Korean, a Simplified and a Traditional shape. By itself Qt picks one from LANG, which isn't
// the shell's language. Setting language changes the whole process, live: text on screen is laid out again.
class FontFallback : public QObject {
    Q_OBJECT
    QML_ELEMENT
    QML_SINGLETON

    // The shell's language ("ja_JP", "ko_KR", "zh_CN", "zh_TW"). Any other: Qt and fontconfig choose, as without this
    Q_PROPERTY(QString language READ language WRITE setLanguage NOTIFY languageChanged)

public:
    explicit FontFallback(QObject* parent = nullptr);

    [[nodiscard]] QString language() const;
    void setLanguage(const QString& language);

    // "Noto Sans CJK JP" for "ja_JP", and so on; empty for a language that isn't written with these characters. For a
    // text in another language than the shell's. It doesn't say whether the font is installed
    Q_INVOKABLE [[nodiscard]] static QString familyFor(const QString& language);

signals:
    void languageChanged();

private:
    void apply(const QString& region);

    QString m_language;
    QString m_region;
    // The families given a substitute by apply(), to take it back at the next change
    QStringList m_substituted;
};

} // namespace caelestia4::native

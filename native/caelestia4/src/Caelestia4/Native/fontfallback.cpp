#include "fontfallback.hpp"

#include <qfont.h>
#include <qfontdatabase.h>
#include <qfontinfo.h>
#include <qguiapplication.h>
#include <qlocale.h>

namespace caelestia4::native {

using Qt::StringLiterals::operator""_s;

namespace {

// The ending of the Noto CJK families for a language
QString regionFor(const QString& language) {
    const QLocale locale(language);
    switch (locale.language()) {
    case QLocale::Japanese:
        return u"JP"_s;
    case QLocale::Korean:
        return u"KR"_s;
    case QLocale::Chinese:
        return locale.script() == QLocale::TraditionalHanScript ? u"TC"_s : u"SC"_s;
    default:
        return {};
    }
}

void setFallback(const QStringList& cjk, const QStringList& common) {
    for (const auto script : { QChar::Script_Han, QChar::Script_Hiragana, QChar::Script_Katakana, QChar::Script_Hangul,
             QChar::Script_Bopomofo })
        QFontDatabase::setApplicationFallbackFontFamilies(script, cjk);
    // Qt uses Common's list for Latin too, and punctuation takes the script of what is before it: without this one,
    // 。、（） after a Latin word would keep another language's shape
    QFontDatabase::setApplicationFallbackFontFamilies(QChar::Script_Common, common);
}

} // namespace

FontFallback::FontFallback(QObject* parent)
    : QObject(parent) {}

QString FontFallback::language() const {
    return m_language;
}

QString FontFallback::familyFor(const QString& language) {
    const auto region = regionFor(language);
    return region.isEmpty() ? QString() : u"Noto Sans CJK "_s + region;
}

void FontFallback::setLanguage(const QString& language) {
    if (m_language == language)
        return;
    m_language = language;

    // Without the font (noto-fonts-cjk) nothing changes: fontconfig takes what there is
    auto region = regionFor(language);
    if (!region.isEmpty() && !QFontDatabase::hasFamily(u"Noto Sans CJK "_s + region))
        region.clear();
    if (m_region != region) {
        m_region = region;
        apply(region);
    }
    emit languageChanged();
}

void FontFallback::apply(const QString& region) {
    // Back to Qt's own choice first: the families below are looked up as they are without this class
    setFallback({}, {});
    for (const auto& family : std::as_const(m_substituted))
        QFont::removeSubstitutions(family);
    m_substituted.clear();

    if (!region.isEmpty()) {
        const auto substitute = [this](const QString& family, QStringList substitutes) {
            substitutes.removeIf([&family](const QString& name) {
                return name == family || !QFontDatabase::hasFamily(name);
            });
            if (substitutes.isEmpty())
                return;
            QFont::insertSubstitutions(family, substitutes);
            m_substituted << family;
        };

        // The lists of setFallback() are one for all fonts, and sans-serif. A family's substitutes come before them, so
        // fixed-width text keeps full-width characters of its own grid and serif text keeps a serif
        const QStringList mono{ u"Noto Sans Mono"_s, u"Noto Sans Mono CJK "_s + region };
        const QStringList serif{ u"Noto Serif"_s, u"Noto Serif CJK "_s + region };

        // Names that fontconfig resolves but that aren't families of their own. Qt looks in the lists before it asks
        // fontconfig, so it would draw even their Latin letters in Noto Sans. GoogleSansFlex and JetBrains Mono NF
        // are Caelestia's and end-4's defaults
        const auto resolved = [](const QString& name) {
            return QFontInfo(QFont(name)).family();
        };
        QList<std::pair<QString, QStringList>> named;
        for (const auto& name : { u"GoogleSansFlex"_s, u"sans-serif"_s, u"system-ui"_s })
            named.emplaceBack(name, QStringList{ resolved(name) });
        for (const auto& name : { u"JetBrains Mono NF"_s, u"monospace"_s })
            named.emplaceBack(name, QStringList{ resolved(name) } + mono);
        named.emplaceBack(u"serif"_s, QStringList{ resolved(u"serif"_s) } + serif);

        for (const auto& [name, substitutes] : std::as_const(named))
            substitute(name, substitutes);
        const auto families = QFontDatabase::families();
        for (const auto& family : families) {
            // fontconfig's generic names are families for Qt too: done above
            if (m_substituted.contains(family, Qt::CaseInsensitive))
                continue;
            // Noto Sans Mono's file doesn't say that it is fixed-width
            if (QFontDatabase::isFixedPitch(family) || family.split(u' ').contains(u"Mono"_s))
                substitute(family, mono);
            else if (family.contains(u"Serif"_s) && !family.contains(u"Sans"_s))
                substitute(family, serif);
        }

        // Noto Sans before the CJK font, for a letter (Vietnamese) that a font lacks
        const auto sans = u"Noto Sans CJK "_s + region;
        setFallback({ sans }, { u"Noto Sans"_s, sans });
    }

    // Qt clears its font cache there but tells nobody: text already on screen would keep the glyph numbers of the old
    // font and draw them with the new one. This makes every Text, TextInput and TextEdit lay out again
    if (qGuiApp)
        emit qGuiApp->fontDatabaseChanged();
}

} // namespace caelestia4::native

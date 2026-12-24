// caelestia4: which font draws a text while Caelestia4.Native's FontFallback has a language: see run.sh. The module is
// the built one, loaded as QML loads it; the fonts are read from the glyph runs of Qt's own text layout.
#include <QtGui>
#include <QtQml>
#include <QtQuick>

#include <fontconfig/fontconfig.h>

using namespace Qt::StringLiterals;

static int fails = 0;

static void check(bool ok, const QString& what) {
    QTextStream(stdout) << (ok ? "ok: " : "FAIL: ") << what << Qt::endl;
    fails += !ok;
}

// The glyphs of a text by the font that draws them. Family names in lower case: Qt gives a substitute's name so
using Runs = QMap<QString, QList<quint32>>;

// from, length: only the glyphs of these characters
static Runs runs(const QString& family, const QString& text, int weight = QFont::Normal, int from = -1, int length = -1) {
    QFont font(family);
    font.setPixelSize(20);
    font.setWeight(QFont::Weight(weight));
    QTextLayout layout(text, font);
    layout.beginLayout();
    layout.createLine().setLineWidth(10000);
    layout.endLayout();
    Runs result;
    const auto glyphRuns = layout.glyphRuns(from, length);
    for (const auto& run : glyphRuns)
        result[run.rawFont().familyName().toLower()] << run.glyphIndexes();
    for (auto& glyphs : result)
        std::ranges::sort(glyphs);
    return result;
}

static QString show(const Runs& list) {
    return list.keys().join(u" + "_s);
}

// The file and face fontconfig has for a family's regular weight
static QString file(const QString& family) {
    FcPattern* pattern = FcPatternCreate();
    FcPatternAddString(pattern, FC_FAMILY, reinterpret_cast<const FcChar8*>(family.toUtf8().constData()));
    FcPatternAddInteger(pattern, FC_WEIGHT, FC_WEIGHT_REGULAR);
    FcConfigSubstitute(nullptr, pattern, FcMatchPattern);
    FcDefaultSubstitute(pattern);
    FcResult result = FcResultNoMatch;
    FcPattern* match = FcFontMatch(nullptr, pattern, &result);
    FcChar8* path = nullptr;
    int index = -1;
    QString found;
    if (match && FcPatternGetString(match, FC_FILE, 0, &path) == FcResultMatch) {
        FcPatternGetInteger(match, FC_INDEX, 0, &index);
        found = QFileInfo(QString::fromUtf8(reinterpret_cast<const char*>(path))).fileName() + u" face "_s
            + QString::number(index & 0xffff);
    }
    if (match)
        FcPatternDestroy(match);
    FcPatternDestroy(pattern);
    return found;
}

int main(int argc, char** argv) {
    QGuiApplication app(argc, argv);
    QQmlEngine engine;
    QQmlComponent component(&engine);
    // The Text is one that is already on screen when the language changes
    component.setData(R"(
import QtQuick
import Caelestia4.Native
Item {
    property string lang: ""
    function familyFor(l) { return FontFallback.familyFor(l); }
    property string sample: "直骨"
    property alias family: live.font.family
    Binding { target: FontFallback; property: "language"; value: lang }
    Text { id: live; font.pixelSize: 40; text: sample; renderType: Text.NativeRendering }
}
)", QUrl());
    QScopedPointer<QObject> object(component.create());
    auto* item = qobject_cast<QQuickItem*>(object.get());
    if (!item) {
        check(false, u"the module loads: "_s + component.errorString().trimmed());
        return 1;
    }
    const auto familyFor = [item](const QString& language) {
        QVariant result;
        QMetaObject::invokeMethod(item, "familyFor", Q_RETURN_ARG(QVariant, result), Q_ARG(QVariant, language));
        return result.toString();
    };

    const QList<std::pair<QString, QString>> languages{ { u"ja_JP"_s, u"JP"_s }, { u"ko_KR"_s, u"KR"_s },
        { u"zh_CN"_s, u"SC"_s }, { u"zh_TW"_s, u"TC"_s } };
    for (const auto& [language, region] : languages)
        check(familyFor(language) == u"Noto Sans CJK "_s + region, language + u" is written with Noto Sans CJK "_s + region);
    check(familyFor(u"zh-Hant"_s).endsWith(u"TC"_s) && familyFor(u"ja"_s).endsWith(u"JP"_s), u"a short name works too"_s);
    for (const auto& language : { u"en_US"_s, u"vi_VN"_s, u""_s, u"auto"_s, u"Français"_s })
        check(familyFor(language).isEmpty(), u"'%1' has no font of its own"_s.arg(language));

    QStringList missing;
    for (const auto& family : { u"Noto Sans"_s, u"Noto Sans Mono"_s, u"Noto Serif"_s })
        if (!QFontDatabase::hasFamily(family))
            missing << family;
    for (const auto& [language, region] : languages)
        for (const auto& family : { u"Noto Sans CJK "_s, u"Noto Sans Mono CJK "_s, u"Noto Serif CJK "_s })
            if (!QFontDatabase::hasFamily(family + region))
                missing << family + region;

    // The fonts that must not change. The first ones are the shell's; the last ones are names fontconfig resolves
    QStringList exact{ u"Google Sans Flex"_s, u"Readex Pro"_s, u"Rubik"_s, u"Space Grotesk"_s,
        u"JetBrainsMono Nerd Font"_s, u"Noto Sans"_s, u"Noto Sans Mono"_s, u"Noto Serif"_s };
    exact.removeIf([](const QString& family) { return !QFontDatabase::hasFamily(family); });
    QStringList named{ u"monospace"_s, u"serif"_s, u"sans-serif"_s, u"system-ui"_s };
    if (QFontDatabase::hasFamily(u"Google Sans Flex"_s))
        named << u"GoogleSansFlex"_s;
    if (QFontDatabase::hasFamily(u"JetBrainsMono Nerd Font"_s))
        named << u"JetBrains Mono NF"_s;
    const QStringList latin{ u"Wi-Fi 5 GHz"_s, u"Tiếng Việt: ế ẵ ợ đ Ư"_s, u"😀"_s };
    const QStringList icons{ u"Material Symbols Rounded"_s, u"Material Symbols Outlined"_s };
    const QStringList iconNames{ u"settings"_s, u"arrow_drop_down"_s, QString(QChar(0xe8b8)) };
    const auto state = [&] {
        QMap<QString, Runs> all;
        for (const auto& family : exact + named)
            for (const auto& text : latin)
                for (const int weight : { 400, 700 })
                    all[u"%1 %2: %3"_s.arg(family).arg(weight).arg(text)] = runs(family, text, weight);
        for (const auto& family : icons)
            if (QFontDatabase::hasFamily(family))
                for (const auto& text : iconNames)
                    all[u"%1: %2"_s.arg(family, text)] = runs(family, text);
        return all;
    };
    const auto before = state();
    QMap<QString, Runs> digitsBefore;
    for (const auto& family : exact + named)
        digitsBefore[family] = runs(family, u"12"_s);
    const auto hanBefore = runs(u"Noto Sans"_s, u"直"_s);
    const auto same = [&](const QString& when) {
        const auto now = state();
        QStringList changed;
        for (auto it = before.begin(); it != before.end(); ++it)
            if (now[it.key()] != it.value())
                changed << u"%1 (%2, was %3)"_s.arg(it.key(), show(now[it.key()]), show(it.value()));
        check(changed.isEmpty(), when + u": Latin, Vietnamese, emoji and icons keep their fonts and glyphs "_s + changed.join(u"; "_s));
    };

    if (!missing.isEmpty()) {
        // As in CI. What is left to check: a language whose font isn't there changes nothing
        QTextStream(stdout) << "SKIP: the fonts, not installed: " << missing.join(u", "_s) << Qt::endl;
        if (!QFontDatabase::hasFamily(u"Noto Sans CJK JP"_s)) {
            item->setProperty("lang", u"ja_JP"_s);
            same(u"ja_JP without its font"_s);
        }
        return fails > 0;
    }

    QQuickWindow window;
    window.resize(120, 80);
    window.setColor(Qt::white);
    item->setParentItem(window.contentItem());
    window.show();
    const auto grab = [&](const QString& family) {
        item->setProperty("family", family);
        QCoreApplication::processEvents();
        return window.grabWindow();
    };

    QMap<QString, QPair<quint32, quint32>> shape;
    QSet<QString> files;
    // Twice round, so each language also follows another one
    for (int round = 0; round < 2; ++round)
        for (const auto& [language, region] : languages) {
            grab(u"Noto Sans"_s); // the text on screen, drawn in the language before
            item->setProperty("lang", language);
            QCoreApplication::processEvents();
            const auto live = window.grabWindow();
            check(live == grab(u"Noto Sans CJK "_s + region), language + u": a text on screen changes at once"_s);
            if (round == 1)
                continue;

            const auto sans = u"Noto Sans CJK "_s + region;
            const auto mono = u"Noto Sans Mono CJK "_s + region;
            const auto serif = u"Noto Serif CJK "_s + region;
            QMap<QString, QString> wanted;
            for (const auto& family : exact + named)
                wanted[family] = family.contains(u"Mono"_s, Qt::CaseInsensitive) ? mono
                    : family.endsWith(u"serif"_s, Qt::CaseInsensitive) && !family.startsWith(u"sans"_s) ? serif
                                                                                                         : sans;
            QStringList wrong;
            for (auto it = wanted.begin(); it != wanted.end(); ++it) {
                for (const int weight : { 400, 700 })
                    for (const auto& text : { u"直"_s, u"直骨"_s, u"かな"_s, u"설정"_s, u"「骨」。"_s }) {
                        const auto found = runs(it.key(), text, weight);
                        if (show(found) != it.value().toLower())
                            wrong << u"%1 %2 %3: %4"_s.arg(it.key()).arg(weight).arg(text, show(found));
                    }
                // Digits next to a Han character, and the marks after a Latin word
                for (const auto& text : { u"12月24日"_s, u"Wi-Fi、Bluetooth（5 GHz）。"_s }) {
                    const auto own = show(digitsBefore[it.key()]);
                    for (int i = 0; i < text.size(); ++i)
                        if (const auto found = show(runs(it.key(), text, QFont::Normal, i, 1));
                            found != (text.at(i).unicode() < 0x80 ? own : it.value().toLower()))
                            wrong << u"%1 %2: %3 from %4"_s.arg(it.key(), text, text.at(i), found);
                }
            }
            check(wrong.isEmpty(), language + u": Han, kana, Hangul and their marks in every font; digits and Latin keep theirs "_s
                    + wrong.join(u"; "_s));
            const auto glyph = [](const QString& han) { return runs(u"Noto Sans"_s, han).first().value(0); };
            shape[region] = { glyph(u"直"_s), glyph(u"骨"_s) };
            files << file(sans);
            check(file(sans).startsWith(u"NotoSansCJK"_s) && file(serif).startsWith(u"NotoSerifCJK"_s),
                u"%1: 直 is drawn by %2; fixed width %3; serif %4"_s.arg(language, file(sans), file(mono), file(serif)));
            same(language);
        }
    check(files.size() == 4, u"four faces for four languages"_s);
    const auto &jp = shape[u"JP"_s], &sc = shape[u"SC"_s], &tc = shape[u"TC"_s];
    check(jp.first != sc.first && jp.first != tc.first, u"直 has another shape in Japanese than in Chinese"_s);
    check(tc.second != sc.second, u"骨 has another shape in Traditional than in Simplified Chinese"_s);

    item->setProperty("lang", u"vi_VN"_s);
    same(u"vi_VN after zh_TW"_s);
    check(runs(u"Noto Sans"_s, u"直"_s) == hanBefore, u"vi_VN after zh_TW: 直 is fontconfig's choice again"_s);
    return fails > 0;
}

#include "translator.hpp"

#include <qdirlisting.h>
#include <qendian.h>
#include <qfile.h>
#include <qlocale.h>
#include <qloggingcategory.h>

#include <cstring>

#include "config/rootnodes.hpp"
#include "util/i18n.hpp"

namespace {

Q_LOGGING_CATEGORY(lcI18n, "caelestia.i18n", QtInfoMsg)

} // namespace

namespace caelestia::shell::i18n {

using Qt::StringLiterals::operator""_s;

namespace {

constexpr quint32 k_magic = 0x950412de;
constexpr quint32 k_magicSwapped = 0xde120495;
constexpr qsizetype k_headerSize = 28;

// .mo header field offsets
constexpr qsizetype k_countOffset = 8;
constexpr qsizetype k_origsOffset = 12;
constexpr qsizetype k_transOffset = 16;

// Table entries are a uint32 length followed by a uint32 offset
constexpr qsizetype k_entrySize = 8;
constexpr qsizetype k_entryOffsetField = 4;

// caelestia4: the language the texts in the code are written in
const QString k_sourceLang = u"en_US"_s;

QString resourceDir() {
    static const QString k_s = u":/qt/qml/Caelestia/I18n/"_s;
    return k_s;
}

// Substitutes the count into a plural form. `%n` is plain, `%Ln` is localised
void substitutePercentN(QString& text, int n, const QLocale& locale) {
    qsizetype pos = 0;
    while ((pos = text.indexOf(u'%', pos)) >= 0) {
        auto len = 1;
        const auto localised = pos + len < text.size() && text.at(pos + len) == u'L';
        if (localised)
            ++len;

        if (pos + len >= text.size() || text.at(pos + len) != u'n') {
            pos += len;
            continue;
        }

        const auto count = localised ? locale.toString(n) : QString::number(n);
        text.replace(pos, len + 1, count);
        pos += count.size();
    }
}

} // namespace

Translator::Translator(QObject* parent)
    : QObject(parent)
    , m_supportedLanguages(findSupportedLangs()) {
    const auto* general = config::ConfigSingleton::instance()->general();
    QObject::connect(general, &config::GeneralConfig::languageChanged, this, [this, general] {
        setLanguage(resolveLanguage(general->language()));
    });

    m_language = resolveLanguage(general->language());
    loadTranslations();
}

bool Translator::trsChangedFlag() {
    return false;
}

QStringList Translator::supportedLanguages() const {
    return m_supportedLanguages;
}

QString Translator::language() const {
    return m_language;
}

QLocale Translator::locale() const {
    const auto system = QLocale::system();
    const QLocale wanted(m_language);
    // caelestia4: by language and script, not by name: the same language as the system's keeps the system's own region
    // (dates in Hong Kong's or Britain's way), though its texts come from the zh_TW catalogue or are the source texts
    if (m_language.isEmpty() || (wanted.language() == system.language() && wanted.script() == system.script()))
        return system;
    return wanted;
}

void Translator::setLanguageQml(const QString& language) {
    // The connection in the ctor will update the lang in this
    config::ConfigSingleton::instance()->general()->set_language(language);
}

QString Translator::_tr(const QString& text, const QString& context, bool markedOnly) const {
    if (text.isEmpty())
        return text;

    if (util::i18n::isMarked(text)) {
        if (!context.isEmpty())
            qCWarning(lcI18n) << "Attempted to translate a marked string with context. "
                                 "Context should be baked in when marking, ignoring context.";

        const auto marked = util::i18n::parseMarked(text);
        auto result = marked.n < 0 ? translate(marked.text, marked.context)
                                   : translatePlural(marked.text, marked.plural, marked.n, marked.context);
        for (const auto& arg : marked.args)
            result = result.arg(util::i18n::isMarked(arg) ? _tr(arg, {}, true) : arg);
        return result;
    }

    if (markedOnly)
        return text; // Don't translate unmarked strings when markedOnly

    return translate(text, context);
}

QString Translator::_trN(const QString& text, const QString& plural, int n, const QString& context) const {
    if (util::i18n::isMarked(text)) {
        qCWarning(lcI18n) << "Attempted to translate a marked string with plural forms. "
                             "Plural forms should be baked in when marking, ignoring plural forms.";
        return _tr(text, context, false);
    }

    if (text.isEmpty())
        return text;

    return translatePlural(text, plural, n, context);
}

QString Translator::mark(const QString& text, const QStringList& args) {
    return util::i18n::detail::doMark(text, {}, -1, {}, args);
}

QString Translator::markCtx(const QString& text, const QString& context, const QStringList& args) {
    return util::i18n::detail::doMark(text, {}, -1, context, args);
}

QString Translator::markN(const QString& text, const QString& plural, int n, const QStringList& args) {
    return util::i18n::detail::doMark(text, plural, n, {}, args);
}

QString Translator::markCtxN(
    const QString& text, const QString& plural, int n, const QString& context, const QStringList& args) {
    return util::i18n::detail::doMark(text, plural, n, context, args);
}

QStringList Translator::findSupportedLangs() {
    QStringList langs;
    const QDirListing listing(resourceDir(), { u"*.mo"_s }, QDirListing::IteratorFlag::FilesOnly);
    for (const auto& f : listing)
        langs << f.completeBaseName();
    // caelestia4: the source texts are English, so it needs no catalogue to be chosen
    if (!langs.contains(k_sourceLang))
        langs.prepend(k_sourceLang);
    return langs;
}

void Translator::loadTranslations() {
    m_catalog.clear();
    m_count = 0;

    if (m_language.isEmpty())
        return;

    QFile file(resourceDir() + m_language + u".mo"_s);
    // caelestia4: English, or a language only end-4's half has: the source texts, which is no fault
    if (!file.exists()) {
        qCDebug(lcI18n) << "No catalog for" << m_language << "- using the source texts";
        return;
    }
    if (!file.open(QIODevice::ReadOnly)) {
        qCWarning(lcI18n) << "Failed to open catalog for" << m_language;
        return;
    }

    auto data = file.readAll();
    if (data.size() < k_headerSize) {
        qCWarning(lcI18n) << "Truncated catalog for" << m_language;
        return;
    }

    // Magic read as big endian to find the file's real byte order
    const auto magic = qFromBigEndian<quint32>(data.constData());
    if (magic != k_magic && magic != k_magicSwapped) {
        qCWarning(lcI18n) << "Bad magic in catalog for" << m_language;
        return;
    }

    m_littleEndian = magic == k_magicSwapped;
    m_catalog = std::move(data);

    const auto count = readU32(k_countOffset);
    const auto origs = readU32(k_origsOffset);
    const auto trans = readU32(k_transOffset);

    // Validate tables
    const auto tableSize = k_entrySize * static_cast<qsizetype>(count);
    if (static_cast<qsizetype>(origs) + tableSize > m_catalog.size() ||
        static_cast<qsizetype>(trans) + tableSize > m_catalog.size()) {
        qCWarning(lcI18n) << "Corrupt string tables in catalog for" << m_language;
        m_catalog.clear();
        return;
    }

    m_count = count;
    m_origs = origs;
    m_trans = trans;

    // The metadata entry keyed by the empty msgid carries the Plural-Forms rule
    if (!m_plurals.parse(lookupRaw("")))
        qCDebug(lcI18n) << "No usable Plural-Forms for" << m_language << "- assuming the default rule";

    qCDebug(lcI18n) << "Loaded" << m_count << "messages for" << m_language;
}

quint32 Translator::readU32(qsizetype offset) const {
    const auto* raw = m_catalog.constData();
    return m_littleEndian ? qFromLittleEndian<quint32>(raw + offset) : qFromBigEndian<quint32>(raw + offset);
}

QByteArray Translator::catalogKey(const QString& text, const QString& context) {
    if (context.isEmpty())
        return text.toUtf8();
    return context.toUtf8() + util::i18n::k_contextSep.toLatin1() + text.toUtf8();
}

QString Translator::segment(QByteArrayView blob, quint32 index) {
    for (quint32 i = 0; i < index; ++i) {
        const auto nul = blob.indexOf('\0');
        if (nul < 0)
            return {}; // Catalog has fewer forms than the rule asked for
        blob = blob.sliced(nul + 1);
    }

    const auto nul = blob.indexOf('\0');
    return QString::fromUtf8(nul < 0 ? blob : blob.first(nul));
}

QByteArrayView Translator::lookupRaw(QByteArrayView key) const {
    const auto* raw = m_catalog.constData();

    // Entries are sorted against msgid, so we can use a binary search
    quint32 lo = 0;
    quint32 hi = m_count;
    while (lo < hi) {
        const auto probe = lo + (hi - lo) / 2;
        const auto entry = static_cast<qsizetype>(m_origs) + k_entrySize * probe;
        const auto len = static_cast<qsizetype>(readU32(entry));
        const auto off = static_cast<qsizetype>(readU32(entry + k_entryOffsetField));
        if (off + len > m_catalog.size())
            return {};

        // Plural entries store `msgid \0 msgid_plural`, only the msgid is part of the key
        const QByteArrayView orig(raw + off, len);
        const auto nul = orig.indexOf('\0');
        const auto msgid = nul < 0 ? orig : orig.first(nul);

        auto cmp = std::memcmp(key.constData(), msgid.constData(), static_cast<size_t>(qMin(key.size(), msgid.size())));
        if (cmp == 0 && key.size() != msgid.size())
            cmp = key.size() < msgid.size() ? -1 : 1;

        if (cmp == 0) {
            const auto hit = static_cast<qsizetype>(m_trans) + k_entrySize * probe;
            const auto tlen = static_cast<qsizetype>(readU32(hit));
            const auto toff = static_cast<qsizetype>(readU32(hit + k_entryOffsetField));
            if (toff + tlen > m_catalog.size())
                return {};
            return { raw + toff, tlen };
        }

        if (cmp < 0)
            hi = probe;
        else
            lo = probe + 1;
    }

    return {};
}

QString Translator::lookup(QByteArrayView key, quint32 index) const {
    const auto blob = lookupRaw(key);
    return blob.isNull() ? QString() : segment(blob, index);
}

QString Translator::translate(const QString& text, const QString& context) const {
    if (m_count == 0)
        return text;

    const auto translated = lookup(catalogKey(text, context));
    return translated.isNull() ? text : translated;
}

QString Translator::translatePlural(const QString& text, const QString& plural, int n, const QString& context) const {
    auto result = n == 1 ? text : plural; // Default English plural rule

    if (m_count > 0) {
        const auto translated = lookup(catalogKey(text, context), m_plurals.evaluate(n));
        if (!translated.isNull())
            result = translated;
    }

    substitutePercentN(result, n, locale());
    return result;
}

QString Translator::langForLocale() const {
    const auto lang = matchLanguage(QLocale::system().uiLanguages(QLocale::TagSeparator::Underscore));
    if (lang.isEmpty())
        qCDebug(lcI18n) << "No catalog for any of the system UI languages";
    // caelestia4: a system in French with English second (LANGUAGE=fr:en) stays French: the texts here are the source
    // texts either way, and the dates and end-4's half, which may have a French catalogue, follow the empty name
    if (lang == k_sourceLang && QLocale::system().language() != QLocale::English)
        return {};
    return lang;
}

// caelestia4: the first of these names (most wanted first, as QLocale::uiLanguages gives them) that we have texts for
QString Translator::matchLanguage(const QStringList& langs) const {
    for (const auto& lang : langs) {
        if (m_supportedLanguages.contains(lang))
            return lang;
        // Any English: the source texts. Without this a system set to en_GB with a second language would get the second
        if (lang == u"en"_s || lang.startsWith(u"en_"_s))
            return k_sourceLang;
        // Hong Kong and Macau read Traditional Chinese, Singapore Simplified: Qt names the script for them
        if (lang.startsWith(u"zh_Hant"_s) && m_supportedLanguages.contains(u"zh_TW"_s))
            return u"zh_TW"_s;
        if (lang.startsWith(u"zh_Hans"_s) && m_supportedLanguages.contains(u"zh_CN"_s))
            return u"zh_CN"_s;
    }
    return {};
}

QString Translator::resolveLanguage(const QString& language) const {
    if (language.isEmpty())
        return langForLocale();

    if (m_supportedLanguages.contains(language))
        return language;

    const QLocale wanted(language);
    if (wanted.language() == QLocale::C) {
        qCWarning(lcI18n) << "Unsupported language" << language << "- falling back to the system locale";
        return langForLocale();
    }

    // caelestia4: a language without a catalogue here (end-4's half may have one, e.g. fr_FR) is still the one that was
    // chosen: the source texts with its dates, never the system's language
    const auto lang = matchLanguage(wanted.uiLanguages(QLocale::TagSeparator::Underscore));
    return lang.isEmpty() ? wanted.name() : lang;
}

void Translator::setLanguage(const QString& language) {
    if (m_language == language)
        return;

    m_language = language;
    loadTranslations(); // Load before emitting cause trsChangedFlag reuses the signal
    emit languageChanged();
}

} // namespace caelestia::shell::i18n

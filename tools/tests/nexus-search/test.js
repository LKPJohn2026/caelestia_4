// caelestia4: SearchIndex.qml's own index, query parsing and scoring, taken out of the QML and run under node over a
// small registry in six languages. The texts here are this test's own (not the catalogues'), so a changed translation
// doesn't break it. Run by run.sh
"use strict";
const fs = require("fs");
const path = require("path");
const vm = require("vm");

const nexus = path.join(__dirname, "../../../dots/.config/quickshell/ii/modules/caelestia/nexus");
let fails = 0;
function check(ok, what) {
    console.log((ok ? "ok: " : "FAIL: ") + what);
    if (!ok)
        fails++;
}

// The text from the "{" at `open` to its "}". Strings, comments and regexes with a lone brace would break this; the
// two files have none
function block(src, open) {
    let depth = 0;
    for (let i = open; i < src.length; i++) {
        if (src[i] === "{")
            depth++;
        else if (src[i] === "}" && --depth === 0)
            return src.slice(open, i + 1);
    }
    throw new Error("no closing brace");
}

// A QML object as a JS one: its functions, and the named properties as getters (kept after the first read)
function load(file, props, scope) {
    const src = fs.readFileSync(path.join(nexus, file), "utf8");
    const root = {};
    const ctx = vm.createContext(Object.assign({ root, console }, scope));
    // Qt's String.arg(): the lowest %N
    vm.runInContext(`String.prototype.arg = function (v) {
        const n = Math.min(...[...this.matchAll(/%(\\d)/g)].map(m => Number(m[1])));
        return this.split("%" + n).join(String(v));
    };`, ctx);
    const names = [];
    for (const m of src.matchAll(/^    function (\w+)\(([^)]*)\)(?:: \w+)? \{/gm)) {
        const args = m[2].split(",").map(a => a.split(":")[0].trim()).filter(a => a).join(", ");
        root[m[1]] = vm.runInContext(`(function (${args}) ${block(src, m.index + m[0].length - 1)})`, ctx);
        names.push(m[1]);
    }
    for (const name of props) {
        const m = new RegExp(`^    readonly property \\w+ ${name}: (.*)$`, "m").exec(src);
        if (!m)
            throw new Error(`${file}: no property ${name}`);
        const at = m.index + m[0].length - m[1].length;
        const body = m[1] === "{" ? `(function () ${block(src, at)})()` : m[1] === "({" ? `(${block(src, at + 1)})` : m[1];
        let value, done = false;
        Object.defineProperty(root, name, {
            get: () => {
                if (!done) {
                    value = vm.runInContext(body, ctx);
                    done = true;
                }
                return value;
            },
            set: undefined
        });
        names.push(name);
    }
    // QML finds an object's own names without "root."
    for (const name of names)
        Object.defineProperty(ctx, name, { get: () => root[name] });
    return root;
}

// ---- a small Tr: one language's dictionary. A mark is "\x01" and the text, as Tr.mark makes it
const mark = s => "\x01" + s;
const trFor = dict => {
    const tr = s => {
        s = String(s ?? "").replace(/^\x01/, "");
        return dict[s] ?? s;
    };
    return { tr, mark, trCtx: s => tr(s), trN: (one, many, n) => tr(n === 1 ? one : many).split("%n").join(n) };
};

// ---- the registry: [English, vi, ja, ko, zh_CN, zh_TW]
const langs = ["en_US", "vi_VN", "ja_JP", "ko_KR", "zh_CN", "zh_TW"];
const texts = [
    ["Wallpaper & style", "Hình nền & phong cách", "壁紙とスタイル", "배경 화면 및 스타일", "壁纸与样式", "桌布與樣式"],
    ["Wallpaper, fonts, colours", "Hình nền, phông chữ, màu sắc", "壁紙、フォント、色", "배경 화면, 글꼴, 색상", "壁纸、字体、颜色", "桌布、字型、色彩"],
    ["Display", "Màn hình", "ディスプレイ", "디스플레이", "显示", "顯示"],
    ["Resolution, scale, refresh rate", "Độ phân giải, tỉ lệ, tần số quét", "解像度、拡大率、リフレッシュレート", "해상도, 배율, 주사율", "分辨率、缩放、刷新率", "解析度、縮放、更新頻率"],
    ["Network", "Mạng", "ネットワーク", "네트워크", "网络", "網路"],
    ["Wi-Fi, ethernet, VPN", "Wi-Fi, ethernet, VPN", "Wi-Fi、イーサネット、VPN", "Wi-Fi, 이더넷, VPN", "Wi-Fi、以太网、VPN", "Wi-Fi、乙太網路、VPN"],
    ["Panels", "Bảng điều khiển", "パネル", "패널", "面板", "面板"],
    ["Bar, dashboard, sidebar", "Thanh, bảng tổng quan, thanh bên", "バー、ダッシュボード、サイドバー", "막대, 대시보드, 사이드바", "栏、仪表板、侧边栏", "列、儀表板、側邊欄"],
    ["Services", "Dịch vụ", "サービス", "서비스", "服务", "服務"],
    ["Notifications, weather", "Thông báo, thời tiết", "通知、天気", "알림, 날씨", "通知、天气", "通知、天氣"],
    ["Language & region", "Ngôn ngữ & khu vực", "言語と地域", "언어 및 지역", "语言和地区", "語言與地區"],
    ["Taskbar", "Thanh tác vụ", "タスクバー", "작업 표시줄", "任务栏", "工作列"],
    ["Clock", "Đồng hồ", "時計", "시계", "时钟", "時鐘"],
    ["Notifications", "Thông báo", "通知", "알림", "通知", "通知"],
    ["Night light", "Ánh sáng đêm", "夜間モード", "야간 조명", "夜间模式", "夜間模式"],

    ["Interface language", "Ngôn ngữ giao diện", "パネルと設定の言語", "패널 및 설정 언어", "面板和设置语言", "面板與設定的語言"],
    ["Dim the background", "Làm mờ nền", "背景を暗くする", "배경 어둡게 하기", "调暗背景", "調暗背景"],
    ["Refresh the list", "Làm mới danh sách", "リストを更新", "목록 새로 고침", "刷新列表", "重新整理清單"],
    ["Transparency", "Độ trong suốt", "パネルの透明度", "패널 투명도", "面板透明度", "面板透明度"],
    ["Notification sound", "Âm thanh thông báo", "「通知」の音", "알림 소리", "通知声音", "通知音效"],
    ["Plays when a message arrives", "Phát khi có tin nhắn đến", "メッセージが届いたときに鳴ります", "메시지가 오면 재생됩니다", "收到消息时播放", "收到訊息時播放"],
    ["ringtone", "nhạc chuông", "着信音", "벨소리", "铃声", "鈴聲"],
    ["Show seconds", "Hiện giây", "秒を表示", "초 표시", "显示秒数", "顯示秒數"],
    ["Font", "Phông chữ", "ウィンドウのフォント", "창 글꼴", "窗口字体", "視窗字型"],
    ["Which typeface the text uses", "Kiểu chữ dùng cho văn bản", "文字の書体を選びます", "글자에 쓰는 서체", "文字使用的字体样式", "文字使用的字體樣式"],
    ["Default browser", "Trình duyệt mặc định", "既定のブラウザ", "기본 브라우저", "默认浏览器", "預設瀏覽器"],
    ["Volume step", "Bước âm lượng", "音量の変化量", "볼륨 단계", "音量步长", "音量間距"],
    ["Keep room logs for", "Giữ nhật ký phòng trong", "ルームの記録の保存期間", "룸 기록 보관 기간", "房间日志保留时间", "聊天室記錄保留時間"],
    ["%n day", "%n ngày", "%n日", "%n일", "%n 天", "%n 天"],
    ["%n days", "%n ngày", "%n日", "%n일", "%n 天", "%n 天"],
    ["%1 %2", "%1 %2", "%1%2", "%1%2", "%1 %2", "%1 %2"],
    ["min", "phút", "分", "분", "分钟", "分鐘"]
];
const dictFor = lang => Object.fromEntries(texts.map(t => [t[0], t[langs.indexOf(lang)]]));

const entries = {
    "c:general.language": { route: "language", title: mark("Interface language") },
    "c:overview.dim": { route: "appearance", title: mark("Dim the background") },
    "c:plugins.refresh": { route: "services", title: mark("Refresh the list") },
    "c:appearance.transparency.base": { route: "appearance", title: mark("Transparency") },
    "e4:sounds.notifications": { route: "services", section: mark("Notifications"), title: mark("Notification sound"), desc: mark("Plays when a message arrives"), keywords: [mark("ringtone")] },
    "c:bar.clock.showSeconds": { route: "panels/taskbar", section: mark("Clock"), title: mark("Show seconds") },
    "c:appearance.font.body": { route: "appearance", title: mark("Font"), desc: mark("Which typeface the text uses") },
    "c:general.apps.browser": { route: "services", title: mark("Default browser") },
    "c:services.audioIncrement": { route: "services", title: mark("Volume step") }
};

function indexFor(lang) {
    const Tr = trFor(dictFor(lang));
    const page = (id, label, description, subPages) => ({ id, label: Tr.tr(label), description: Tr.tr(description), subPages, icon: "" });
    const pages = [
        page("appearance", "Wallpaper & style", "Wallpaper, fonts, colours"),
        page("display", "Display", "Resolution, scale, refresh rate"),
        page("network", "Network", "Wi-Fi, ethernet, VPN"),
        page("panels", "Panels", "Bar, dashboard, sidebar", ["taskbar"]),
        page("services", "Services", "Notifications, weather"),
        page("language", "Language & region", "")
    ];
    const PageRegistry = {
        pages,
        indexOf: id => pages.findIndex(p => p.id === id),
        subPageIndex: (i, name) => {
            const at = (pages[i]?.subPages ?? []).indexOf(name);
            return at < 0 ? -1 : at + 1;
        }
    };
    const fuzzyCtx = vm.createContext({});
    vm.runInContext(fs.readFileSync(path.join(nexus, "../utils/scripts/fuzzysort.js"), "utf8").replace(/^\.pragma.*$/m, ""), fuzzyCtx);
    const scope = { Tr, PageRegistry, Registry: { entries }, Fuzzy: { single: fuzzyCtx.single, prepare: fuzzyCtx.prepare } };
    const props = ["subPages", "pageLabels", "_cjkLetters", "_cjk", "_wordRe", "_tokenRe", "_cjkSpaceRe", "items"];
    return {
        // The ids found, best first
        find: (query, minScore) => {
            // `parsed` and `results` are read once per object, so each query has its own
            const root = load("navpane/SearchIndex.qml", [...props, "parsed", "results"], scope);
            root.query = query;
            root.limit = 50;
            root.minScore = minScore ?? 0;
            return Array.from(root.results.list, it => it.id);
        }
    };
}

// ---- [query, the id that must come first]; `among`: it only has to be found; `none`: nothing may be
const cases = {
    en_US: [
        ["lang", "language"], ["interface language", "c:general.language"], ["transparency", "c:appearance.transparency.base"],
        ["ringtone", "e4:sounds.notifications"], ["clock seconds", "c:bar.clock.showSeconds"], ["wi-fi", "network"],
        ["typeface", "c:appearance.font.body"], ["parency", "c:appearance.transparency.base"],
        ["c:bar.clock.showSeconds", "c:bar.clock.showSeconds"], ["ｃｌｏｃｋ", "panels/taskbar/clock", "among-seconds"]
    ],
    vi_VN: [
        ["do trong suot", "c:appearance.transparency.base"], ["Độ trong", "c:appearance.transparency.base"],
        ["làm mờ", "c:overview.dim"], ["làm mới", "c:plugins.refresh"], ["lam mo", "c:overview.dim"],
        ["nhạc chuông", "e4:sounds.notifications"], ["ngôn ngữ giao diện", "c:general.language"], ["transparency", "c:appearance.transparency.base"]
    ],
    ja_JP: [
        ["言語", "language"], ["設定の言語", "c:general.language"], ["透明度", "c:appearance.transparency.base"], ["通知の音", "e4:sounds.notifications"],
        ["着信音", "e4:sounds.notifications"], ["メッセージ", "e4:sounds.notifications"], ["書体", "c:appearance.font.body"],
        ["暗く", "c:overview.dim"], ["ブラウザー", "c:general.apps.browser"], ["ブラウザ", "c:general.apps.browser"],
        ["壁紙", "appearance"], ["ネットワーク", "network"], ["ﾈｯﾄﾜｰｸ", "network"], ["Ｗｉ－Ｆｉ", "network"], ["Wi-Fiイーサネット", "network"],
        ["時計 秒", "c:bar.clock.showSeconds"], ["時計秒を表示", "c:bar.clock.showSeconds"], ["「通知」", "services", "among-sound"],
        ["タスクバー", "panels/taskbar"], ["解像度", "display"], ["transparency", "c:appearance.transparency.base"]
    ],
    ko_KR: [
        ["언어", "language"], ["설정 언어", "c:general.language"], ["투명도", "c:appearance.transparency.base"], ["알림 소리", "e4:sounds.notifications"],
        ["알림소리", "e4:sounds.notifications"], ["벨소리", "e4:sounds.notifications"], ["서체", "c:appearance.font.body"], ["글꼴", "c:appearance.font.body"],
        ["배경화면", "appearance"], ["배경 화면", "appearance"], ["작업표시줄", "panels/taskbar"], ["브라우저", "c:general.apps.browser"],
        ["시계 초", "c:bar.clock.showSeconds"], ["해상도", "display"], ["language", "language"]
    ],
    zh_CN: [
        ["语言", "language"], ["设置语言", "c:general.language"], ["透明度", "c:appearance.transparency.base"], ["通知声音", "e4:sounds.notifications"],
        ["声音", "e4:sounds.notifications"], ["铃声", "e4:sounds.notifications"], ["消息", "e4:sounds.notifications"], ["字体", "c:appearance.font.body"],
        ["壁纸", "appearance"], ["浏览器", "c:general.apps.browser"], ["时钟秒数", "c:bar.clock.showSeconds"], ["分辨率", "display"], ["font", "c:appearance.font.body"]
    ],
    zh_TW: [
        ["語言", "language"], ["設定的語言", "c:general.language"], ["透明度", "c:appearance.transparency.base"], ["通知音效", "e4:sounds.notifications"],
        ["鈴聲", "e4:sounds.notifications"], ["訊息", "e4:sounds.notifications"], ["字型", "c:appearance.font.body"], ["桌布", "appearance"],
        ["瀏覽器", "c:general.apps.browser"], ["工作列", "panels/taskbar"], ["時鐘秒數", "c:bar.clock.showSeconds"], ["解析度", "display"]
    ]
};
const nothing = {
    en_US: ["zzz"],
    vi_VN: ["pin"],
    ja_JP: ["電池", "通度"],
    // 정보 (information) isn't the end of one word and the start of the next ("설정 보기")
    ko_KR: ["배터리", "정언"],
    zh_CN: ["电池", "面度"],
    zh_TW: ["電池", "面度"]
};

for (const lang of langs) {
    const index = indexFor(lang);
    for (const [query, id, kind] of cases[lang]) {
        const found = index.find(query);
        const want = kind === "among-seconds" ? "c:bar.clock.showSeconds" : kind === "among-sound" ? "e4:sounds.notifications" : id;
        const ok = kind ? found.includes(want) : found[0] === want;
        check(ok, `${lang}: "${query}" ${kind ? "finds" : "finds first"} ${want}${ok ? "" : ` (found: ${found.slice(0, 4).join(", ") || "nothing"})`}`);
    }
    for (const query of nothing[lang]) {
        const found = index.find(query);
        check(found.length === 0, `${lang}: "${query}" finds nothing${found.length ? ` (found: ${found.slice(0, 4).join(", ")})` : ""}`);
    }
}

// ---- minScore, for the launcher's mixed list: only a title that has every word, best first as ever
{
    const index = indexFor("en_US");
    for (const query of ["transparency", "notification", "show sec", "volume step", "notifications notification sound"]) {
        const all = index.find(query), strict = index.find(query, 560);
        check(strict.length > 0 && strict.length <= all.length && strict.join() === all.slice(0, strict.length).join(),
              `minScore 560: "${query}" finds the best of what it finds without: ${strict.join(", ")}`);
    }
    // a typo, a keyword, a word of the description, the section's name alone
    for (const query of ["nterface", "ringtone", "arrives", "clock"])
        check(index.find(query).length > 0 && index.find(query, 560).length === 0, `minScore 560: "${query}" finds nothing (${index.find(query).slice(0, 2).join(", ")} without it)`);
}

// ---- values
for (const [lang, days, minutes] of [["en_US", "3 days", "25 min"], ["vi_VN", "3 ngày", "25 phút"], ["ja_JP", "3日", "25分"], ["ko_KR", "3일", "25분"], ["zh_CN", "3 天", "25 分钟"], ["zh_TW", "3 天", "25 分鐘"]]) {
    const f = load("common/SettingFormat.qml", ["durationUnits"], { Tr: trFor(dictFor(lang)) });
    check(f.format({ type: "int", unit: "days" }, 3, null) === days, `${lang}: 3 days read "${days}"`);
    check(f.format({ type: "duration", unit: "s" }, 1500, null) === minutes, `${lang}: 1500 s read "${minutes}"`);
}
const f = load("common/SettingFormat.qml", ["durationUnits"], { Tr: trFor({}) });
check(f.format({ type: "duration", unit: "ms" }, 1250, null) === "1250 ms", "a duration no larger unit holds keeps its own");
check(f.format({ type: "real", unit: "%", scale: 100 }, 0.07, null) === "7 %", "a scaled value reads as shown");
check(f.format({ options: [{ value: 1, label: mark("Display") }] }, 1, null) === "Display", "an option reads as its label");
check(f.format({}, null, null) === "" && f.format(null, true, null) === "On", "no value and no entry are safe");
for (const [file, uses] of [["navpane/SearchIndex.qml", 2], ["common/RowSetting.qml", 1]]) {
    const n = fs.readFileSync(path.join(nexus, file), "utf8").split("SettingFormat.format(").length - 1;
    check(n === uses, `${file} says values with SettingFormat`);
}

process.exit(fails ? 1 : 0);

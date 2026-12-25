pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import Quickshell
import qs.modules.caelestia.components
import qs.modules.caelestia.nexus as Nexus
import qs.modules.caelestia.nexus.common
import "modules/caelestia/nexus/navpane" as Nav
import "modules/caelestia/nexus/common/outline.js" as Outline

// caelestia4: see run.sh. Each step waits until what it looks at is so (20 s at most), then the next one starts
ShellRoot {
    id: root

    property int fails: 0
    property int step: 0
    property int ticks: 0
    readonly property var page: pageLoader.item
    readonly property var nav: navList

    function check(what: string, ok: bool, more: var): void {
        console.log(ok ? "ok:" : "FAIL:", what, ok ? "" : `(${JSON.stringify(more ?? null)})`);
        if (!ok)
            fails++;
    }
    function texts(): string {
        return page.outline.map(e => (e.depth ? ">" : "") + e.text).join("|");
    }
    // Where an outline entry's heading is in the view, from its top
    function shownAt(i: int): real {
        return page.outline[i].item.mapToItem(page.flickable, 0, 0).y;
    }
    function find(item: var, test: var): var {
        for (const k of [...(item?.children ?? []), ...(item?.item ? [item.item] : [])]) {
            const hit = test(k) ? k : root.find(k, test);
            if (hit)
                return hit;
        }
        return null;
    }
    // The outline in the sidebar: its lines, the marked one in brackets
    function sidebar(): string {
        const entry = navList.contentItem.children[0].children.find(c => c.outline);
        const out = [];
        const list = entry?.outline;
        root.find(list, i => {
            if (i.modelData && i.visible)
                out.push(i.current ? `[${i.modelData.text}]` : i.modelData.text);
            return false;
        });
        return out.join("|");
    }
    function sidebarOutline(): var {
        return navList.contentItem.children[0].children.find(c => c.outline)?.outline;
    }

    function rules(): void {
        const e = (text, path, visible) => ({ item: text, text, path, visible: visible !== false, depth: 0 });
        const names = list => Outline.order(list).map(x => x.text).join("");
        check("the page's order, not the order they came in", names([e("c", [0, 10]), e("a", [0, 2]), e("b", [0, 9, 0])]) === "abc");
        check("a section before what is in it", names([e("b", [0, 3, 1, 0]), e("a", [0, 3])]) === "ab");
        check("hidden and nameless ones are left out", names([e("a", [0]), e("b", [1], false), e(" ", [2]), e("", [3]), e("c", [4])]) === "ac");
        const ys = [40, 200, 900, 1500, 1950];
        const at = y => Outline.currentIndex(ys, y, 500, 2000, 100);
        check("no sections: none is current", Outline.currentIndex([], 0, 500, 2000, 100) === -1);
        check("at the top it is the first, also with a second one near", Outline.currentIndex([40, 80], 0, 500, 2000, 100) === 0 && at(-16) === 0);
        check("then the last one above the line", at(99) === 0 && at(100) === 1 && at(799) === 1 && at(800) === 2 && at(1400) === 3);
        check("at the very end the last one, however short", at(1500) === 4 && at(1520) === 4);
        check("first heading far down: still the first", Outline.currentIndex([700, 900], 50, 500, 2000, 100) === 0);
        check("three headings on a page longer than its view", Outline.worthShowing(3, 700, 500) && !Outline.worthShowing(2, 700, 500) && !Outline.worthShowing(9, 600, 500) && !Outline.worthShowing(9, 600, 0));
        const o = [{ item: 1, text: "a", depth: 0 }];
        check("an unchanged outline is seen as such", Outline.same(o, [{ item: 1, text: "a", depth: 0 }]) && !Outline.same(o, [{ item: 2, text: "a", depth: 0 }]) && !Outline.same(o, [{ item: 1, text: "b", depth: 0 }]) && !Outline.same(o, []));
    }

    readonly property var steps: [
        {
            until: () => root.texts() === "One|Two|Three|Four|Five|Advanced" && root.page.outlineShown,
            then: () => {
                root.check("the headings in order, the closed section's own left out", true);
                root.check("they are headings to a screen reader", root.page.outline[0].item.Accessible.role === Accessible.Heading && root.page.outline[0].item.Accessible.name === "One");
                root.check("the page in front is known", state.activePage === root.page);
                root.check("the first is current", root.page.outlineIndex === 0, root.page.outlineIndex);
            }
        },
        {
            until: () => root.sidebar() === "[One]|Two|Three|Four|Five|Advanced",
            then: () => {
                root.check("the sidebar lists them under the page, the current one marked", true);
                root.page.flickable.contentY = root.page.outline[2].item.y - 20;
                root.check("scrolled by hand: the mark follows", root.page.outlineIndex === 2 && root.sidebar().includes("[Three]"), root.sidebar());
                root.page.jumpToSection(3);
                root.check("a jump puts the heading under the faded edge", Math.abs(root.shownAt(3) - root.page.flickable.height * 0.2) < 1 && root.page.outlineIndex === 3, root.shownAt(3));
                const list = root.sidebarOutline();
                const line = root.find(list, i => i.modelData?.text === "Two");
                root.find(line, i => typeof i.press === "function").clicked(null);
                root.check("a click in the sidebar goes there", root.page.outlineIndex === 1 && Math.abs(root.shownAt(1) - root.page.flickable.height * 0.2) < 1);
                list.forceActiveFocus();
                list.moveKey(1);
                root.check("the arrows only move the ring", list.keyIdx === 2 && root.page.outlineIndex === 1);
                list.openKey();
                root.check("and Enter goes there", root.page.outlineIndex === 2);
                root.page.jumpToSection(4);
                root.page.jumpToSection(99);
                root.check("no such section: nothing moves", root.page.outlineIndex === 4);
                root.page.jumpToSection(5);
            }
        },
        {
            until: () => root.texts() === "One|Two|Three|Four|Five|Advanced|>Inner" && root.shownAt(5) < root.page.flickable.height * 0.5,
            then: () => {
                root.check("a jump to a closed section opens it, and what is in it joins the outline", root.page.outline[5].item.expanded);
                root.check("the section jumped to stays marked", root.page.outlineIndex === 5, root.page.outlineIndex);
                root.page.flickable.contentY = root.page.flickable.contentHeight - root.page.flickable.height;
                root.check("scrolled to the end: the last", root.page.outlineIndex === 6, root.page.outlineIndex);
                root.page.hideTwo = true;
                root.page.threeText = "Three B";
            }
        },
        {
            until: () => root.texts() === "One|Three B|Four|Five|Advanced|>Inner",
            then: () => {
                root.check("a hidden heading goes and a renamed one is renamed", true);
                root.page.flickable.contentY = 0;
            }
        },
        {
            until: () => root.sidebar().startsWith("[One]"),
            then: () => {
                // The sidebar scrolled by hand, its page's card out of view
                navList.contentY = 200;
                root.page.extra = 2;
            }
        },
        {
            until: () => root.texts() === "One|Three B|Four|Extra 0|Extra 1|Five|Advanced|>Inner" && root.sidebar().includes("|Extra 1|"),
            then: () => {
                root.check("headings that come later are put where they stand", true);
                root.check("and the sidebar's list doesn't scroll back to the page's card for them", navList.contentY === 200, navList.contentY);
                const low = lowList.contentItem.children[0].children[lowState.currentPageIdx];
                const y = low.mapToItem(lowList, 0, 0).y;
                root.check("a list made with a page below the fold shows that page", lowList.contentY > 0 && y >= 0 && y + low.card.height <= lowList.height, y);
                state.layoutMode = "rail";
                navList.mode = "rail";
            }
        },
        {
            until: () => root.button() && !root.sidebarOutline(),
            then: () => {
                root.check("a narrow window: a button on the page instead of the sidebar's list", true);
                root.button().clicked();
                const menu = root.button().menu;
                root.check("its menu has the sections, on the current one", menu.items.map(i => i.text).join("|") === "One|Three B|Four|Extra 0|Extra 1|Five|Advanced|Inner" && menu.expanded && menu.active === menu.items[root.page.outlineIndex]);
                menu.items[2].clicked();
                root.check("and goes to the one picked", root.page.outlineIndex === 2);
                menu.expanded = false;
                state.layoutMode = "full";
                navList.mode = "full";
            }
        },
        {
            until: () => !root.button() && root.sidebar().includes("[Four]"),
            then: () => {
                root.check("wide again: the sidebar's list", true);
                root.page.few = true;
            }
        },
        {
            until: () => root.page.outline.length === 2 && !root.sidebarOutline(),
            then: () => {
                root.check("two headings: no outline", !root.page.outlineShown);
                root.page.few = false;
                shortLoader.active = true;
            }
        },
        {
            until: () => shortLoader.item.outline.length === 3,
            then: () => {
                root.check("a page that fits its view: none", !shortLoader.item.outlineShown && state.activePage === shortLoader.item);
                pageLoader.active = false;
            }
        },
        {
            until: () => !root.page,
            then: () => {
                root.check("another page that goes away doesn't take the one in front with it", state.activePage === shortLoader.item);
                shortLoader.active = false;
            }
        },
        {
            until: () => !shortLoader.item,
            then: () => root.check("the page in front gone: no outline is kept", state.activePage === null)
        }
    ]

    function button(): var {
        return root.find(root.page, i => i.icon === "toc" && i.visible);
    }

    Nexus.NexusState {
        id: state
    }

    Nexus.NexusState {
        id: lowState

        currentPageIdx: Nexus.PageRegistry.pages.length - 1
    }

    FloatingWindow {
        implicitWidth: 1200
        implicitHeight: 600

        Nav.NavLocations {
            id: navList

            width: 320
            height: 600
            nState: state
        }

        Nav.NavLocations {
            id: lowList

            width: 320
            height: 400
            nState: lowState
        }

        Loader {
            id: pageLoader

            x: 340
            width: 800
            height: 600
            active: true
            sourceComponent: PageBase {
                id: page

                property bool hideTwo
                property bool few
                property int extra
                property string threeText: "Three"

                title: "A page"
                nState: state

                RowGroup {
                    anchors.left: parent?.left
                    anchors.right: parent?.right

                    SectionHeader {
                        text: "One"
                    }
                    Tall {}
                    SectionHeader {
                        text: "Two"
                        visible: !page.hideTwo && !page.few
                    }
                    Tall {}
                    SectionHeader {
                        text: page.threeText
                        visible: !page.few
                    }
                    Tall {}
                    SectionHeader {
                        text: "Four"
                        visible: !page.few
                    }
                    Tall {}
                    Repeater {
                        model: page.few ? 0 : page.extra

                        SectionHeader {
                            required property int index

                            text: `Extra ${index}`
                        }
                    }
                    SectionHeader {
                        text: "Five"
                        visible: !page.few
                    }
                    Tall {}
                    AdvancedSection {
                        title: "Advanced"

                        SectionHeader {
                            text: "Inner"
                            visible: !page.few
                        }
                        Tall {}
                    }
                }
            }
        }

        Loader {
            id: shortLoader

            width: 800
            height: 600
            active: false
            sourceComponent: PageBase {
                title: "A short page"
                nState: state

                RowGroup {
                    SectionHeader {
                        text: "A"
                    }
                    SectionHeader {
                        text: "B"
                    }
                    SectionHeader {
                        text: "C"
                    }
                }
            }
        }
    }

    component Tall: Item {
        Layout.fillWidth: true
        implicitHeight: 420
    }

    Timer {
        running: true
        repeat: true
        interval: 50
        onTriggered: {
            const s = root.steps[root.step];
            root.ticks++;
            if (!s.until()) {
                if (root.ticks < 400)
                    return;
                root.check(`step ${root.step}: ${root.page ? root.texts() : "no page"}; sidebar ${root.sidebar()}`, false);
            } else {
                s.then();
                root.step++;
                root.ticks = 0;
                if (root.step < root.steps.length)
                    return;
            }
            running = false;
            console.log(`OUTLINE DONE fails=${root.fails}`);
            Qt.quit();
        }
    }

    Component.onCompleted: rules()
}

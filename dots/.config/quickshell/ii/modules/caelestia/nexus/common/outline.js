.pragma library
// caelestia4: the rules of a page's outline ("On this page"), without Qt, so that node can test them
// (tools/tests/nexus-outline). PageBase.qml collects the headings and measures them

// The headings to list, in the page's order. An entry is {item, text, depth, visible, path}: `path` is its place in the
// page's tree, the child's number at each step down from the content. That order is there before the first layout and
// doesn't change while a section slides open, which the headings' positions do
function order(entries) {
    return entries.filter(e => e.visible && (e.text || "").trim().length > 0).sort((a, b) => {
        const n = Math.min(a.path.length, b.path.length);
        for (let i = 0; i < n; i++)
            if (a.path[i] !== b.path[i])
                return a.path[i] - b.path[i];
        return a.path.length - b.path.length;
    });
}

// Whether two outlines are the same, so that an unchanged one doesn't make the list again
function same(a, b) {
    return a.length === b.length && a.every((e, i) => e.item === b[i].item && e.text === b[i].text && e.depth === b[i].depth);
}

// The section being read: the last one whose heading is above a line `inset` under the view's top. At the top it is the
// first and at the end the last, since neither may ever reach that line on its own. -1: no sections
function currentIndex(ys, contentY, viewHeight, contentHeight, inset) {
    if (ys.length === 0)
        return -1;
    if (contentY <= 0)
        return 0;
    if (contentY + viewHeight >= contentHeight - 1)
        return ys.length - 1;
    let at = 0;
    for (let i = 0; i < ys.length; i++)
        if (ys[i] <= contentY + inset)
            at = i;
    return at;
}

// A page with two headings, or one that fits its view, needs no outline
function worthShowing(count, contentHeight, viewHeight) {
    return count >= 3 && viewHeight > 0 && contentHeight > viewHeight * 1.2;
}

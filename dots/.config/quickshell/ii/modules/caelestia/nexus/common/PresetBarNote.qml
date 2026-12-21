import Caelestia.I18n
import qs.modules.caelestia.nexus.common
import qs.modules.end4pc as E4PC // caelestia4: keep (the note while a preset's end-4 bar is up)

// caelestia4: the note at the top of a page whose rows do nothing on screen while a preset's end-4 bar is up (the
// Taskbar pages, Look & feel's screen frame, Launcher, Sidebar, Utilities). The preset owns that bar (no editor on
// purpose: the next apply would overwrite any change), so the page says why its rows seem to do nothing rather than
// look broken. They apply again when the Caelestia bar comes back. Each page gives its own subtext.
// caelestiaHidden is the switch the Caelestia bar itself follows, the only End4PcState member the Caelestia side reads
// besides the edges (tools/tests/end4pc-switch), so the note never disagrees with what is drawn.
InfoRow {
    visible: E4PC.End4PcState.caelestiaHidden
    icon: "info"
    label: Tr.tr("The preset's end-4 bar is in use")
}

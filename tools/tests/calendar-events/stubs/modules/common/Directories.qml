pragma Singleton
import Quickshell

Singleton {
    readonly property string calendarPath: Quickshell.env("CE_FILE")
}

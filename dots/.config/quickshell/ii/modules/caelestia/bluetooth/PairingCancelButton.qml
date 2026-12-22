pragma ComponentBehavior: Bound

import QtQuick
import Caelestia.I18n
import qs.modules.caelestia.components.controls

TextButton {
    required property QtObject service
    required property QtObject device

    visible: !!device && service.localDevice === device
    text: Tr.tr("Cancel")
    type: TextButton.Tonal
    onClicked: service.cancelAttempt(device)
}

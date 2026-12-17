import QtQuick

Timer {
    required property bool panelOpen
    property bool done: false

    interval: 600
    running: !panelOpen

    // Clear an old timeout during opening so the surface can stay mapped on the next close.
    onPanelOpenChanged: if (panelOpen) done = false
    onTriggered: if (!panelOpen) done = true
}

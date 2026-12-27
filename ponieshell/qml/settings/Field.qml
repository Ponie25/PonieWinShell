import QtQuick

Rectangle {
    id: f
    property alias text: input.text
    readonly property bool editing: input.activeFocus
    signal keyPressed(var event)
    property string placeholder: ""
    signal accepted()
    height: 44
    radius: M3.sq ? 0 : (12)
    color: M3.mac ? M3.inset : M3.surfaceHigh
    border.width: input.activeFocus ? 2 : 1
    border.color: input.activeFocus ? M3.selection : M3.mac ? M3.hairline : M3.outlineVariant

    TextInput {
        id: input
        Keys.onPressed: event => f.keyPressed(event)
        onTextChanged: if (activeFocus) Sfx.play("type")
        anchors.fill: parent
        anchors.leftMargin: 14
        anchors.rightMargin: 14
        verticalAlignment: TextInput.AlignVCenter
        color: M3.ink
        font.family: Fonts.main
        font.pixelSize: 13
        clip: true
        selectByMouse: true
        onAccepted: f.accepted()
    }
    T {
        anchors.left: parent.left
        anchors.leftMargin: 14
        anchors.verticalCenter: parent.verticalCenter
        width: parent.width - 28
        elide: Text.ElideRight
        text: f.placeholder
        color: M3.inkDim
        font.pixelSize: 13
        visible: input.text.length === 0
    }
}

import QtQuick

// Keep only this section in sync. ConfigBridge watches atomic file replacements.
QtObject {
    id: view
    required property string name
    property string raw: SettingsBackend.section(name)
    readonly property var data: JSON.parse(raw)
    signal loaded()
    function text() { return raw }
    function set(key, value) { return SettingsBackend.save(name, key, JSON.stringify(value)) }
    Component.onCompleted: loaded()
    property Connections updates: Connections {
        target: SettingsBackend
        function onChanged(section) {
            if (section === view.name) {
                view.raw = SettingsBackend.section(section)
                view.loaded()
            }
        }
    }
}

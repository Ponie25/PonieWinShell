import QtQuick
import QtQuick.Shapes
import "ControlCenterLayout.js" as Layout

Column {
    id: overview
    required property var colors
    required property date now
    required property var stats
    spacing: Layout.glassGap

    component Card: Rectangle {
        radius: 26
        color: glass.painted ? "transparent" : overview.colors.surface
        ControlGlass { id: glass; colors: overview.colors }
    }
    component Label: Text {
        font.family: Fonts.main
        font.pixelSize: 13
        color: overview.colors.fg
        elide: Text.ElideRight
    }
    Card {
        width: parent.width; height: 88
        Column {
            x: 18; anchors.verticalCenter: parent.verticalCenter
            width: face.x - x - 8
            Label {
                width: parent.width
                text: overview.now.toLocaleTimeString(Qt.locale(), Locale.ShortFormat)
                font.family: Fonts.numbers; font.pixelSize: 33; font.weight: Font.Medium
                fontSizeMode: Text.HorizontalFit; minimumPixelSize: 20
            }
            Label {
                width: parent.width
                text: overview.now.toLocaleDateString(Tr.loc, "dddd, d MMMM")
                color: overview.colors.dim
                fontSizeMode: Text.HorizontalFit; minimumPixelSize: 11
            }
        }
        Rectangle {
            id: face
            anchors.right: parent.right; anchors.rightMargin: 16
            anchors.verticalCenter: parent.verticalCenter
            width: 58; height: width; radius: width / 2
            color: Look.macSurface
            Repeater {
                model: 12
                delegate: Item {
                    required property int index
                    anchors.fill: parent; rotation: index * 30
                    Rectangle {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 3; width: 1.5; height: index % 3 ? 3 : 5; radius: 1
                        color: index % 3 ? overview.colors.dim : overview.colors.fg
                    }
                }
            }
            component Hand: Rectangle {
                anchors.horizontalCenter: parent.horizontalCenter
                y: face.height / 2 - height
                transformOrigin: Item.Bottom; color: overview.colors.fg; radius: width / 2
            }
            Hand { width: 3; height: 14; rotation: overview.now.getHours() * 30 + overview.now.getMinutes() / 2 }
            Hand { width: 2; height: 20; rotation: overview.now.getMinutes() * 6 }
            Rectangle { anchors.centerIn: parent; width: 5; height: 5; radius: 2.5; color: overview.colors.primary }
        }
    }

    Card {
        id: month
        width: parent.width; height: 231
        property int offset: 0
        readonly property date first: new Date(overview.now.getFullYear(), overview.now.getMonth() + offset, 1)
        readonly property int lead: (first.getDay() + 6) % 7
        readonly property int days: new Date(first.getFullYear(), first.getMonth() + 1, 0).getDate()
        readonly property int rows: Math.ceil((lead + days) / 7)
        component MonthButton: GlassButton {
            width: 32; height: 32
            ink: overview.colors.fg; highlight: overview.colors.track
        }
        Label {
            anchors.left: parent.left; anchors.leftMargin: 18
            anchors.right: tools.left; anchors.rightMargin: 4
            anchors.verticalCenter: tools.verticalCenter
            text: month.first.toLocaleDateString(Tr.loc, "MMMM yyyy")
            font.pixelSize: 16; font.weight: Font.DemiBold
            fontSizeMode: Text.HorizontalFit; minimumPixelSize: 12
        }
        Row {
            id: tools
            anchors.right: parent.right; anchors.rightMargin: 10; y: 8
            MonthButton {
                symbol: "chevron_left"; fallback: "‹"; text: Tr.t("Previous month")
                onClicked: month.offset--
            }
            MonthButton {
                enabled: month.offset !== 0
                opacity: enabled ? 1 : 0.55
                symbol: "today"; fallback: "\uf073"; text: Tr.t("Today")
                onClicked: month.offset = 0
            }
            MonthButton {
                symbol: "chevron_right"; fallback: "›"; text: Tr.t("Next month")
                onClicked: month.offset++
            }
        }
        Grid {
            id: dates
            x: 12; y: 42; width: parent.width - 2 * x; columns: 7
            readonly property real cell: width / columns
            Repeater {
                model: Tr.week(true)
                delegate: Label {
                    required property string modelData
                    width: dates.cell; height: 21
                    horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                    text: modelData; color: overview.colors.dim; font.pixelSize: 11
                }
            }
            Repeater {
                model: month.lead + month.days
                delegate: Item {
                    required property int index
                    readonly property int day: index + 1 - month.lead
                    readonly property bool today: month.offset === 0 && day === overview.now.getDate()
                    width: dates.cell; height: 156 / month.rows
                    Rectangle {
                        visible: parent.today
                        anchors.centerIn: parent; width: 25; height: width; radius: width / 2
                        color: overview.colors.primary
                    }
                    Label {
                        anchors.centerIn: parent
                        text: parent.day > 0 ? parent.day : ""
                        color: parent.today ? overview.colors.inkPrimary : overview.colors.fg
                        font.family: Fonts.numbers; font.weight: parent.today ? Font.Bold : Font.Normal
                    }
                }
            }
        }
    }
    Row {
        spacing: overview.spacing
        Repeater {
            model: ["CPU", "RAM", "GPU"]
            delegate: Card {
                id: metric
                required property string modelData
                readonly property var value: overview.stats?.[modelData.toLowerCase()]
                width: (overview.width - 2 * overview.spacing) / 3; height: 86
                Shape {
                    y: 9; width: 48; height: 48; anchors.horizontalCenter: parent.horizontalCenter
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: "transparent"; strokeColor: overview.colors.track; strokeWidth: 4
                        PathAngleArc { centerX: 24; centerY: 24; radiusX: 22; radiusY: 22; sweepAngle: 360 }
                    }
                    ShapePath {
                        fillColor: "transparent"; strokeColor: overview.colors.primary; strokeWidth: 4; capStyle: ShapePath.RoundCap
                        PathAngleArc {
                            centerX: 24; centerY: 24; radiusX: 22; radiusY: 22
                            startAngle: -90; sweepAngle: 3.6 * Math.min(100, Math.max(0, metric.value ?? 0))
                        }
                    }
                    Label {
                        anchors.centerIn: parent
                        text: metric.value == null ? "—" : metric.value + "%"
                        font.family: Fonts.numbers; font.pixelSize: 12; font.weight: Font.DemiBold
                    }
                }
                Label {
                    anchors.horizontalCenter: parent.horizontalCenter; y: 61
                    text: metric.modelData; font.pixelSize: 12; font.weight: Font.Medium
                }
            }
        }
    }
}

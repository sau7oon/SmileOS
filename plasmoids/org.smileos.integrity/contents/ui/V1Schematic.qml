import QtQuick
import QtQuick.Effects

Item {
    id: schematic
    property var zones: ({})
    readonly property var zoneOrder: ["kernel", "storage", "services", "memory", "power", "core", "uplink", "optics"]

    implicitWidth: 240
    implicitHeight: 288

    // Base V1 technical blueprint (transparent outer canvas, opaque black plates)
    Image {
        id: baseImg
        anchors.fill: parent
        source: Qt.resolvedUrl("../assets/svg/v1_base.svg")
        fillMode: Image.PreserveAspectFit
        smooth: true
        asynchronous: true
        sourceSize.width: Math.max(240, Math.round(width * 2))
        sourceSize.height: Math.max(288, Math.round(height * 2))
    }

    // Dynamic zone damage overlays tinted via QtQuick.Effects.MultiEffect
    Repeater {
        model: schematic.zoneOrder
        delegate: Item {
            required property string modelData
            readonly property var info: (schematic.zones && schematic.zones[modelData]) ? schematic.zones[modelData] : ({})
            readonly property int sev: info.severity !== undefined ? Number(info.severity) : 0
            readonly property color tintCol: info.color ? info.color : "#FFFFFF"

            anchors.fill: parent
            visible: sev > 0

            Image {
                id: zoneSrc
                anchors.fill: parent
                source: Qt.resolvedUrl("../assets/svg/zones/" + modelData + ".svg")
                fillMode: Image.PreserveAspectFit
                smooth: true
                asynchronous: true
                visible: false
                sourceSize.width: Math.max(240, Math.round(width * 2))
                sourceSize.height: Math.max(288, Math.round(height * 2))
            }

            MultiEffect {
                anchors.fill: zoneSrc
                source: zoneSrc
                colorization: 1.0
                colorizationColor: tintCol
                brightness: 0.0
                opacity: sev >= 4 ? 1.0 : (sev >= 3 ? 0.90 : 0.78)
            }
        }
    }
}

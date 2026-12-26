import QtQuick
import QtQuick.Controls

Row {
    id: controls
    required property Window owner
    required property Theme theme
    spacing: 6

    Repeater {
        model: [
            { key: "minimize", label: "最小化", glyph: "minus" },
            { key: "close", label: "关闭窗口", glyph: "close" }
        ]

        delegate: ToolButton {
            id: button
            required property var modelData
            objectName: "window_" + modelData.key
            implicitWidth: 40
            implicitHeight: 38
            focusPolicy: Qt.StrongFocus
            hoverEnabled: true
            Accessible.name: modelData.label
            AppHint {
                theme: controls.theme
                active: parent.hovered || parent.visualFocus
                hoverDelay: 650
                text: modelData.label
            }
            Keys.onReturnPressed: button.click()
            Keys.onEnterPressed: button.click()

            contentItem: Icon {
                name: button.modelData.glyph
                color: button.modelData.key === "close" && (button.hovered || button.down)
                    ? "white" : controls.theme.ink
                Behavior on color {
                    enabled: controls.theme.animations
                    ColorAnimation { duration: 95 }
                }
                scale: controls.theme.animations && button.down ? 0.94 : 1
                Behavior on scale {
                    enabled: controls.theme.animations
                    NumberAnimation { duration: controls.theme.refined && !button.down ? 130 : 85; easing.type: Easing.OutCubic }
                }
            }
            background: Rectangle {
                radius: 10
                color: "transparent"
                border.width: button.visualFocus ? 2 : 0
                border.color: controls.theme.accent
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: parent.border.width
                    radius: parent.radius - parent.border.width
                    color: button.modelData.key === "close" ? (button.down ? "#ac2840" : "#ce364e")
                        : button.down ? controls.theme.wash : controls.theme.raised
                    opacity: button.hovered || button.down ? 1 : 0
                    Behavior on opacity {
                        enabled: controls.theme.animations
                        NumberAnimation { duration: controls.theme.refined && !button.down ? 115 : 75; easing.type: Easing.OutCubic }
                    }
                }
            }
            onClicked: {
                switch (modelData.key) {
                case "minimize":
                    controls.owner.showMinimized()
                    break
                case "close":
                    controls.owner.close()
                    break
                }
            }
        }
    }
}

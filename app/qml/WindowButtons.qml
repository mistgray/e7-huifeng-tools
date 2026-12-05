import QtQuick
import QtQuick.Controls

Row {
    id: controls
    required property Window owner
    required property Theme theme
    readonly property bool maximized: owner.visibility === Window.Maximized
    signal maximizeRequested
    spacing: 2

    Repeater {
        model: [
            { key: "minimize", label: "最小化", glyph: "minus" },
            { key: "maximize", label: controls.maximized ? "还原窗口" : "最大化",
              glyph: controls.maximized ? "restore" : "maximize" },
            { key: "close", label: "关闭窗口", glyph: "close" }
        ]

        delegate: ToolButton {
            id: button
            required property var modelData
            objectName: "window_" + modelData.key
            implicitWidth: 37
            implicitHeight: 38
            focusPolicy: Qt.StrongFocus
            hoverEnabled: true
            Accessible.name: modelData.label
            ToolTip.visible: hovered
            ToolTip.delay: 650
            ToolTip.text: modelData.label
            Keys.onReturnPressed: button.click()
            Keys.onEnterPressed: button.click()

            contentItem: Icon {
                name: button.modelData.glyph
                color: button.modelData.key === "close" && button.hovered
                    ? controls.theme.danger : controls.theme.ink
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
                    color: button.down ? controls.theme.wash
                        : button.modelData.key === "close" ? controls.theme.dangerWash : controls.theme.raised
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
                case "maximize":
                    controls.maximizeRequested()
                    break
                case "close":
                    controls.owner.close()
                    break
                }
            }
        }
    }
}

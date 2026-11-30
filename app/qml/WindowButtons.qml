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
            }
            background: Rectangle {
                radius: 7
                border.width: button.visualFocus ? 2 : 0
                border.color: controls.theme.accent
                color: button.modelData.key === "close" && button.hovered ? controls.theme.dangerWash
                    : button.down ? controls.theme.wash
                    : button.hovered ? controls.theme.raised : "transparent"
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

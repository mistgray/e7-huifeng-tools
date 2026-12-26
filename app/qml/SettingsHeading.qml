import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

RowLayout {
    id: heading
    spacing: 14
    required property Theme theme
    required property var guide
    signal resetRequested()
    objectName: "settingsHeading"
    UiText {
        theme: heading.theme
        text: "设置"
        font.pixelSize: heading.guide?.configuring ? 25 : 32
        font.weight: Font.Bold
    }
    UiText {
        theme: heading.theme
        visible: !!heading.guide?.configuring
        text: heading.guide?.settingsOrigin === "gear" ? "装备自动获取　/　配置引导" : "秘密商店　/　配置引导"
        color: theme.muted
    }
    Item { Layout.fillWidth: true }
    ActionButton {
        objectName: "restartOnboarding"
        theme: heading.theme
        text: heading.guide?.configuring ? "退出引导" : "查看使用引导"
        endGlyph: heading.guide?.configuring ? "" : "chevronDown"
        appearance: "link"
        visible: heading.guide?.available || false
        onClicked: {
            if (heading.guide.configuring) heading.guide.complete(heading.guide.settingsOrigin)
            else chapters.open()
        }
        Menu {
            id: chapters
            y: parent.height
            x: parent.width - width
            MenuItem { text: "首页"; onTriggered: heading.guide.replay("home") }
            MenuItem { text: "秘密商店"; onTriggered: heading.guide.replay("shop") }
            MenuItem { text: "装备评分"; onTriggered: heading.guide.replay("gear") }
            MenuItem { text: "刷取历史"; onTriggered: heading.guide.replay("history") }
            MenuSeparator {}
            MenuItem { text: "从头开始"; onTriggered: heading.guide.restart() }
            MenuSeparator {}
            MenuItem { text: "重置配置与引导…"; onTriggered: heading.resetRequested() }
        }
    }
}

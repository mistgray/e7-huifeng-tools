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
        id: guideButton
        objectName: "restartOnboarding"
        theme: heading.theme
        text: heading.guide?.configuring ? "退出引导" : "查看使用引导"
        endGlyph: heading.guide?.configuring ? "" : "chevronDown"
        appearance: "link"
        visible: heading.guide?.available || false
        onClicked: {
            if (heading.guide.configuring) heading.guide.complete(heading.guide.settingsOrigin)
            else chapters.toggle(guideButton, null)
        }
        HistoryRecordMenu {
            id: chapters
            objectName: "guideMenu"
            theme: heading.theme
            belowAnchor: true
            width: 174
            component Chapter: MenuItem {
                id: item
                implicitHeight: 36
                contentItem: UiText {
                    theme: heading.theme
                    text: item.text
                    verticalAlignment: Text.AlignVCenter
                }
                background: Rectangle {
                    radius: 6
                    color: item.highlighted ? heading.theme.raised : "transparent"
                }
            }
            Chapter { text: "首页"; onTriggered: heading.guide.replay("home") }
            Chapter { text: "秘密商店"; onTriggered: heading.guide.replay("shop") }
            Chapter { text: "装备评分"; onTriggered: heading.guide.replay("gear") }
            Chapter { text: "历史记录 · 刷取"; onTriggered: heading.guide.replay("history") }
            Chapter { objectName: "replayScoreHistory"; text: "历史记录 · 评分"; onTriggered: heading.guide.replay("scoreHistory") }
            MenuSeparator { contentItem: Rectangle { implicitHeight: 1; color: heading.theme.line } }
            Chapter { text: "从头开始"; onTriggered: heading.guide.restart() }
            Chapter { text: "重置配置与引导…"; onTriggered: heading.resetRequested() }
        }
    }
}

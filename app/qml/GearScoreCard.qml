import QtQuick
import QtQuick.Layouts

Rectangle {
    id: card
    required property Theme theme
    required property var scorer
    required property var record
    required property bool expanded
    readonly property bool wide: expanded && width >= 700
    readonly property var changes: record.comparison || ({})
    readonly property var previous: changes.baseline || ({})
    readonly property color orange: theme.dark ? "#ffb373" : "#a64d0e"
    implicitHeight: Math.max(expanded ? 342 : 306, content.implicitHeight + 40)
    color: theme.surface
    border.color: theme.line
    radius: 16

    function signed(value) {
        return value > 0 ? "+" + value : String(value)
    }

    GridLayout {
        id: content
        anchors.fill: parent
        anchors.margins: 20
        columns: card.wide ? 2 : 1
        rowSpacing: 4
        ColumnLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: 420
            Layout.leftMargin: card.wide ? 16 : 0
            spacing: card.expanded ? 13 : 3
            RowLayout {
                Layout.fillWidth: true
                UiText {
                    theme: card.theme
                    text: card.expanded ? "本次评分" : "上次评分"
                    font.pixelSize: 19
                    font.weight: Font.Bold
                }
                UiText {
                    theme: card.theme
                    visible: !card.expanded
                    text: card.record.displayTime || ""
                    font.pixelSize: 13
                    color: theme.muted
                    horizontalAlignment: Text.AlignRight
                    elide: Text.ElideMiddle
                    Layout.fillWidth: true
                }
            }
            RowLayout {
                visible: !!card.record.id
                spacing: 10
                UiText {
                    theme: card.theme
                    objectName: "gearTotalScore"
                    text: card.record.scoreText ? Number(card.record.scoreText).toLocaleString(Qt.locale("zh_CN"), "f", 0) + " 分"
                        : card.record.reading ? "正在识别分数…" : "分数待核对"
                    font.pixelSize: card.record.scoreText ? (card.expanded ? 54 : 33) : 21
                    font.weight: Font.Bold
                    color: card.record.scoreText ? card.orange : theme.muted
                }
                UiText {
                    theme: card.theme
                    visible: card.changes.totalChange != null
                    text: visible ? "较上次 " + card.signed(card.changes.totalChange) + " 分" : ""
                    color: card.changes.totalChange > 0 ? theme.success : theme.muted
                    font.weight: Font.DemiBold
                }
            }
            UiText {
                theme: card.theme
                visible: card.expanded
                text: (card.record.displayTime || "") + (card.record.itemCount != null
                    ? "　·　" + card.record.itemCount + " 件装备" : "")
                color: theme.muted
                Layout.fillWidth: true
                elide: Text.ElideMiddle
            }
            UiText {
                theme: card.theme
                visible: card.expanded && !!text
                text: card.scorer?.state.batchSummary || ""
                color: theme.muted
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            }
            UiText {
                theme: card.theme
                visible: !!text
                text: (card.changes.bestChange ? "提升最多　" + card.changes.bestLabels + " +" + card.changes.bestChange : "")
                    + (card.changes.openerChange != null ? (card.changes.bestChange ? "　 /　" : "")
                        + "一速 " + card.signed(card.changes.openerChange) : "")
                Layout.fillWidth: true
                wrapMode: Text.Wrap
            }
            RowLayout {
                visible: card.expanded
                spacing: 10
                ActionButton {
                    theme: card.theme
                    text: "复制战力代码"
                    appearance: "primary"
                    visible: !!card.record.code
                    onClicked: card.scorer.copyCode()
                }
                ActionButton {
                    theme: card.theme
                    text: "查看原图"
                    onClicked: card.scorer.openImage()
                }
            }
        }
        ColumnLayout {
            visible: !!card.record.id
            Layout.fillHeight: true
            Layout.fillWidth: true
            Layout.preferredWidth: 380
            ScoreRadar {
                animateEntry: true
                theme: card.theme
                axes: card.record.fields?.slice(1) || []
                referenceAxes: card.previous.fields?.slice(1) || []
                showKnownPoints: true
                Layout.fillWidth: true
                Layout.fillHeight: true
                Layout.preferredHeight: card.expanded ? 244 : 170
            }
            RowLayout {
                Layout.alignment: Qt.AlignHCenter
                visible: !!card.previous.id
                UiText { theme: card.theme; text: "━  本次"; color: theme.accent }
                UiText { theme: card.theme; text: "┄  上次"; color: theme.muted }
            }
        }
        ColumnLayout {
            visible: !card.record.id
            Layout.fillHeight: true
            Layout.alignment: Qt.AlignHCenter
            spacing: 10
            Item { Layout.fillHeight: true }
            Icon { name: "diamond"; color: card.theme.accent; scale: 2; Layout.alignment: Qt.AlignHCenter }
            UiText {
                theme: card.theme
                text: "还没有评分记录"
                font.weight: Font.DemiBold
                Layout.topMargin: 10
                Layout.alignment: Qt.AlignHCenter
            }
            UiText {
                theme: card.theme
                text: "完成首次评分后，这里会显示总分和六维图。"
                color: theme.muted
                font.pixelSize: 13
                Layout.alignment: Qt.AlignHCenter
            }
            Item { Layout.fillHeight: true }
        }
    }
}

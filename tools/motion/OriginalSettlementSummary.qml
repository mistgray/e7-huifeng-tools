import "../../app/qml"
import QtQuick
import QtQuick.Layouts

Rectangle {
    id: panel
    required property Theme theme
    required property var stats
    readonly property var evaluation: stats.evaluation || ({})
    readonly property var rating: evaluation.total
    readonly property bool rated: !!rating && rating.rated === true
    readonly property bool compact: width < 740
    readonly property int padding: compact ? 14 : 20
    property real scoreReveal: 1

    objectName: "settlementSummary"
    implicitHeight: content.implicitHeight + 2 * padding
    radius: 16
    color: theme.surface
    border.color: theme.line

    Component.onCompleted: {
        if (theme.refined && theme.animations) {
            scoreReveal = 0
            scoreArrival.start()
        }
    }

    SequentialAnimation {
        id: scoreArrival
        PauseAnimation { duration: panel.theme.expressive ? 100 : 40 }
        NumberAnimation {
            target: panel; property: "scoreReveal"; to: 1; duration: panel.theme.expressive ? 310 : 170
            easing.type: Easing.OutCubic
        }
    }

    ColumnLayout {
        id: content
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: panel.padding
        spacing: panel.compact ? 11 : 16

        RowLayout {
            Layout.fillWidth: true
            spacing: panel.compact ? 12 : 24

            ColumnLayout {
                Layout.fillWidth: true
                Layout.alignment: Qt.AlignVCenter
                spacing: panel.compact ? 10 : 14

                UiText {
                    theme: panel.theme
                    text: "本次获得"
                    font.pixelSize: 18
                    font.weight: Font.DemiBold
                    Accessible.role: Accessible.Heading
                }
                GridLayout {
                    Layout.fillWidth: true
                    columns: 2
                    uniformCellWidths: true
                    columnSpacing: panel.compact ? 8 : 18

                    Repeater {
                        model: [{ key: "bookmarks", icon: "bookmark", label: "誓约书签" },
                                { key: "medals", icon: "medal", label: "神秘奖牌" }]
                        delegate: ColumnLayout {
                            id: reward
                            required property var modelData
                            Layout.fillWidth: true
                            Layout.preferredWidth: 1
                            Layout.maximumWidth: Number.POSITIVE_INFINITY
                            spacing: 8

                            DrawMetric {
                                objectName: reward.modelData.key === "bookmarks" ? "settlementBookmarks" : "settlementMedals"
                                theme: panel.theme
                                currency: reward.modelData.icon
                                label: reward.modelData.label
                                amount: panel.stats[reward.modelData.key]
                                iconSize: panel.compact ? 29 : 40
                                numberSize: panel.compact ? 32 : 43
                                Layout.fillWidth: true
                            }
                            LuckBadge {
                                theme: panel.theme
                                rating: panel.evaluation[reward.modelData.key] || null
                                visible: panel.rated && !!rating
                            }
                        }
                    }
                }
            }

            LuckSpotlight {
                objectName: "settlementRatingPanel"
                theme: panel.theme
                rating: panel.rating
                compact: panel.compact
                revealProgress: panel.scoreReveal
                Layout.preferredWidth: panel.compact ? 187 : 260
                Layout.fillHeight: true
            }
        }

        Rectangle {
            Layout.fillWidth: true
            implicitHeight: 1
            color: panel.theme.line
        }

        Metrics {
            theme: panel.theme
            stats: panel.stats
            Layout.fillWidth: true
        }

        UiText {
            theme: panel.theme
            text: [
                panel.rated ? panel.rating.gate || "" : "",
                panel.stats.mode === "simulation" ? "按模拟刷取的结果计算。"
                    : panel.stats.evaluationRecalculated ? "此历史记录按当前规则补算。"
                    : "运势与相同刷数的理论结果比较。"
            ].filter(value => value).join(" · ")
            color: theme.muted
            font.pixelSize: 12
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
    }
}

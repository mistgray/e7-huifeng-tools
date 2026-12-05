import QtQuick
import QtQuick.Layouts

Rectangle {
    id: card
    required property Theme theme
    required property var evaluation
    property string title: "运势评价"
    property string note: ""
    readonly property var overall: evaluation && evaluation.total ? evaluation.total : ({})
    visible: !!evaluation && !!evaluation.total
    implicitHeight: content.implicitHeight + 32
    radius: 14
    color: theme.surface
    border.color: theme.line

    AccentGlow {
        anchors.fill: parent
        theme: card.theme
        tone: card.overall.rated ? card.overall.color : card.theme.accent
        strength: card.overall.rated ? .84 : 0
        cornerRadius: card.radius
        lightY: .07
    }

    ColumnLayout {
        id: content
        anchors.fill: parent
        anchors.margins: 16
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 10
            Icon {
                name: "sparkle"
                color: card.theme.glow && card.overall.rated
                    ? Qt.tint(card.theme.accent, Qt.alpha(card.overall.color, .58)) : card.theme.accent
            }
            UiText {
                theme: card.theme
                text: card.title
                font.pixelSize: 16
                font.weight: Font.DemiBold
                Layout.fillWidth: true
                Accessible.role: Accessible.Heading
            }
            LuckBadge {
                theme: card.theme
                rating: card.overall
                prominent: true
            }
        }

        RowLayout {
            visible: card.overall.rated === true
            Layout.fillWidth: true
            spacing: 12

            Repeater {
                model: [{ icon: "bookmark", text: "誓约书签", key: "bookmarks" },
                        { icon: "medal", text: "神秘奖牌", key: "medals" }]
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    spacing: 6
                    CurrencyIcon { name: modelData.icon }
                    UiText {
                        theme: card.theme
                        text: modelData.text
                        color: theme.muted
                        font.pixelSize: 13
                    }
                    LuckBadge {
                        theme: card.theme
                        rating: card.evaluation ? card.evaluation[modelData.key] : null
                    }
                }
            }
        }

        UiText {
            theme: card.theme
            text: [card.overall.gate || "", card.note].filter(value => value).join(" · ")
            visible: text.length > 0
            color: theme.muted
            font.pixelSize: 12
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
    }
}

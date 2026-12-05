import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: score
    required property Theme theme
    required property string title
    required property var rating
    required property string context
    property int scoreSize: 27
    readonly property bool rated: !!rating && rating.rated === true
    readonly property color scoreColor: rated ? Qt.tint(theme.ink, Qt.alpha(rating.color, 0.62)) : theme.muted

    Layout.maximumWidth: Number.POSITIVE_INFINITY
    spacing: 5

    UiText {
        theme: score.theme
        text: score.title
        font.pixelSize: 14
        font.weight: Font.DemiBold
        color: theme.muted
        Accessible.role: Accessible.Heading
    }
    Item {
        Layout.fillWidth: true
        implicitHeight: scoreLine.implicitHeight
        implicitWidth: scoreLine.implicitWidth

        AccentGlow {
            anchors.fill: parent
            theme: score.theme
            tone: score.rated ? score.rating.color : score.theme.muted
            strength: score.rated ? .75 : 0
            lightX: .04
            lightY: .5
            cornerRadius: 8
        }
        RowLayout {
            id: scoreLine
            anchors.fill: parent
            spacing: 10

            UiText {
                theme: score.theme
                text: score.rated ? score.rating.tier : "样本过少"
                font.pixelSize: score.scoreSize
                font.weight: Font.DemiBold
                color: score.scoreColor
            }
            UiText {
                theme: score.theme
                text: score.rated ? score.rating.percentile : ""
                visible: score.rated
                font.family: "Segoe UI"
                font.pixelSize: score.theme.glow ? score.scoreSize - 4 : score.scoreSize + 3
                font.weight: Font.DemiBold
                color: score.scoreColor
                Layout.alignment: Qt.AlignBaseline
            }
            Item { Layout.fillWidth: true }
        }
    }
    UiText {
        theme: score.theme
        text: [score.context, score.rating ? score.rating.gate : ""].filter(value => value).join(" · ")
        visible: text.length > 0
        color: theme.muted
        font.pixelSize: 13
        wrapMode: Text.Wrap
        Layout.fillWidth: true
    }
}

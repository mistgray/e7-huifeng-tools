import QtQuick
import QtQuick.Layouts

Item {
    id: score
    required property Theme theme
    required property var rating
    property bool compact: false
    property real revealProgress: 1
    readonly property bool rated: !!rating && rating.rated === true
    readonly property color tone: rated ? rating.color : theme.muted
    readonly property color ratingColor: rated ? Qt.tint(theme.ink, Qt.alpha(tone, 0.62)) : theme.muted
    property real bloom: 0

    implicitHeight: scoreContent.implicitHeight + (compact ? 24 : 32)

    function replayGlow() {
        bloomEffect.stop()
        bloom = 0
        if (visible && rated && theme.layeredGlow && theme.animations)
            bloomEffect.start()
    }

    Component.onCompleted: replayGlow()
    onVisibleChanged: replayGlow()
    onRatingChanged: Qt.callLater(replayGlow)
    Connections {
        target: score.theme
        function onVisualModeChanged() { score.replayGlow() }
        function onAnimationsChanged() { score.replayGlow() }
    }

    SequentialAnimation {
        id: bloomEffect
        PauseAnimation { duration: 120 }
        NumberAnimation { target: score; property: "bloom"; to: 1; duration: 200; easing.type: Easing.OutCubic }
        NumberAnimation { target: score; property: "bloom"; to: 0; duration: 480; easing.type: Easing.InOutCubic }
    }

    AccentGlow {
        objectName: "luckSpotlightGlow"
        anchors.fill: parent
        theme: score.theme
        tone: score.tone
        strength: score.rated ? 1.15 + .46 * score.bloom : 0
        lightX: .94
        lightY: .25
        contours: true
    }

    ColumnLayout {
        id: scoreContent
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.margins: score.compact ? 12 : 16
        spacing: 4
        opacity: .55 + .45 * score.revealProgress
        transform: Translate { y: (score.theme.expressive ? 10 : 5) * (1 - score.revealProgress) }

        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            Item { Layout.fillWidth: true }
            Icon {
                name: "sparkle"
                color: score.rated && score.theme.glow ? score.ratingColor : score.theme.accent
                scale: 1 + .12 * score.bloom
            }
            UiText {
                theme: score.theme
                text: "运势评价"
                color: theme.muted
                font.pixelSize: 13
                font.weight: Font.DemiBold
                Accessible.role: Accessible.Heading
            }
        }
        UiText {
            objectName: "settlementOverallRating"
            theme: score.theme
            text: score.rated ? score.rating.tier : "样本过少"
            color: score.ratingColor
            font.pixelSize: !score.rated || !score.theme.glow ? (score.compact ? 25 : 33)
                : score.theme.layeredGlow ? (score.compact ? 32 : 42) : (score.compact ? 28 : 36)
            font.weight: Font.DemiBold
            minimumPixelSize: 20
            fontSizeMode: score.theme.glow ? Text.HorizontalFit : Text.FixedSize
            horizontalAlignment: Text.AlignRight
            Layout.fillWidth: true
        }
        UiText {
            objectName: "settlementPercentile"
            theme: score.theme
            text: score.rated ? score.rating.percentile : score.rating ? score.rating.gate || "" : ""
            visible: text.length > 0
            color: score.rated ? score.ratingColor : theme.muted
            font.family: score.rated ? "Segoe UI" : "Microsoft YaHei UI"
            font.pixelSize: score.rated ? (score.theme.glow ? 17 : 20) : 12
            horizontalAlignment: Text.AlignRight
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
    }
}

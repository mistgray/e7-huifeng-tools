import QtQuick
import QtQuick.Layouts

Rectangle {
    id: bubble
    required property Theme theme
    required property OnboardingFlow guide
    required property real viewportHeight
    property var entry: null
    readonly property string cue: entry ? entry.title : ""
    readonly property url illustration: entry?.image ? "../assets/onboarding/" + entry.image + ".png" : ""
    readonly property bool welcome: entry?.art === "welcome"
    readonly property bool gameSeen: !!entry?.gameSeen
    readonly property color tone: gameSeen ? theme.success : entry?.art === "setup" ? theme.logWarning : theme.accent
    property real reveal: 1
    property real entryOpacity: .76
    property real travelY: 7
    property real shakeX: 0
    readonly property real offsetY: (1 - reveal) * travelY
    signal illustrationRequested()
    objectName: "onboardingDialog"
    implicitWidth: 405
    implicitHeight: body.implicitHeight + 32
    radius: 16
    color: theme.surface
    border.color: Qt.tint(theme.line, Qt.alpha(tone, .43))
    opacity: entryOpacity + (1 - entryOpacity) * reveal
    transform: Translate {
        x: bubble.shakeX
        y: bubble.offsetY
    }

    CountdownTimer {
        id: advanceCountdown
        readonly property int waitSeconds: bubble.visible ? bubble.entry?.waitSeconds || 0 : 0
        onWaitSecondsChanged: {
            prepare(waitSeconds)
            begin()
        }
    }

    function showCue(continuing, downward) {
        entrance.stop()
        shake.stop()
        shakeX = 0
        entryOpacity = continuing ? .97 : .76
        travelY = downward ? -9 : 7
        reveal = theme.animations ? 0 : 1
        if (theme.animations)
            entrance.start()
    }

    function nudge() {
        if (theme.animations) {
            shake.restart()
        } else {
            primaryButton.forceActiveFocus(Qt.TabFocusReason)
        }
    }

    NumberAnimation {
        id: entrance
        target: bubble
        property: "reveal"
        to: 1
        duration: bubble.welcome ? 420 : 290
        easing.type: Easing.OutCubic
    }

    SequentialAnimation {
        id: shake
        NumberAnimation { target: bubble; property: "shakeX"; to: -5; duration: 45; easing.type: Easing.OutQuad }
        NumberAnimation { target: bubble; property: "shakeX"; to: 4; duration: 70; easing.type: Easing.InOutQuad }
        NumberAnimation { target: bubble; property: "shakeX"; to: -2; duration: 55; easing.type: Easing.InOutQuad }
        NumberAnimation { target: bubble; property: "shakeX"; to: 0; duration: 70; easing.type: Easing.OutQuad }
    }

    MouseArea {
        anchors.fill: parent
        hoverEnabled: true
        onWheel: wheel => { wheel.accepted = true }
    }
    HoverHandler { blocking: true }
    AccentGlow {
        anchors.fill: parent
        theme: bubble.theme
        tone: bubble.tone
        strength: (bubble.welcome ? 1.24 : .68) + (1 - bubble.reveal) * .25
        lightX: .08
        lightY: .26
        cornerRadius: bubble.radius
    }

    ColumnLayout {
        id: body
        anchors.fill: parent
        anchors.margins: 16
        spacing: 10

        RowLayout {
            Layout.fillWidth: true
            spacing: 9
            UiText {
                theme: bubble.theme
                text: bubble.entry ? "使用引导  " + bubble.entry.position + " / " + bubble.entry.total
                    + (bubble.entry.section ? "  ·  " + bubble.entry.section : "") : ""
                color: theme.muted
                font.pixelSize: 12
                Layout.fillWidth: true
            }
            ActionButton {
                objectName: "guidePause"
                theme: bubble.theme
                glyph: "close"
                appearance: "link"
                implicitHeight: 25
                Accessible.name: "跳过本章引导"
                onClicked: bubble.guide.complete(bubble.entry.chapter)
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 13
            Item {
                Layout.preferredWidth: bubble.welcome ? 81 : 59
                Layout.preferredHeight: Layout.preferredWidth
                Layout.alignment: Qt.AlignTop

                Rectangle {
                    anchors.centerIn: parent
                    width: parent.width * .92
                    height: width
                    radius: width * .38
                    rotation: -8
                    color: Qt.tint(bubble.theme.raised, Qt.alpha(bubble.tone, .15))
                    border.color: Qt.tint(bubble.theme.line, Qt.alpha(bubble.tone, .22))
                }
                Image {
                    anchors.centerIn: parent
                    width: parent.width
                    height: width
                    fillMode: Image.PreserveAspectFit
                    mipmap: true
                    source: bubble.entry ? "../assets/onboarding/" + bubble.entry.art + ".png" : ""
                    rotation: (1 - bubble.reveal) * -7
                    scale: .89 + .11 * bubble.reveal
                    Accessible.ignored: true
                }
            }

            ColumnLayout {
                Layout.fillWidth: true
                Layout.minimumWidth: 0
                spacing: 6
                UiText {
                    theme: bubble.theme
                    text: bubble.cue
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    font.pixelSize: bubble.welcome ? 21 : 18
                    font.weight: Font.DemiBold
                    Accessible.role: Accessible.Heading
                }
                UiText {
                    visible: bubble.gameSeen
                    theme: bubble.theme
                    text: "你已看过 MuMu 与游戏设置教程。"
                    color: theme.success
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                }
                UiText {
                    objectName: "guideDetail"
                    theme: bubble.theme
                    text: bubble.entry?.detail || ""
                    Layout.fillWidth: true
                    wrapMode: Text.Wrap
                    color: theme.muted
                    font.pixelSize: 13
                    lineHeight: 1.13
                }
                UiText {
                    objectName: "guideWarning"
                    theme: bubble.theme
                    text: bubble.entry?.warning || ""
                    visible: text.length > 0
                    color: bubble.gameSeen ? theme.muted : theme.danger
                    font.pixelSize: 13
                    font.weight: Font.DemiBold
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                }
            }
        }

        Row {
            visible: bubble.entry?.chapter === "gear" && bubble.entry?.action === "settings"
            spacing: 10
            Image { source: "../assets/onboarding/fribbels.png"; width: 28; height: 28; mipmap: true }
            UiText { theme: bubble.theme; text: "FribbelsE7Optimizer.exe"; anchors.verticalCenter: parent.verticalCenter }
        }
        ActionButton {
            id: screenshot
            objectName: "guideIllustration"
            theme: bubble.theme
            visible: bubble.illustration.toString().length > 0
            Layout.fillWidth: true
            Layout.preferredHeight: Math.max(88, Math.min(170, bubble.viewportHeight - 238))
            Accessible.name: "放大配置示意图"
            onClicked: bubble.illustrationRequested()
            contentItem: Item {
                Image {
                    anchors.fill: parent
                    source: bubble.illustration
                    sourceClipRect: bubble.entry?.image === "mumu-device-manager"
                        ? Qt.rect(0, 0, 860, 372) : Qt.rect(0, 0, 0, 0)
                    fillMode: Image.PreserveAspectFit
                    mipmap: true
                }
                Rectangle {
                    anchors.right: parent.right
                    anchors.bottom: parent.bottom
                    width: zoomLabel.implicitWidth + 14
                    height: 22
                    radius: 6
                    color: bubble.theme.surface
                    border.color: bubble.theme.line
                    UiText {
                        id: zoomLabel
                        anchors.centerIn: parent
                        theme: bubble.theme
                        text: "放大"
                        font.pixelSize: 11
                    }
                }
            }
        }

        Flow {
            Layout.fillWidth: true
            visible: bubble.entry ? bubble.entry.features.length > 0 : false
            spacing: 6
            Repeater {
                model: bubble.entry ? bubble.entry.features : []
                Rectangle {
                    required property string modelData
                    width: feature.implicitWidth + 16
                    height: 23
                    radius: 7
                    color: bubble.theme.wash
                    UiText {
                        id: feature
                        anchors.centerIn: parent
                        theme: bubble.theme
                        text: parent.modelData
                        color: theme.accent
                        font.pixelSize: 12
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            spacing: 6
            ActionButton {
                objectName: "guidePrevious"
                theme: bubble.theme
                visible: !!bubble.entry?.previous
                appearance: "link"
                background: null
                glyph: "back"
                text: "上一步"
                implicitHeight: 32
                onClicked: bubble.guide.act(bubble.entry.previous, bubble.entry.chapter)
            }
            ActionButton {
                id: primaryButton
                objectName: "guidePrimary"
                theme: bubble.theme
                appearance: bubble.gameSeen ? "link" : "primary"
                implicitHeight: 32
                enabled: advanceCountdown.secondsRemaining === 0
                text: (bubble.entry?.primary || "") + (advanceCountdown.secondsRemaining > 0
                    ? "（" + advanceCountdown.secondsRemaining + " 秒）" : "")
                onClicked: bubble.guide.act(bubble.entry.action, bubble.entry.chapter)
            }
            ActionButton {
                objectName: "guideSkipGame"
                visible: !!bubble.entry?.skipGame
                enabled: advanceCountdown.secondsRemaining === 0
                theme: bubble.theme
                appearance: bubble.gameSeen ? "primary" : "link"
                endGlyph: bubble.gameSeen ? "arrow" : ""
                implicitHeight: 32
                text: bubble.gameSeen ? "已设置，继续" : "之前已经设置好了"
                onClicked: bubble.guide.act(bubble.entry.chapter === "shop" ? "controls" : "auto", bubble.entry.chapter)
            }
            Item { Layout.fillWidth: true }
        }
    }
}

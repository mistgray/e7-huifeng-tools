import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: metric
    required property Theme theme
    required property string currency
    required property string label
    required property var amount
    property int refreshes: 0
    property real referenceRate: 0
    property bool animateGains: false
    property real displayProgress: 1
    property int iconSize: 30
    property int numberSize: 29
    readonly property string observedRate: refreshes > 0
        ? (100 * Number(amount) / refreshes).toLocaleString(Qt.locale("zh_CN"), "f", 2) + "%"
        : "—"
    property var previousAmount
    property real rewardAccent: 0
    property real ripple: 1
    readonly property color rewardColor: currency === "medal" ? theme.logMedal : theme.logBookmark

    Layout.maximumWidth: Number.POSITIVE_INFINITY
    spacing: 4

    onAmountChanged: {
        if (animateGains && theme.animations && previousAmount !== undefined && amount > previousAmount && !gain.running) {
            gain.start()
            wave.start()
        }
        previousAmount = amount
    }
    onAnimateGainsChanged: {
        if (!animateGains) {
            wave.stop()
            ripple = 1
            gain.stop()
            number.scale = 1
            rewardAccent = 0
        }
    }
    Component.onCompleted: previousAmount = amount

    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        CurrencyIcon {
            name: metric.currency; size: metric.iconSize
            scale: 1 + .09 * metric.rewardAccent
            AccentGlow {
                anchors.centerIn: parent
                z: -1
                width: metric.iconSize * 1.72
                height: width
                theme: metric.theme
                tone: metric.rewardColor
                strength: metric.rewardAccent * 1.25
                cornerRadius: width / 2
                lightX: .5
                lightY: .5
            }
            Rectangle {
                anchors.centerIn: parent
                width: metric.iconSize * (0.75 + 1.63 * metric.ripple)
                height: width
                radius: width / 2
                color: "transparent"
                border.color: metric.rewardColor
                opacity: .78 * (1 - metric.ripple)
                visible: metric.theme.expressive
            }
        }
        ColumnLayout {
            Layout.fillWidth: true
            spacing: 0
            UiText {
                theme: metric.theme
                text: metric.label
                color: theme.muted
                font.pixelSize: 13
                font.weight: Font.DemiBold
            }
            RowLayout {
                spacing: 5
                UiText {
                    id: number
                    objectName: metric.objectName + "Amount"
                    theme: metric.theme
                    text: metric.amount === undefined ? "—"
                        : Number(metric.displayProgress < 1 ? Math.round(metric.amount * metric.displayProgress) : metric.amount).toLocaleString(Qt.locale("zh_CN"), "f",
                            Number.isInteger(metric.amount) ? 0 : 2)
                    transformOrigin: Item.BottomLeft
                    color: Qt.tint(theme.ink, Qt.alpha(metric.rewardColor, .68 * metric.rewardAccent))
                    font.family: "Segoe UI"
                    font.pixelSize: metric.numberSize
                    font.weight: Font.DemiBold
                }
                UiText {
                    theme: metric.theme
                    text: "抽"
                    visible: metric.amount !== undefined
                    color: theme.muted
                    font.pixelSize: 13
                    Layout.alignment: Qt.AlignBaseline
                }
            }
        }
    }
    UiText {
        objectName: metric.objectName + "Rate"
        theme: metric.theme
        visible: metric.referenceRate > 0
        text: "爆率 " + metric.observedRate + "  /  参考 "
              + Number((metric.referenceRate * 100).toFixed(4)) + "%"
        color: theme.muted
        font.pixelSize: 12
        wrapMode: Text.Wrap
        Layout.fillWidth: true
    }

    NumberAnimation {
        id: wave
        target: metric; property: "ripple"; from: 0; to: 1
        duration: 430; easing.type: Easing.OutQuad
    }
    SequentialAnimation {
        id: gain
        ParallelAnimation {
            NumberAnimation {
                target: number; property: "scale"; to: metric.theme.expressive ? 1.17 : metric.theme.refined ? 1.09 : 1.14
                duration: 105; easing.type: Easing.OutCubic
            }
            NumberAnimation {
                target: metric; property: "rewardAccent"; to: metric.theme.expressive ? 1 : 0
                duration: 105; easing.type: Easing.OutCubic
            }
        }
        ParallelAnimation {
            NumberAnimation { target: number; property: "scale"; to: 1; duration: 230; easing.type: Easing.OutCubic }
            NumberAnimation {
                target: metric; property: "rewardAccent"; to: 0; duration: metric.theme.expressive ? 330 : 0
                easing.type: Easing.OutCubic
            }
        }
    }
}

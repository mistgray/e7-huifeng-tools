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
    property int iconSize: 30
    property int numberSize: 29
    readonly property string observedRate: refreshes > 0
        ? (100 * Number(amount) / refreshes).toLocaleString(Qt.locale("zh_CN"), "f", 2) + "%"
        : "—"
    property var previousAmount

    Layout.maximumWidth: Number.POSITIVE_INFINITY
    spacing: 4

    onAmountChanged: {
        if (animateGains && theme.animations && previousAmount !== undefined && amount > previousAmount)
            gain.restart()
        previousAmount = amount
    }
    onAnimateGainsChanged: {
        if (!animateGains) {
            gain.stop()
            number.scale = 1
        }
    }
    Component.onCompleted: previousAmount = amount

    RowLayout {
        Layout.fillWidth: true
        spacing: 8
        CurrencyIcon { name: metric.currency; size: metric.iconSize }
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
                        : Number(metric.amount).toLocaleString(Qt.locale("zh_CN"), "f",
                            Number.isInteger(metric.amount) ? 0 : 2)
                    transformOrigin: Item.BottomLeft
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
        text: "实际 " + metric.observedRate + "  /  参考 "
              + Number((metric.referenceRate * 100).toFixed(4)) + "%"
        color: theme.muted
        font.pixelSize: 12
        wrapMode: Text.Wrap
        Layout.fillWidth: true
    }

    SequentialAnimation {
        id: gain
        NumberAnimation { target: number; property: "scale"; to: 1.14; duration: 105; easing.type: Easing.OutCubic }
        NumberAnimation { target: number; property: "scale"; to: 1; duration: 230; easing.type: Easing.OutCubic }
    }
}

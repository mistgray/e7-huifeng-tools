import QtQuick
import QtQuick.Layouts

RowLayout {
    id: metrics
    required property Theme theme
    required property var stats
    spacing: metrics.width < 580 ? 10 : 20

    RowLayout {
        spacing: 5
        UiText {
            theme: metrics.theme
            text: "已刷新"
            color: theme.muted
            font.pixelSize: 13
        }
        UiText {
            objectName: "settlementRefreshes"
            theme: metrics.theme
            text: Number(metrics.stats.refreshes ?? 0).toLocaleString(Qt.locale("zh_CN"), "f", 0) + " 次"
            font.weight: Font.DemiBold
        }
    }
    Rectangle {
        implicitWidth: 1
        implicitHeight: 16
        color: metrics.theme.line
    }
    UiText {
        theme: metrics.theme
        text: "消耗"
        color: theme.muted
        font.pixelSize: 13
    }
    ShopCosts {
        theme: metrics.theme
        stats: metrics.stats
        Layout.fillWidth: true
        Layout.maximumWidth: 430
    }
    Item { Layout.fillWidth: true }
}

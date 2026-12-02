import QtQuick
import QtQuick.Layouts

RowLayout {
    id: costs
    required property Theme theme
    required property var stats
    property bool forecast: false
    property int iconSize: 20
    spacing: 8

    Repeater {
        model: [{ icon: "gem", key: "skystones", label: costs.forecast ? "天空石上限" : "天空石" },
                { icon: "gold", key: "gold", label: costs.forecast ? "预计金币" : "金币" }]
        delegate: RowLayout {
            id: cost
            required property var modelData
            Layout.fillWidth: true
            Layout.preferredWidth: 1
            spacing: 5
            CurrencyIcon { name: cost.modelData.icon; size: costs.iconSize }
            UiText {
                theme: costs.theme
                text: cost.modelData.label
                color: theme.muted
                font.pixelSize: 12
            }
            UiText {
                objectName: costs.forecast ? (cost.modelData.key === "skystones"
                    ? "estimatedSkystones" : "estimate_gold") : ""
                theme: costs.theme
                text: costs.stats[cost.modelData.key] === undefined ? "—"
                    : Number(costs.stats[cost.modelData.key]).toLocaleString(Qt.locale("zh_CN"), "f", 0)
                font.family: "Segoe UI"
                font.weight: Font.DemiBold
                font.pixelSize: 14
            }
            Item { Layout.fillWidth: true }
        }
    }
}

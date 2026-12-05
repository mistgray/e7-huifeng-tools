import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: panel
    required property Theme theme
    required property var toolbox
    readonly property var run: toolbox.run
    readonly property bool active: toolbox.phase === "running"
    readonly property bool motion: panel.visible && active && theme.animations
    readonly property var dropRates: toolbox.dropRates
    readonly property int refreshes: run.refreshes || 0
    readonly property int target: run.target || 0
    readonly property real progress: target > 0 ? Math.min(1, refreshes / target) : 0
    signal historyRequested

    function focusFirst() { historyButton.forceActiveFocus(Qt.TabFocusReason) }

    spacing: 14

    GridLayout {
        Layout.fillWidth: true
        columns: panel.width >= 770 ? 2 : 1
        columnSpacing: 14
        rowSpacing: 14

        Rectangle {
            objectName: "shopRunProgress"
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 560
            implicitHeight: progressContent.implicitHeight + 46
            radius: 17
            border.color: panel.theme.titlebarLine
            gradient: Gradient {
                orientation: Gradient.Horizontal
                GradientStop { position: 0; color: panel.theme.heroStart }
                GradientStop { position: 1; color: panel.theme.heroEnd }
            }

            AccentGlow {
                anchors.fill: parent
                theme: panel.theme
                tone: panel.theme.accent
                strength: .85
                cornerRadius: parent.radius
                contours: true
            }

            ColumnLayout {
                id: progressContent
                anchors.fill: parent
                anchors.margins: 23
                spacing: 11

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 9
                    Item {
                        implicitWidth: 17
                        implicitHeight: 17
                        Rectangle {
                            id: ring
                            objectName: "runPulse"
                            anchors.centerIn: parent
                            width: 16
                            height: width
                            radius: width / 2
                            color: panel.theme.accent
                            opacity: 0
                        }
                        Rectangle {
                            anchors.centerIn: parent
                            width: 8
                            height: width
                            radius: width / 2
                            color: panel.active ? panel.theme.accent : panel.theme.muted
                        }
                        SequentialAnimation {
                            running: panel.motion
                            loops: Animation.Infinite
                            onStopped: { ring.opacity = 0; ring.scale = 1 }
                            ParallelAnimation {
                                NumberAnimation { target: ring; property: "scale"; from: 0.55; to: 1.12; duration: 1050; easing.type: Easing.OutCubic }
                                NumberAnimation { target: ring; property: "opacity"; from: 0.38; to: 0; duration: 1050 }
                            }
                            PauseAnimation { duration: 340 }
                        }
                    }
                    UiText {
                        theme: panel.theme
                        text: panel.active ? (panel.run.mode === "simulation" ? "模拟进行中" : "刷取进行中")
                            : "正在停止"
                        color: theme.accent
                        font.pixelSize: 14
                        font.weight: Font.DemiBold
                        Layout.fillWidth: true
                    }
                    ActionButton {
                        id: historyButton
                        objectName: "runHistoryButton"
                        theme: panel.theme
                        appearance: "link"
                        text: "刷取历史"
                        endGlyph: "arrow"
                        implicitHeight: 32
                        onClicked: panel.historyRequested()
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    spacing: 9
                    UiText {
                        theme: panel.theme
                        text: panel.refreshes.toLocaleString(Qt.locale("zh_CN"), "f", 0)
                        font.family: "Segoe UI"
                        font.pixelSize: panel.width >= 770 ? 54 : 45
                        font.weight: Font.DemiBold
                        color: theme.accent
                    }
                    UiText {
                        theme: panel.theme
                        text: "/ " + panel.target.toLocaleString(Qt.locale("zh_CN"), "f", 0) + " 刷"
                        color: theme.muted
                        font.pixelSize: 16
                        Layout.alignment: Qt.AlignBaseline
                        Layout.fillWidth: true
                    }
                    UiText {
                        theme: panel.theme
                        text: Math.floor(panel.progress * 100 + 0.0001) + "%"
                        color: theme.accent
                        font.family: "Segoe UI"
                        font.pixelSize: 23
                        font.weight: Font.DemiBold
                        Layout.alignment: Qt.AlignBaseline
                    }
                }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 9
                    radius: height / 2
                    color: panel.theme.surface
                    Accessible.role: Accessible.ProgressBar
                    Accessible.name: "已刷新 " + panel.refreshes + " 次，共 " + panel.target + " 次"
                    Rectangle {
                        objectName: "runProgressFill"
                        width: parent.width * panel.progress
                        height: parent.height
                        radius: parent.radius
                        color: panel.theme.accent
                        Behavior on width {
                            enabled: panel.motion
                            NumberAnimation { duration: panel.theme.expressive ? 330 : panel.theme.refined ? 175 : 210; easing.type: Easing.OutCubic }
                        }
                    }
                }
                UiText {
                    theme: panel.theme
                    text: panel.run.status || ""
                    color: theme.muted
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                    Layout.topMargin: 2
                }
                Item { Layout.fillHeight: true }
            }
        }

        Rectangle {
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.preferredWidth: 400
            implicitHeight: rewardsContent.implicitHeight + 38
            radius: 17
            color: panel.theme.surface
            border.color: panel.theme.line

            ColumnLayout {
                id: rewardsContent
                anchors.fill: parent
                anchors.margins: 19
                spacing: 12

                UiText {
                    theme: panel.theme
                    text: "本次获得"
                    font.pixelSize: 16
                    font.weight: Font.DemiBold
                    Accessible.role: Accessible.Heading
                }
                RowLayout {
                    Layout.fillWidth: true
                    spacing: 10
                    DrawMetric {
                        objectName: "liveBookmarks"
                        theme: panel.theme
                        currency: "bookmark"
                        label: "誓约书签"
                        amount: panel.run.bookmarks || 0
                        refreshes: panel.refreshes
                        referenceRate: panel.dropRates.bookmarks
                        animateGains: panel.motion
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                    }
                    DrawMetric {
                        objectName: "liveMedals"
                        theme: panel.theme
                        currency: "medal"
                        label: "神秘奖牌"
                        amount: panel.run.medals || 0
                        refreshes: panel.refreshes
                        referenceRate: panel.dropRates.medals
                        animateGains: panel.motion
                        Layout.fillWidth: true
                        Layout.preferredWidth: 1
                    }
                }
                Item { Layout.fillHeight: true }
                Rectangle {
                    Layout.fillWidth: true
                    implicitHeight: 1
                    color: panel.theme.line
                }
                ShopCosts {
                    theme: panel.theme
                    stats: panel.run
                    Layout.fillWidth: true
                }
            }
        }
    }

    LuckCard {
        objectName: "liveLuckCard"
        theme: panel.theme
        title: "当前运势"
        note: "按本次已确认的刷新和购买计算。"
        evaluation: panel.run.mode === "real" ? panel.run.evaluation : ({})
        Layout.fillWidth: true
    }
}

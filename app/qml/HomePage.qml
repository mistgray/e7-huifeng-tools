import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: page
    required property Theme theme
    required property var latest
    signal openTool(string destination)

    spacing: 22
    PageHeading {
        theme: page.theme
        title: "工具箱"
        summary: "《第七史诗》国服 · MuMu 模拟器"
        Layout.fillWidth: true
    }

    GridLayout {
        columns: width >= 712 ? 2 : 1
        columnSpacing: 16
        rowSpacing: 16
        Layout.fillWidth: true

        ColumnLayout {
            spacing: 14
            Layout.fillWidth: true
            Layout.horizontalStretchFactor: 3
            Layout.minimumWidth: 300

            Rectangle {
                id: hero
                Layout.fillWidth: true
                implicitHeight: Math.max(226, heroCopy.implicitHeight + 48)
                radius: 17
                border.color: page.theme.line
                clip: true
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: page.theme.heroStart }
                    GradientStop { position: 1; color: page.theme.heroEnd }
                }

                Item {
                    id: illustration
                    anchors.right: parent.right
                    anchors.rightMargin: 14
                    anchors.verticalCenter: parent.verticalCenter
                    width: 154
                    height: 152
                    visible: hero.width >= 404
                    Accessible.ignored: true

                    Rectangle {
                        width: 126
                        height: 44
                        anchors.centerIn: parent
                        radius: height / 2
                        rotation: -22
                        color: "transparent"
                        border.color: page.theme.accent
                        opacity: 0.28
                    }
                    Rectangle {
                        width: 62
                        height: 91
                        x: 71
                        y: 32
                        radius: 11
                        rotation: 17
                        color: page.theme.wash
                        border.color: page.theme.line
                    }
                    Rectangle {
                        width: 69
                        height: 96
                        x: 48
                        y: 27
                        radius: 11
                        rotation: -14
                        color: page.theme.surface
                        border.color: page.theme.line

                        Icon {
                            name: "bookmark"
                            color: page.theme.accent
                            width: 27
                            height: 27
                            x: 13
                            y: 16
                        }
                        Rectangle {
                            x: 15
                            y: 61
                            width: 30
                            height: 3
                            radius: 2
                            color: page.theme.accent
                            opacity: 0.42
                        }
                        Rectangle {
                            x: 15
                            y: 71
                            width: 19
                            height: 3
                            radius: 2
                            color: page.theme.accent
                            opacity: 0.27
                        }
                    }
                    Icon {
                        x: 117
                        y: 18
                        width: 21
                        height: 21
                        name: "sparkle"
                        color: page.theme.accent
                    }
                }

                ColumnLayout {
                    id: heroCopy
                    anchors.left: parent.left
                    anchors.leftMargin: 23
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - 46 - (illustration.visible ? 147 : 0)
                    spacing: 7

                    Rectangle {
                        implicitWidth: 38
                        implicitHeight: 38
                        radius: 10
                        color: page.theme.surface
                        Icon {
                            anchors.centerIn: parent
                            name: "shop"
                            color: page.theme.accent
                        }
                    }
                    UiText {
                        theme: page.theme
                        Layout.topMargin: 4
                        text: "秘密商店"
                        font.pixelSize: 27
                        font.weight: Font.Bold
                        Accessible.role: Accessible.Heading
                    }
                    UiText {
                        theme: page.theme
                        text: "自动刷新商店，购买誓约书签和神秘奖牌。"
                        color: theme.muted
                        wrapMode: Text.Wrap
                        Layout.fillWidth: true
                    }
                    ActionButton {
                        objectName: "homeShopButton"
                        theme: page.theme
                        Layout.topMargin: 9
                        appearance: "primary"
                        text: "设置刷取"
                        endGlyph: "arrow"
                        onClicked: page.openTool("shop")
                    }
                }
            }

            Rectangle {
                color: page.theme.line
                implicitHeight: 1
                Layout.fillWidth: true
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 10

                Rectangle {
                    implicitWidth: 39
                    implicitHeight: 39
                    radius: 10
                    color: page.theme.wash
                    Icon {
                        anchors.centerIn: parent
                        name: "diamond"
                        color: page.theme.accent
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    spacing: 2
                    UiText {
                        theme: page.theme
                        text: "装备评分"
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                    }
                    UiText {
                        theme: page.theme
                        text: "用装备导出文件查看百里评分。"
                        color: theme.muted
                        wrapMode: Text.Wrap
                        Layout.fillWidth: true
                    }
                }
                ActionButton {
                    theme: page.theme
                    text: "打开评分"
                    onClicked: page.openTool("gear")
                }
            }
        }

        Rectangle {
            objectName: "latestRunCard"
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.horizontalStretchFactor: 2
            Layout.minimumWidth: 230
            implicitHeight: latestContent.implicitHeight + 36
            radius: 15
            color: page.theme.surface
            border.color: page.theme.line

            ColumnLayout {
                id: latestContent
                anchors.fill: parent
                anchors.margins: 18
                spacing: 8

                RowLayout {
                    spacing: 8
                    Rectangle {
                        implicitWidth: 31
                        implicitHeight: 31
                        radius: 8
                        color: page.theme.wash
                        Icon {
                            anchors.centerIn: parent
                            name: "history"
                            color: page.theme.accent
                        }
                    }
                    UiText {
                        theme: page.theme
                        text: "最近一次刷取"
                        font.pixelSize: 16
                        font.weight: Font.DemiBold
                        Accessible.role: Accessible.Heading
                    }
                }
                UiText {
                    theme: page.theme
                    text: page.latest.time + " · " + page.latest.status + (page.latest.sample ? " · 示例" : "")
                    color: theme.muted
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                    Layout.bottomMargin: 3
                }
                Repeater {
                    model: [
                        { label: "刷新次数", value: page.latest.refreshes },
                        { label: "誓约书签", value: page.latest.bookmarks },
                        { label: "神秘奖牌", value: page.latest.medals }
                    ]
                    delegate: ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 5
                        RowLayout {
                            Layout.fillWidth: true
                            UiText {
                                theme: page.theme
                                text: modelData.label
                                color: theme.muted
                                Layout.fillWidth: true
                            }
                            UiText {
                                theme: page.theme
                                text: modelData.value
                                font.family: "Segoe UI"
                                font.pixelSize: 24
                                font.weight: Font.DemiBold
                            }
                        }
                        Rectangle {
                            color: page.theme.line
                            implicitHeight: 1
                            Layout.fillWidth: true
                        }
                    }
                }
                Item { Layout.fillHeight: true }
                ActionButton {
                    objectName: "homeHistoryButton"
                    theme: page.theme
                    appearance: "link"
                    text: "查看刷取历史"
                    endGlyph: "arrow"
                    onClicked: page.openTool("history")
                }
            }
        }
    }
}

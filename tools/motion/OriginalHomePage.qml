import "../../app/qml"
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts

ColumnLayout {
    id: page
    required property Theme theme
    required property var latest
    readonly property bool hasRecord: typeof latest.time === "string"
    readonly property var latestRating: latest.evaluation ? latest.evaluation.total : null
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

            AbstractButton {
                id: hero
                objectName: "homeShopButton"
                property real highlight: down ? 1 : hovered ? 0.55 : 0
                text: "秘密商店"
                Layout.fillWidth: true
                implicitHeight: Math.max(226, heroCopy.implicitHeight + 48)
                padding: 0
                hoverEnabled: true
                focusPolicy: Qt.StrongFocus
                Accessible.role: Accessible.Button
                Accessible.description: "设置刷取"
                HoverHandler { cursorShape: Qt.PointingHandCursor }
                Keys.onReturnPressed: hero.click()
                Keys.onEnterPressed: hero.click()
                onClicked: page.openTool("shop")
                Behavior on highlight {
                    enabled: page.theme.animations
                    NumberAnimation { duration: hero.down ? 85 : page.theme.refined ? 145 : 85; easing.type: Easing.OutCubic }
                }

                contentItem: Rectangle {
                    objectName: "homeShopSurface"
                    radius: 17
                    border.width: hero.visualFocus ? 2 : 1
                    border.color: hero.visualFocus ? page.theme.accent
                        : Qt.tint(page.theme.line, Qt.alpha(page.theme.accent, 0.55 * hero.highlight))
                    clip: true
                    scale: page.theme.animations && hero.down ? (page.theme.refined ? 0.992 : 0.986) : 1
                    Behavior on scale {
                        enabled: page.theme.animations
                        NumberAnimation { duration: hero.down ? 75 : page.theme.expressive ? 175 : 100; easing.type: Easing.OutCubic }
                    }
                    gradient: Gradient {
                        orientation: Gradient.Horizontal
                        GradientStop {
                            position: 0
                            color: Qt.tint(page.theme.heroStart, Qt.alpha(page.theme.accent, 0.09 * hero.highlight))
                        }
                        GradientStop {
                            position: 1
                            color: Qt.tint(page.theme.heroEnd, Qt.alpha(page.theme.accent, 0.18 * hero.highlight))
                        }
                    }

                    AccentGlow {
                        anchors.fill: parent
                        theme: page.theme
                        tone: page.theme.accent
                        strength: .74 + .40 * hero.highlight
                        cornerRadius: parent.radius
                        lightX: .93
                        lightY: .09
                        contours: true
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
                        transform: Translate {
                            x: page.theme.expressive && page.theme.animations ? -9 * hero.highlight : 0
                            y: page.theme.expressive && page.theme.animations ? -5 * hero.highlight : 0
                        }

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
                        Rectangle {
                            objectName: "homeShopLaunch"
                            implicitWidth: shopCallToAction.implicitWidth + 26
                            implicitHeight: 42
                            Layout.topMargin: 9
                            radius: 12
                            color: Qt.tint(page.theme.accent, Qt.alpha(page.theme.accentPressed, 0.55 * hero.highlight))
                            Accessible.ignored: true

                            RowLayout {
                                id: shopCallToAction
                                anchors.centerIn: parent
                                spacing: 7
                                UiText {
                                    theme: page.theme
                                    text: "设置刷取"
                                    color: page.theme.accentInk
                                    font.weight: Font.DemiBold
                                }
                                Icon { name: "arrow"; color: page.theme.accentInk }
                            }
                        }
                    }
                }
            }

            ActionButton {
                id: gearShortcut
                objectName: "homeGearButton"
                theme: page.theme
                appearance: "row"
                text: "装备评分"
                Accessible.description: "打开装备评分"
                Layout.fillWidth: true
                onClicked: page.openTool("gear")

                contentItem: RowLayout {
                    spacing: 10
                    scale: gearShortcut.feedbackScale
                    transform: Translate { y: gearShortcut.feedbackOffset }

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
                            text: gearShortcut.text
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
                    Icon {
                        name: "arrow"
                        color: gearShortcut.hovering ? page.theme.accent : page.theme.muted
                    }
                }
            }
        }

        Rectangle {
            id: recentCard
            objectName: "latestRunCard"
            Layout.fillWidth: true
            Layout.fillHeight: true
            Layout.horizontalStretchFactor: 2
            Layout.minimumWidth: 230
            implicitHeight: latestContent.implicitHeight + 36
            radius: 15
            color: page.theme.surface
            border.color: page.theme.line

            AccentGlow {
                anchors.fill: parent
                theme: page.theme
                tone: page.latestRating && page.latestRating.rated ? page.latestRating.color : page.theme.accent
                strength: !page.theme.mixedVisuals && page.latestRating && page.latestRating.rated ? .78 : 0
                cornerRadius: recentCard.radius
                lightY: .2
            }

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
                    text: page.hasRecord ? page.latest.time + " · " + page.latest.status : "还没有刷取记录。"
                    color: theme.muted
                    font.pixelSize: 13
                    wrapMode: Text.Wrap
                    Layout.fillWidth: true
                    Layout.bottomMargin: 3
                }
                RowLayout {
                    objectName: "homeLatestLuck"
                    visible: !!page.latestRating
                    Layout.fillWidth: true
                    spacing: 8
                    UiText {
                        theme: page.theme
                        text: "综合运势"
                        color: theme.muted
                        font.pixelSize: 13
                        Layout.fillWidth: true
                    }
                    LuckBadge {
                        theme: page.theme
                        rating: page.latestRating
                        prominent: true
                        labelSize: 14
                    }
                }
                UiText {
                    theme: page.theme
                    text: page.latestRating ? page.latestRating.gate || "" : ""
                    visible: text.length > 0
                    color: theme.muted
                    font.pixelSize: 12
                    Layout.alignment: Qt.AlignRight
                }
                Repeater {
                    model: page.hasRecord ? [
                        { label: "刷新次数", value: page.latest.refreshes, icon: "", unit: "次" },
                        { label: "誓约书签", value: page.latest.bookmarks, icon: "bookmark", unit: "抽" },
                        { label: "神秘奖牌", value: page.latest.medals, icon: "medal", unit: "抽" }
                    ] : []
                    delegate: ColumnLayout {
                        required property var modelData
                        Layout.fillWidth: true
                        spacing: 5
                        RowLayout {
                            Layout.fillWidth: true
                            CurrencyIcon { name: modelData.icon; visible: name.length > 0 }
                            UiText {
                                theme: page.theme
                                text: modelData.label
                                color: theme.muted
                                Layout.fillWidth: true
                            }
                            UiText {
                                theme: page.theme
                                text: Number(modelData.value).toLocaleString(Qt.locale("zh_CN"), "f", 0)
                                font.family: "Segoe UI"
                                font.pixelSize: 24
                                font.weight: Font.DemiBold
                            }
                            UiText {
                                theme: page.theme
                                text: modelData.unit
                                font.pixelSize: 12
                                color: theme.muted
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

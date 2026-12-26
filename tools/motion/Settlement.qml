pragma ComponentBehavior: Bound
import QtQuick
import "../../app/qml" as T

Item {
    id: report
    required property var studio
    readonly property var t: studio.theme
    readonly property var record: studio.lastSimulation || studio.sample
    readonly property var total: record.evaluation.total
    readonly property bool ticket: studio.settlement === 2
    readonly property int level: t.luckAccent(total.tier)
    readonly property color hue: total.color
    readonly property color accent: Qt.tint(hue, Qt.alpha(t.dark ? "white" : "#301d20", t.dark ? .39 : .24))
    readonly property color paperInk: ticket ? "#ffffff" : t.ink
    readonly property real pulse: level === 2 ? .5 - .5 * Math.cos(phase * Math.PI * 2) : 0
    property real phase: 0
    property real progress: 1
    implicitHeight: 486

    function play() {
        entrance.stop()
        progress = 1
        if (studio.mode && studio.settlement) entrance.start()
    }
    Component.onCompleted: play()
    Connections { target: report.studio; function onBeatChanged() { report.play() } }
    NumberAnimation {
        id: entrance
        target: report; property: "progress"; from: 0; to: 1
        duration: (report.ticket ? 960 : 500) * report.studio.pace
    }
    NumberAnimation on phase {
        running: report.visible && report.level === 2 && report.studio.mode && report.studio.settlement
        loops: Animation.Infinite
        from: 0; to: 1; duration: 4100 * report.studio.pace
    }
    component Copy: T.UiText { theme: report.t }
    component Rule: Rectangle { height: 1; color: report.t.line }
    component Asset: Image {
        required property string file
        source: report.studio.assets + file + ".png"
        height: width; mipmap: true; fillMode: Image.PreserveAspectFit
    }
    component Star: T.Icon {
        name: "sparkle"
        color: report.accent
        height: width
        opacity: .55 + .43 * report.pulse
        scale: .82 + .28 * report.pulse
    }
    T.ActionButton { theme: t; glyph: "back"; text: "返回"; appearance: "link"; onClicked: studio.go(1) }
    Copy { x: 84; font.bold: true; font.pixelSize: 32; text: "刷取结算" }
    Row {
        anchors.right: parent.right; y: 12; spacing: 10
        Rectangle { width: 7; height: 7; radius: 4; color: t.success; y: 7 }
        Copy { color: t.success; text: record.status }
        Copy { color: t.muted; text: record.time }
    }
    OriginalSettlementSummary {
        visible: !studio.settlement; y: 74; width: parent.width; theme: t; stats: record
    }
    Rectangle {
        visible: studio.settlement !== 0
        y: 72; width: parent.width; height: 349
        radius: 22; color: t.surface; border.color: t.line

        // The stub shares its colour and perforation with the shop ticket.
        Rectangle {
            visible: ticket
            width: 322; height: parent.height; radius: 22; clip: true
            gradient: Gradient {
                GradientStop { position: 0; color: t.dark ? "#594392" : "#7253c4" }
                GradientStop { position: 1; color: t.dark ? "#31234e" : "#402c79" }
            }
            Repeater {
                model: 3
                Rectangle {
                    required property int index
                    width: 164 + index * 54; height: width; radius: width / 2
                    x: 306 - radius; y: 36 - radius
                    color: "transparent"; border.color: "#27ffffff"
                }
            }
            T.Icon { x: 239; y: 73; width: 40; height: 40; name: "bookmark"; color: "#8cffffff"; rotation: 16 }
        }
        Column {
            visible: ticket; x: 322; y: 15; spacing: 5
            Repeater { model: 32; Rectangle { width: 1; height: 5; color: t.muted; opacity: .35 } }
        }
        Repeater {
            model: ticket ? 2 : 0
            Rectangle {
                required property int index
                width: 22; height: 22; radius: 11; color: t.canvas
                x: 311; y: index ? 338 : -11
            }
        }

        Copy {
            x: 32; y: ticket ? 32 : 42
            font.pixelSize: 17; font.bold: true; color: paperInk
            text: "本次刷新"
        }
        Row {
            x: ticket ? 29 : 119; y: ticket ? 57 : 12; spacing: 10
            Copy {
                text: record.refreshes
                font.pixelSize: ticket ? 74 : 56; font.bold: true
                color: ticket ? "white" : t.accent
            }
            Copy { text: "次"; y: ticket ? 52 : 34; font.pixelSize: 20; color: paperInk }
        }
        Rule { x: 32; y: ticket ? 178 : 99; width: ticket ? 256 : 549; color: ticket ? "#50ffffff" : t.line }

        Repeater {
            model: 2
            Row {
                required property int index
                x: ticket ? 32 : (index ? 431 : 281)
                y: ticket ? 212 + 54 * index : 41
                spacing: 7
                Asset { file: index ? "gold" : "gem"; width: ticket ? 26 : 21 }
                Copy {
                    text: index ? "金币" : "天空石"; color: ticket ? "#e6dfff" : t.muted
                    width: ticket ? 68 : (index ? 29 : 43); y: ticket ? 2 : 0
                }
                Copy {
                    text: Number(index ? record.gold : record.skystones).toLocaleString(Qt.locale("zh_CN"), "f", 0)
                    font.pixelSize: ticket ? 19 : 15; font.bold: true
                    color: paperInk; width: ticket ? 146 : (index ? 89 : 55)
                    horizontalAlignment: Text.AlignRight
                }
            }
        }

        Item {
            x: ticket ? 362 : 623; y: ticket ? 0 : 4
            width: ticket ? 602 : 357; height: ticket ? 115 : 340
            T.AccentGlow {
                anchors.fill: parent; theme: t; tone: hue; strength: ticket ? .8 : 1.05
                cornerRadius: ticket ? 20 : 165; lightX: ticket ? .58 : .50; lightY: .50
                radiusScale: ticket ? .52 : .70
                opacity: .68 + .30 * report.pulse
            }
            Item {
                visible: !ticket
                anchors.centerIn: parent
                width: 288; height: 288
                readonly property real arrival: 1 - Math.pow(1 - Math.min(1, report.progress * 1.25), 3)
                opacity: arrival
                scale: .91 + .09 * arrival
                Item {
                    anchors.fill: parent
                    rotation: -12 * (1 - parent.arrival)
                    Repeater {
                        model: 2
                        Rectangle {
                            required property int index
                            anchors.centerIn: parent
                            width: 266 + index * 20; height: width; radius: width / 2
                            color: "transparent"; border.color: Qt.alpha(hue,index ? .19 : .41)
                        }
                    }
                    Repeater {
                        model: 24
                        Item {
                            required property int index
                            anchors.fill: parent; rotation: index * 15
                            Rectangle {
                                x: 143; y: 3; width: 2; height: index % 3 ? 4 : 9
                                color: Qt.alpha(report.accent, index % 3 ? .31 : .72)
                            }
                        }
                    }
                }
                Star { x: 126; y: 33; width: 36 }
                Star { x: 235; y: 33; width: 23 }
                Star { x: 28; y: 228; width: 17 }
                Rectangle { x: 138; y: 236; width: 12; height: 12; rotation: 45; color: accent }
            }
            Copy {
                x: ticket ? 0 : (parent.width - width)/2; y: ticket ? 47 : 86
                text: "本次运势"; font.pixelSize: 16; color: t.muted
            }
            Copy {
                id: tierName
                x: ticket ? 104 : (parent.width - width)/2; y: ticket ? 31 : 117
                font.bold: true; font.pixelSize: ticket ? 35 : 34
                text: total.rated ? total.tier : "样本过少"
                color: Qt.tint(accent, Qt.alpha(t.dark ? "white" : hue,.24 * report.pulse))
                opacity: studio.fraction((report.progress - .23) * 3)
                scale: .93 + .07 * opacity
            }
            Star { visible: ticket; x: tierName.x + tierName.width + 12; y: 29; width: 24 }
            Copy {
                x: ticket ? parent.width - width : (parent.width - width)/2
                y: ticket ? 40 : 178; font.pixelSize: !total.rated ? 14 : ticket ? 23 : 21
                text: total.rated ? total.percentile : "25 刷后评价"; font.bold: true; color: accent
            }
            Rectangle {
                visible: level > 0 && report.progress > .42 && report.progress < 1
                width: Math.min(48,tierName.width*.45); height: 3; radius: 2; color: report.accent
                x: tierName.x + (report.progress - .42) / .58 * (tierName.width - width)
                y: ticket ? 86 : 169
                opacity: Math.sin((report.progress-.42)/.58*Math.PI)
            }
        }

        Repeater {
            model: 2
            Item {
                required property int index
                readonly property int amount: index ? report.record.medals : report.record.bookmarks
                readonly property real fraction: 1 - Math.pow(1 - report.studio.fraction(report.progress * 1.7),3)
                x: ticket ? 362 : 32 + index * 290
                y: ticket ? 115 + index * 110 : 127
                width: ticket ? 602 : 252; height: ticket ? 110 : 200
                Rule { visible: ticket; width: parent.width }
                Asset { file: index ? "medal" : "bookmark"; width: ticket ? 48 : 57; y: ticket ? 31 : 43 }
                Copy {
                    x: ticket ? 65 : 4; y: ticket ? 24 : 0
                    text: index ? "神秘奖牌" : "誓约书签"; font.bold: true; font.pixelSize: 17
                }
                Row {
                    x: ticket ? 276 : 72; y: ticket ? 27 : 37; spacing: 7
                    Copy { text: Math.round(parent.parent.amount * parent.parent.fraction); font.pixelSize: ticket ? 38 : 46; font.bold: true }
                    Copy { text: "抽"; y: ticket ? 22 : 28; color: t.muted; font.pixelSize: 17 }
                }
                Copy {
                    x: ticket ? 65 : 4; y: ticket ? 61 : 116; color: t.muted; font.pixelSize: 13
                    text: "爆率 " + (100 * parent.amount / record.refreshes).toFixed(2) + "%    /    参考 " + (index ? 1 : 4) + "%"
                }
                Medallion {
                    visible: report.total.rated; studio: report.studio; rating: report.record.evaluation[index ? "medals" : "bookmarks"]
                    x: ticket ? parent.width-width : 2; y: ticket ? 37 : 155
                }
            }
        }
    }
    Row {
        y: 444; spacing: 12
        T.ActionButton { theme: t; text: "重播结算"; appearance: "primary"; onClicked: studio.go(6) }
        T.ActionButton { theme: t; text: "模拟掉落"; onClicked: studio.go(5) }
        Copy { y: 10; color: t.muted; text: studio.lastSimulation ? "本次模拟结果 · 不写入历史" : "上方可切换运势样本。" }
    }
}

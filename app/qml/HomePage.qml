pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Shapes

Item {
    id: dash
    required property Theme theme
    required property var latest
    signal openTool(string destination)
    readonly property var t: theme
    readonly property var last: latest
    readonly property bool hasRecord: !!last.time
    readonly property bool pair: width >= 830
    readonly property bool wide: width >= 925
    property real arrivalProgress: 1
    implicitHeight: pair ? 476 : 665

    function stage(step) {
        const p = Math.max(0, Math.min(1, (arrivalProgress - step * .1) / .7))
        return 1 - Math.pow(1 - p, 3)
    }
    component Copy: UiText { theme: dash.t }
    component Card: AbstractButton {
        required property int step
        readonly property real arrival: dash.stage(step)
        opacity: arrival
        transform: Translate { y: 14 * (1 - arrival) }
        hoverEnabled: true
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        scale: down ? .985 : hovered ? 1.008 : 1
        Behavior on scale { enabled: dash.theme.animations; NumberAnimation { duration: 145; easing.type: Easing.OutCubic } }
    }
    Copy { text: "工具箱"; font.pixelSize: 34; font.bold: true }
    Copy { x: 124; y: 19; text: "国服《第七史诗》"; color: t.muted }
    ActionButton {
        anchors.right: parent.right
        theme: t; appearance: "link"; text: "设备设置"; glyph: "settings"
        onClicked: dash.openTool("settings")
    }
    Repeater {
        model: 2
        Card {
            id: tool
            required property int index
            readonly property bool shop: index === 0
            readonly property bool compact: !dash.pair
            readonly property bool purple: dash.pair && shop
            readonly property color ink: purple ? "white" : dash.t.ink
            readonly property color detail: purple ? "#eee8ff" : dash.t.muted
            objectName: shop ? "homeShopButton" : "homeGearButton"
            step: index+1
            x: dash.pair ? index*(width + 20) : 0
            y: dash.pair ? 72 : 72 + 199 * index
            width: dash.pair ? (dash.width - 20)/2 : dash.width
            height: dash.pair ? 236 : 181
            text: shop ? "秘密商店" : "装备评分"
            onClicked: dash.openTool(shop ? "shop" : "gear")
            background: Rectangle {
                radius: 20; clip: true
                border.color: tool.hovered || tool.visualFocus ? dash.t.accent : tool.purple ? "transparent" : dash.t.line
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: tool.purple ? (dash.t.dark?"#382762":"#513490") : tool.shop ? dash.t.heroStart : dash.t.surface }
                    GradientStop { position: 1; color: tool.purple ? (dash.t.dark?"#61459f":"#7859d2") : tool.shop ? dash.t.heroEnd : dash.t.raised }
                }
                Shape {
                    visible: true
                    width: 128; height: 128
                    anchors.right: parent.right; anchors.rightMargin: dash.wide ? 35 : 14
                    anchors.verticalCenter: parent.verticalCenter
                    preferredRendererType: Shape.CurveRenderer
                    rotation: tool.shop ? -10 : 0
                    scale: (dash.wide ? 1 : .79) * (tool.hovered ? 1.045 : 1)
                    opacity: (tool.shop ? .52 : .42) + (tool.hovered ? .16 : 0)
                    Behavior on scale { enabled: dash.theme.animations; NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on opacity { enabled: dash.theme.animations; NumberAnimation { duration: 180 } }
                    ShapePath {
                        strokeColor: tool.shop ? "white" : dash.t.accent
                        strokeWidth: 3
                        joinStyle: ShapePath.RoundJoin
                        capStyle: ShapePath.RoundCap
                        fillColor: Qt.alpha(strokeColor,.10)
                        PathSvg {
                            path: tool.shop
                                ? "M31 112 V26 Q31 16 41 16 H87 Q97 16 97 26 V112 L64 90 Z M48 36 H80"
                                : "M10 51 L35 24 H93 L118 51 L64 108 Z M10 51 H118 M35 24 L46 51 L64 108 L82 51 L93 24 M46 51 L64 24 L82 51"
                        }
                    }
                }
            }
            Icon {
                x: 28; y: tool.compact ? 35 : 28
                width: 24; height: 24; color: tool.purple ? "white" : dash.t.accent
                name: tool.shop ? "shop" : "diamond"
            }
            Copy {
                x: tool.compact ? 62 : 28; y: tool.compact ? 29 : 66
                text: tool.text; font.bold: true; font.pixelSize: tool.compact ? 24 : 29; color: tool.ink
            }
            Copy {
                x: 28; y: tool.compact ? 78 : 116; color: tool.detail
                text: tool.shop ? "自动刷新，购买誓约书签和神秘奖牌" : "一键获取装备，查看百里评分"
            }
            Rectangle {
                x: 28; y: parent.height - (tool.compact ? 60 : 70); visible: true
                width: 123; height: 42; radius: 12
                color: tool.purple ? "#ffffff" : tool.shop ? dash.t.accent : dash.t.wash
                Row {
                    anchors.centerIn: parent; spacing: 9
                    Copy { id:cta; text: tool.shop ? "设置刷取" : "获取评分";font.bold:true
                        color:tool.purple?"#513490":tool.shop?dash.t.accentInk:dash.t.accent }
                    Icon { name:"arrow";color:cta.color;anchors.verticalCenter:parent.verticalCenter }
                }
            }
        }
    }
    Card {
        id: recent
        step: 3
        objectName: "homeHistoryButton"
        text: "最近一次刷取"
        x: 0; y: pair ? 326 : 470
        width: dash.width; height: pair ? 150 : 195
        onClicked: dash.openTool("history")
        background: Rectangle {
            objectName: "latestRunCard"; radius: 20; color: t.surface; border.color: recent.hovered || recent.visualFocus ? t.accent : t.line
        }
        Icon {x:26;y:30;name:"history";color:t.accent;width:21;height:21}
        Copy {x:56;y:25;text:recent.text;font.bold:true;font.pixelSize:19}
        Copy {x:26;y:pair?64:56;text:hasRecord ? last.time+"  ·  "+last.status : "还没有刷取记录。";color:t.muted}
        LuckBadge {
            objectName: "homeLatestLuck"
            visible: dash.hasRecord && !!rating
            x: pair ? 26 : 220; y: pair ? 94 : 32
            theme: dash.theme; rating: dash.last.evaluation?.total || null
            prominent: true; labelSize: 14
        }
        Rectangle {
            visible: pair; x: 277; y: 26; width: 1; height: 98; color: t.line
        }
        Repeater {
            model: 3
            Item {
                required property int index
                x: pair ? 313+index*(recent.width-435)/3 : 26+index*(recent.width-40)/3
                y: pair ? 39 : 99
                width: (recent.width-(pair?435:40))/3 - 10; height: 86
                Image {
                    visible:index>0
                    source:index===0?"":"../assets/"+(index===1?"bookmark.png":"medal.png")
                    width:25;height:25;y:0;mipmap:true
                }
                Copy {x:index===0?0:31;y:2;color:t.muted;text:["刷新次数","誓约书签","神秘奖牌"][index]}
                Row {
                    y:30;spacing:6
                    Copy {font.pixelSize:pair?30:24;font.bold:true;text:dash.hasRecord ? [last.refreshes,last.bookmarks,last.medals][index] : "—"; width:Math.min(implicitWidth,parent.parent.width-26);fontSizeMode:Text.HorizontalFit;minimumPixelSize:14}
                    Copy {y:pair?14:10;text:index===0?"次":"抽";color:t.muted}
                }
            }
        }
        Row {
            x:recent.width-115;y:pair?64:32;spacing:6
            Copy {text:"查看历史";color:t.accent;font.bold:true}
            Icon {name:"arrow";color:t.accent;anchors.verticalCenter:parent.verticalCenter}
        }
    }
}

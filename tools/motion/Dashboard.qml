pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Shapes
import "../../app/qml" as T

Item {
    id: dash
    required property var studio
    readonly property var t: studio.theme
    readonly property bool pair: studio.homeStyle === 2
    readonly property var last: studio.sample
    implicitHeight: 480
    component Copy: T.UiText { theme: dash.t }
    component Card: AbstractButton {
        required property int step
        readonly property real arrival: dash.studio.stage(step)
        opacity: arrival
        transform: Translate { y: 14 * (1 - arrival) }
        hoverEnabled: true
        HoverHandler { cursorShape: Qt.PointingHandCursor }
        scale: down ? .985 : hovered ? 1.008 : 1
        Behavior on scale { NumberAnimation { duration: 145; easing.type: Easing.OutCubic } }
    }
    Copy { text: "工具箱"; font.pixelSize: 34; font.bold: true }
    Copy { x: 124; y: 19; text: "国服《第七史诗》"; color: t.muted }
    T.ActionButton {
        anchors.right: parent.right
        theme: t; appearance: "link"; text: "设备设置"; glyph: "settings"
        onClicked: studio.go(4)
    }
    Repeater {
        model: 2
        Card {
            id: tool
            required property int index
            readonly property bool shop: index === 0
            readonly property bool compact: !dash.pair && !shop
            readonly property bool purple: dash.pair && shop
            readonly property color ink: purple ? "white" : dash.t.ink
            readonly property color detail: purple ? "#eee8ff" : dash.t.muted
            objectName: shop ? "homeShopButton" : "homeGearButton"
            step: index+1
            x: dash.pair ? index*512 : 0
            y: dash.pair || shop ? 72 : 344
            width: dash.pair ? 492 : 586
            height: dash.pair ? 236 : shop ? 254 : 132
            text: shop ? "秘密商店" : "装备评分"
            onClicked: dash.studio.go(index+1,true)
            background: Rectangle {
                radius: 20; clip: true
                border.color: tool.hovered || tool.visualFocus ? dash.t.accent : tool.purple ? "transparent" : dash.t.line
                gradient: Gradient {
                    orientation: Gradient.Horizontal
                    GradientStop { position: 0; color: tool.purple ? (dash.t.dark?"#382762":"#513490") : tool.shop ? dash.t.heroStart : dash.t.surface }
                    GradientStop { position: 1; color: tool.purple ? (dash.t.dark?"#61459f":"#7859d2") : tool.shop ? dash.t.heroEnd : dash.t.raised }
                }
                Repeater {
                    model: tool.compact || dash.pair ? 0 : 2
                    Rectangle {
                        required property int index
                        width: 208+index*44; height: width; radius: width/2
                        x: parent.width - 95 - radius; y: parent.height/2-radius
                        color: "transparent"; border.color: Qt.alpha(tool.purple?"white":dash.t.accent,.12)
                    }
                }
                Image {
                    visible: !dash.pair
                    width: tool.compact ? 148 : 236
                    height: width*5/6
                    anchors.right: parent.right; anchors.rightMargin: tool.compact ? 46 : 2
                    anchors.verticalCenter: parent.verticalCenter
                    source: dash.pair ? "" : tool.shop ? "tickets.svg" : "jewel.svg"
                    sourceSize.width: 480; mipmap: true
                    rotation: tool.hovered ? (tool.shop ? -4 : 5) : 0
                    scale: (tool.hovered ? 1.065 : 1)*(.92+.08*tool.arrival)
                    Behavior on rotation { NumberAnimation {duration:220;easing.type:Easing.OutCubic} }
                    Behavior on scale { NumberAnimation {duration:220;easing.type:Easing.OutCubic} }
                }
                Shape {
                    visible: dash.pair
                    width: 128; height: 128
                    anchors.right: parent.right; anchors.rightMargin: 35
                    anchors.verticalCenter: parent.verticalCenter
                    preferredRendererType: Shape.CurveRenderer
                    rotation: tool.shop ? -10 : 0
                    scale: tool.hovered ? 1.045 : 1
                    opacity: (tool.shop ? .52 : .42) + (tool.hovered ? .16 : 0)
                    Behavior on scale { NumberAnimation { duration: 180; easing.type: Easing.OutCubic } }
                    Behavior on opacity { NumberAnimation { duration: 180 } }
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
            T.Icon {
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
                x: 28; y: parent.height - 70; visible: !tool.compact
                width: 123; height: 42; radius: 12
                color: tool.purple ? "#ffffff" : tool.shop ? dash.t.accent : dash.t.wash
                Row {
                    anchors.centerIn: parent; spacing: 9
                    Copy { id:cta; text: tool.shop ? "设置刷取" : "获取评分";font.bold:true
                        color:tool.purple?"#513490":tool.shop?dash.t.accentInk:dash.t.accent }
                    T.Icon { name:"arrow";color:cta.color;anchors.verticalCenter:parent.verticalCenter }
                }
            }
            T.Icon {visible:tool.compact;name:"arrow";x:parent.width-43;y:56;color:dash.t.accent}
        }
    }
    Card {
        id: recent
        step: 3
        objectName: "homeHistoryButton"
        text: "最近一次刷取"
        x: pair ? 0 : 606; y: pair ? 326 : 72
        width: pair ? 1004 : 398; height: pair ? 150 : 404
        onClicked: studio.go(3,true)
        background: Rectangle {
            radius: 20; color: t.surface; border.color: recent.hovered || recent.visualFocus ? t.accent : t.line
        }
        T.Icon {x:26;y:30;name:"history";color:t.accent;width:21;height:21}
        Copy {x:56;y:25;text:recent.text;font.bold:true;font.pixelSize:19}
        Copy {x:26;y:64;text:last.time+"  ·  "+last.status;color:t.muted}
        Medallion {x:26;y:pair?94:105;studio:dash.studio;rating:last.evaluation.total}
        Rectangle {
            visible: pair; x: 277; y: 26; width: 1; height: 98; color: t.line
        }
        Repeater {
            model: 3
            Item {
                required property int index
                x: pair ? 320+index*181 : 26
                y: pair ? 39 : 159+index*61
                width: pair ? 158 : 346; height: pair ? 86 : 61
                Rectangle {visible:!pair;width:parent.width;height:1;color:t.line}
                Image {
                    visible:index>0
                    source:index===0?"":dash.studio.assets+(index===1?"bookmark.png":"medal.png")
                    width:25;height:25;y:pair?0:18;mipmap:true
                }
                Copy {x:index===0?0:31;y:pair?2:20;color:t.muted;text:["刷新次数","誓约书签","神秘奖牌"][index]}
                Row {
                    x:pair?0:parent.width-width;y:pair?30:12;spacing:6
                    Copy {font.pixelSize:pair?30:24;font.bold:true;text:[last.refreshes,last.bookmarks,last.medals][index]}
                    Copy {y:pair?14:10;text:index===0?"次":"抽";color:t.muted}
                }
            }
        }
        Row {
            x:pair?875:26;y:pair?64:355;spacing:6
            Copy {text:"查看历史";color:t.accent;font.bold:true}
            T.Icon {name:"arrow";color:t.accent;anchors.verticalCenter:parent.verticalCenter}
        }
    }
}

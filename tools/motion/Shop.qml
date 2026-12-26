pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import "../../app/qml" as T

Item {
    id: shop
    required property var studio
    readonly property var s:studio
    readonly property var t:s.theme
    readonly property bool ticket:s.layoutMode===2
    readonly property color ink:ticket?"#ffffff":t.ink
    implicitHeight:500
    T.Theme {id:onPurple;dark:true;animations:true;effectsMode:3}
    component LabelText: T.UiText { theme:shop.t;font.pixelSize:14 }
    component ButtonText:T.ActionButton {theme:shop.t}
    LabelText {text:"秘密商店";font.bold:true;font.pixelSize:34}
    ButtonText {anchors.right:parent.right;text:"刷取历史";endGlyph:"arrow";appearance:"link";onClicked:s.go(3)}
    Rectangle {
        id:hero;y:68;width:ticket?1004:535;height:ticket?212:335
        radius:22;clip:true
        opacity:s.stage(1)
        gradient:Gradient {
            orientation:Gradient.Horizontal
            GradientStop{position:0;color:ticket?(t.dark?"#30234f":"#493283"):t.wash}
            GradientStop{position:1;color:ticket?(t.dark?"#594497":"#7351c9"):Qt.tint(t.surface,Qt.alpha(t.accent,.12))}
        }
        T.AccentGlow {anchors.fill:parent;theme:t;tone:ticket?"#ffc98c":t.accent;strength:1.2;lightX:.86;lightY:.2;cornerRadius:22}
        Repeater {
            model:3
            Rectangle {
                required property int index
                width:230+index*78;height:width;radius:width/2;color:"transparent"
                x:(ticket?929:505)-width/2;y:(ticket?24:303)-width/2;border.color:Qt.alpha(ticket?"white":t.accent,.12)
            }
        }
        Repeater {
            model:ticket?3:0
            T.Icon {
                required property int index
                x:[853,742,934][index];y:[115,53,181][index]
                name:"sparkle";color:"#ffdf9b"
                width:22-index*4;height:width
                opacity:shop.s.mode===2?.54:.36
                scale:shop.s.stage(2)
                rotation:40*(1-shop.s.stage(2))
            }
        }
        LabelText {x:30;y:24;text:ticket?"本次计划":"计划刷新次数";color:ink;font.bold:true;font.pixelSize:16}
        Row {
            x:28;y:50;spacing:10
            LabelText {text:s.count||"—";font.pixelSize:58;font.bold:true;color:ticket?"white":t.accent}
            LabelText {text:"刷";y:38;font.pixelSize:18;color:ink}
        }
        Row {
            x:30;y:ticket?147:148;spacing:8
            Repeater {
                model:[30,50,100]
                ButtonText {
                    required property int modelData
                    text:modelData+" 次";selected:!s.custom&&s.count===modelData
                    onClicked:s.choose(modelData)
                    width:76
                    theme:shop.ticket&&!selected?onPurple:shop.t
                }
            }
            TextField {
                width:105;height:42;padding:10;placeholderText:"自选次数";text:s.custom
                color:t.ink;placeholderTextColor:t.muted;font.family:"Microsoft YaHei UI";font.pixelSize:14
                background: Rectangle{radius:11;color:t.surface;border.color:!s.count?t.danger:t.line}
                onTextEdited:s.edit(text)
            }
        }
        Column {visible:ticket;x:423;y:18;spacing:5
            Repeater {model:20;Rectangle {width:1;height:4;color:"#70ffffff"}}
        }
        Repeater {
            model:ticket?2:0
            Rectangle {required property int index;x:413;y:index?202:-10;width:20;height:20;radius:10;color:t.canvas}
        }
        ButtonText {
            visible:!ticket;x:30;y:254;text:"开始刷取";appearance:"primary";glyph:"play";endGlyph:"arrow"
            enabled:s.count>0;width:180;height:52;onClicked:s.go(5)
        }
        LabelText {x:30;y:211;visible:!ticket;text:s.count?"约 "+Math.ceil(s.count*3/60)+" 分钟 · 按每刷 3 秒估算":"请输入有效刷新次数";color:s.count?t.muted:t.danger}
    }
    Rectangle {
        id:rewards
        x:ticket?453:555;y:68;width:ticket?551:449;height:hero.height
        color:ticket?"transparent":t.surface;radius:22;border.width:ticket?0:1;border.color:t.line
        opacity:s.stage(2)
        LabelText {x:ticket?0:26;y:24;text:"预计获得";color:ink;font.bold:true;font.pixelSize:16}
        Repeater {
            model:2
            Item {
                required property int index
                x:(ticket?0:26)+index*(ticket?244:201);y:ticket?66:87;width:190;height:78
                Image {
                    source:s.assets+(index?"medal.png":"bookmark.png");width:ticket?56:46;height:width;y:9
                    rotation:ticket?-9:0;mipmap:true
                    scale:1+.2*(1-s.stage(2))
                    transform: Translate { y: (1-shop.s.stage(2)) * 22 }
                }
                LabelText{x:ticket?66:53;text:index?"神秘奖牌":"誓约书签";color:ink;opacity:.89}
                LabelText{x:ticket?66:53;y:22;text:(s.count?(index?s.estimate.medals:s.estimate.bookmarks):"—")+" 抽";font.pixelSize:28;color:ink;font.bold:true}
            }
        }
        Rectangle {x:ticket?0:26;y:ticket?148:195;width:parent.width-58;height:1;color:ticket?"#40ffffff":t.line}
        LabelText {visible:!ticket;x:26;y:216;text:"预计消耗";font.bold:true;font.pixelSize:16}
        Row {
            x:ticket?0:26;y:ticket?164:263;spacing:22
            Repeater {
                model:2
                Row {
                    required property int index
                    spacing:5
                    Image {source:s.assets+(index?"gold.png":"gem.png");width:22;height:22;mipmap:true}
                    LabelText {text:(index?"金币约 ":"天空石上限 ")+(s.count?Number(index?s.estimate.gold:s.estimate.skystones).toLocaleString(Qt.locale("zh_CN"),"f",0):"—");color:ink}
                }
            }
        }
    }
    Rectangle {
        y:ticket?296:419;width:1004;height:ticket?118:80;radius:18;color:t.surface;border.color:t.line;opacity:s.stage(3)
        Row {
            x:20;y:ticket?14:18;spacing:10
            ButtonText {text:"MuMu · 实例 0";glyph:"monitor";endGlyph:"arrow";appearance:"link";onClicked:s.go(4)}
            ButtonText {text:"快速刷取";glyph:s.fast?"check":"";selected:s.fast;onClicked:s.fast=!s.fast}
            ButtonText {text:"模拟刷取";appearance:"link";onClicked:s.go(5);enabled:s.count>0}
        }
        LabelText {x:ticket?32:490;y:ticket?73:30;color:t.muted;font.pixelSize:13
            text:"1280 × 720 · 240 DPI · 咖啡馆大厅，请确认 MuMu 和游戏已更新"}
        ButtonText {visible:ticket;x:775;y:31;width:200;height:56;appearance:"primary";text:"开始刷取";endGlyph:"arrow";glyph:"play";enabled:s.count>0;onClicked:s.go(5)}
    }
    LabelText {visible:ticket;x:6;y:437;color:s.count?t.muted:t.danger;text:s.count?"预计耗时约 "+Math.ceil(s.count*3/60)+" 分钟   ·   收益按书签 4% 和奖牌 1% 估算，实际掉落随机。":"请输入有效刷新次数"}
}

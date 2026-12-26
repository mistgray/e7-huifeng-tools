pragma ComponentBehavior: Bound
import QtQuick
import "../../app/qml" as T
Item {
    id: result
    required property var studio
    required property bool running
    readonly property var s:studio
    readonly property var t:s.theme
    readonly property var stats:s.sample
    implicitHeight:480
    property real reveal:1
    function play(){if(!running&&s.mode) countUp.restart()}
    Component.onCompleted:play()
    Connections{target:result.s;function onBeatChanged(){result.play()}}
    NumberAnimation{id:countUp;target:result;property:"reveal";from:0;to:1;duration:690*s.pace;easing.type:Easing.OutCubic}
    component Txt:T.UiText{theme:result.t}
    T.ActionButton {theme:t;glyph:"back";text:"返回";appearance:"link";onClicked:s.go(1)}
    Txt {x:82;font.bold:true;font.pixelSize:32;text:running?"正在刷取":"刷取结算"}
    T.SettlementSummary {visible:!running&&!s.mode;y:76;width:1004;theme:t;stats:result.stats}
    Rectangle {
        visible:running||s.mode!==0
        y:76;width:1004;height:245;radius:20;color:t.surface;border.color:t.line
        T.AccentGlow {anchors.fill:parent;theme:t;tone:running?t.accent:stats.evaluation.total.color;strength:1.2;cornerRadius:20;lightX:.84}
        Repeater {
            model:2
            Item {
                required property int index
                x:30+index*295;y:36;width:246;height:160
                property int amount:index?(running?s.medals:stats.medals):(running?s.drops:stats.bookmarks)
                onAmountChanged:if(running&&amount>0&&!pop.running)pop.start()
                Txt {x:6;text:index?"神秘奖牌":"誓约书签";font.bold:true;font.pixelSize:17}
                Rectangle {
                    id:ring;x:2;y:52;width:50;height:width;radius:25;opacity:0;color:"transparent"
                    border.width:2;border.color:index?"#ee7247":"#569fe7"
                }
                Row {
                    id:payout;y:43;spacing:12
                    Image {source:s.assets+(index?"medal.png":"bookmark.png");width:55;height:55;mipmap:true;y:4}
                    Txt {font.pixelSize:44;font.bold:true;text:Math.round(parent.parent.amount*(running?1:result.reveal))}
                    Txt {y:24;text:"抽";color:t.muted;font.pixelSize:17}
                }
                ParallelAnimation {
                    id:pop
                    NumberAnimation {target:ring;property:"scale";from:.7;to:s.mode===2?2.6:1.8;duration:450*(s.settling?1:s.pace);easing.type:Easing.OutQuad}
                    NumberAnimation {target:ring;property:"opacity";from:s.mode?.9:0;to:0;duration:490*(s.settling?1:s.pace)}
                    SequentialAnimation{
                        NumberAnimation{target:payout;property:"scale";to:[1.05,1.11,1.2][s.mode];duration:105*(s.settling?1:s.pace)}
                        NumberAnimation{target:payout;property:"scale";to:1;duration:315*(s.settling?1:s.pace);easing.type:Easing.OutBack}
                    }
                }
                Medallion {y:127;visible:!running;studio:s;rating:result.stats.evaluation[index?"medals":"bookmarks"]}
                T.ActionButton {visible:running;enabled:!s.settling;theme:t;y:125;text:index?"获得奖牌":"获得书签";onClicked:s.reward(index===1)}
            }
        }
        Column {
            x:638;y:46;spacing:22;width:320
            Txt {anchors.horizontalCenter:parent.horizontalCenter;text:running?(s.progress>=s.count?"模拟完毕":"自动刷取 · 掉落演示"):"本次运势";font.pixelSize:16;color:t.muted}
            Medallion {anchors.horizontalCenter:parent.horizontalCenter;visible:!running;studio:s;big:true;rating:result.stats.evaluation.total}
            Txt {visible:running;anchors.horizontalCenter:parent.horizontalCenter;font.pixelSize:34;font.bold:true;text:s.progress+" / "+s.count+" 刷"}
            Txt {anchors.horizontalCenter:parent.horizontalCenter;color:t.muted;text:running?"可手动触发掉落动画":"已刷新 "+result.stats.refreshes+" 次    ·    消耗 "+result.stats.skystones+" 天空石"}
        }
        Rectangle {visible:running;x:32;y:219;width:940;height:6;radius:3;color:t.wash
            Rectangle{height:6;radius:3;color:t.accent;width:parent.width*Math.min(1,s.progress/Math.max(1,s.count));Behavior on width{NumberAnimation{duration:300}}}}
    }
    Row {
        y:361;spacing:14
        T.ActionButton {theme:t;text:s.settling?"结算中":"跳过";enabled:!s.settling;appearance:"primary";onClicked:s.advance(s.count)}
        T.ActionButton {theme:t;text:running?"重新模拟":"模拟掉落";onClicked:s.go(5)}
        Txt {y:10;color:t.muted;text:"预览使用固定掉落，手动添加的书签和奖牌也计入本次演示。"}
    }
}

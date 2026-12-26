pragma ComponentBehavior: Bound
import QtQuick
import "../../app/qml" as T
Item {
    id:demo
    required property var studio
    required property int kind
    readonly property var s:studio
    readonly property var t:s.theme
    property real p:1
    implicitHeight:470
    function play(){ if(s.mode) draw.restart();else p=1 }
    Component.onCompleted:play()
    Connections {target:demo.s;function onBeatChanged(){demo.play()}}
    NumberAnimation{id:draw;target:demo;property:"p";from:0;to:1;duration:(kind===2 ? (s.mode===2?660:580) : (s.mode===2?840:720))*s.pace;easing.type:Easing.OutCubic}
    T.UiText {theme:t;text:s.names[kind];font.pixelSize:32;font.bold:true}
    T.UiText {
        anchors.right:parent.right;y:15;theme:t;color:t.muted
        text:["装备评分 → 出分后的六维图","历史记录 → 刷取记录 → 运势走势","首次配置引导 → 配置通过时的提示"][kind-2]+"   ·   局部动效演示"
    }
    Rectangle {
        y:74;width:1004;height:368;color:t.surface;radius:22;border.color:t.line
        T.AccentGlow{theme:t;anchors.fill:parent;cornerRadius:22;tone:kind===4?t.success:t.accent;lightX:.72;lightY:.5;strength:1}
        Column {
            x:32;y:75;spacing:16
            T.UiText {theme:t;text:["最近一次评分","阶段运势","装备自动获取"][kind-2];font.pixelSize:18}
            T.UiText {theme:t;font.bold:true;font.pixelSize:36;color:[theme.dark?"#ffb361":"#b54e00",theme.accent,theme.success][kind-2]
                text:[Math.round(p*2485).toLocaleString(Qt.locale("zh_CN"),"f",0)+" 分","欧  84%","已准备就绪"][kind-2]}
            T.UiText {theme:t;color:t.muted;text:["六维战力 · 示例数据","近 500 刷 · 示例数据","MuMu 和扫描环境已通过检查"][kind-2]}
            T.ActionButton {theme:t;appearance:"primary";text:"重播动效";onClicked:demo.play()}
        }
        Canvas {
            id:c;x:375;y:25;width:600;height:320
            Connections {target:demo;function onPChanged(){c.requestPaint()}}
            Connections {target:demo.s;function onNightChanged(){c.requestPaint()}}
            onPaint:{
                let g=getContext("2d");g.reset();g.lineJoin="round";g.lineCap="round";g.translate(300,160)
                function line(x,y,u,v,col,w){g.beginPath();g.moveTo(x,y);g.lineTo(u,v);g.lineWidth=w;g.strokeStyle=col;g.stroke()}
                if(kind===2){
                    let vals=[355,209,140,575,533,364], labels=["输出","速度","一速","半肉","双效","坦克"]
                    for(let j=1;j<=6;j++){
                        g.beginPath()
                        for(let i=0;i<6;i++){
                            let a=(i-2)*Math.PI/3,r=j===6?vals[i]*.195*p:j*23
                            g[i?"lineTo":"moveTo"](r*Math.cos(a),r*Math.sin(a))
                        }
                        g.closePath();g.lineWidth=j===6?2:1;g.strokeStyle=j===6?t.accent:t.line;g.stroke()
                        if(j===6){g.fillStyle=Qt.alpha(t.accent,.2);g.fill()}
                    }
                    g.font="14px 'Microsoft YaHei UI'";g.textAlign="center";g.fillStyle=t.ink
                    for(let i=0;i<6;i++){let a=(i-2)*Math.PI/3;g.fillText(labels[i]+" "+vals[i],166*Math.cos(a),145*Math.sin(a)+5)}
                }else if(kind===3){
                    for(let i=-2;i<=2;i++) line(-266,54*i,266,54*i,t.line,1)
                    let v=[44,72,16,22,-22,5,56,27,-45,-29,-84,-57,-74]
                    for(let i=0;i<12*p;i++){
                        let k=Math.min(1,12*p-i),x=-264+44*i
                        line(x,v[i],x+44*k,v[i]+(v[i+1]-v[i])*k,t.accent,3)
                        g.fillStyle=t.accent;g.beginPath();g.arc(x,v[i],4,0,7);g.fill()
                    }
                    if(p===1){g.beginPath();g.arc(264,-74,6,0,7);g.fill()}
                }else{
                    g.strokeStyle=t.success;g.lineWidth=6;g.beginPath();g.arc(0,0,88,-1.57,-1.57+6.29*Math.min(1,p*1.4));g.stroke()
                    let a=s.fraction((p-.55)/.18),b=s.fraction((p-.73)/.27)
                    if(a)line(-39,1,-39+27*a,1+27*a,t.success,9)
                    if(b)line(-12,28,-12+52*b,28-55*b,t.success,9)
                }
            }
        }
    }
}

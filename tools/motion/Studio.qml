pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import "../../app/qml" as T

ApplicationWindow {
    id: lab
    required property var modelDataSource
    width: Math.min(1110, Screen.desktopAvailableWidth - 32)
    height: Math.min(768, Screen.desktopAvailableHeight - 60)
    visible: true
    title: "灰风 · 动效与秘密商店对比   /   离线预览"
    property int mode: 2
    property int layoutMode: mode
    property bool linked: true
    property bool night: false
    property int pace: 1
    property int page: 0
    property int homeStyle: 2
    property int settlement: 1
    property var lastSimulation: null
    property int batch: 0
    readonly property bool settling: finish.running
    property int fixture: 0
    property int count: 100
    property string custom: ""
    property bool fast: true
    property bool card: false
    property int direction: 1
    property real enter: 1
    property real boot: 1
    property int beat: 0
    property int drops: 0
    property int medals: 0
    property int progress: 0
    readonly property var sample: modelDataSource.luckExample(["lucky","double_lucky","euro","typical","double_unlucky","unlucky"][fixture])
    readonly property var theme: paletteLab
    readonly property var estimate: modelDataSource.bookmarkEstimate(count)
    readonly property var names: ["首页","秘密商店","评分六维图","运势走势","配置反馈","刷取中","刷取结算"]
    readonly property string assets: "../../app/assets/"
    T.Theme { id: paletteLab; dark: lab.night; animations: true; effectsMode: 3; visualMode: 3 }
    color: paletteLab.dark ? "#0c0d16" : "#dddfea"
    function fraction(v) { return Math.max(0,Math.min(1,v)) }
    function stage(i) {
        let v = mode===2 ? Math.min(fraction((boot-.27-i*.042)/.56),fraction((enter-i*.1)/.78)) : 1
        return 1-Math.pow(1-v,3)
    }
    function go(n,fromCard=false) {
        finish.stop()
        if(arrival.running){arrival.stop();boot=1}
        flip.stop()
        direction=n>=page?1:-1
        card=fromCard
        if(page!==n && mode===2 && boot===1 && page<5) {
            ghost.sourceComponent=pages[page]
            ghost.active=true
        }
        page=n
        enter=0
        flip.start()
        beat++
        if(n===5){ if(!count)choose(100); lastSimulation=null;progress=0;drops=0;medals=0;batch=0;tick.restart() }
        else tick.stop()
    }
    function launch() {
        flip.stop(); ghost.active=false; tick.stop(); finish.stop(); page=0; enter=1
        arrival.restart()
    }
    function choose(n) { count=n; custom="" }
    function edit(v) { custom=v; count=modelDataSource.parseRefreshCount(v) }
    function reward(isMedal) {
        if(isMedal) medals++; else drops++
    }
    // Fixed milestones make the preview repeatable. Manual gains are retained.
    function advance(to) {
        if (settling || page!==5) return
        function hits(n,offset,interval) {return Math.max(0,1+Math.floor((n-offset)/interval))}
        drops += hits(to,3,25)-hits(progress,3,25)
        medals += hits(to,17,100)-hits(progress,17,100)
        progress=to
        if(progress===count) { tick.stop();finish.start() }
    }
    Timer {
        id: tick; interval: 250*lab.pace; repeat:true
        onTriggered: lab.advance(Math.floor(lab.count*(++lab.batch)/Math.min(24,lab.count)))
    }
    Timer {
        id:finish;interval:560
        onTriggered: {
            lab.lastSimulation=lab.modelDataSource.settlement(lab.count,lab.drops,lab.medals)
            lab.go(6)
        }
    }
    NumberAnimation { id: flip; target: lab; property:"enter"; from:0; to:1; duration: (lab.mode===0?(lab.card?330:lab.page===3?160:lab.page===2?235:320):lab.mode===1?270:315)*lab.pace; onStopped: ghost.active=false }
    NumberAnimation { id: arrival; target: lab; property:"boot"; from:0; to:1; duration:[475,555,655][lab.mode]*lab.pace }
    component Btn: T.ActionButton {
        theme: paletteLab; appearance:"link"; implicitHeight:32;leftPadding:10;rightPadding:10; font.pixelSize:13
    }
    Column {
        width: parent.width; spacing: 2; y:5
        Row {
            anchors.horizontalCenter: parent.horizontalCenter; spacing:4
            Repeater {
                model:["原版","A · 细腻","B · 灵动"]
                Btn { required property int index; required property string modelData
                    text:modelData; selected:lab.mode===index
                    onClicked:{lab.mode=index;if(lab.linked)lab.layoutMode=index;lab.go(lab.page)}
                }
            }
            Btn { text:"商店布局 · "+(lab.linked?"跟随":["原版","A","B"][lab.layoutMode]); glyph:"shop"
                onClicked:{ if(lab.linked){lab.linked=false;lab.layoutMode=0}
                    else if(lab.layoutMode===2){lab.linked=true;lab.layoutMode=lab.mode}
                    else lab.layoutMode++
                    lab.go(1) }
            }
            Btn { text:"启动演示";glyph:"play";onClicked:lab.launch() }
            Btn { text:"重播";onClicked:lab.go(lab.page,lab.card) }
            Btn { text:"半速";selected:lab.pace===2;onClicked:lab.pace=3-lab.pace }
            Btn { text:lab.night?"深色":"浅色";glyph:lab.night?"moon":"sun";onClicked:{lab.night=!lab.night;lab.beat++} }
        }
        Row {
            anchors.horizontalCenter: parent.horizontalCenter
            Repeater {
                model:["原首页","A · 纵列","B · 双卡"]
                Btn {
                    required property int index
                    required property string modelData
                    text:modelData
                    selected:lab.page===0 && lab.homeStyle===index
                    onClicked:{ lab.homeStyle=index;lab.go(0) }
                }
            }
            Btn { text:"模拟掉落"; onClicked:lab.go(5) }
            Repeater {
                model:["现有结算","A · 星盘","B · 票根"]
                Btn {
                    required property int index
                    required property string modelData
                    text:modelData
                    selected:lab.page===6 && lab.settlement===index
                    onClicked:{lab.settlement=index; lab.go(6)}
                }
            }
            Repeater {
                model:["大欧皇","欧欧","欧","平","非非","大非酋"]
                Btn { required property int index; required property string modelData
                    text:modelData;selected:!lab.lastSimulation && lab.fixture===index
                    onClicked:{lab.lastSimulation=null;lab.fixture=index;lab.go(6)}
                }
            }
        }
    }
    Item {
        y:75; width:parent.width;height:parent.height-79
        Item {
            width:1060;height:660;anchors.centerIn:parent
            scale:Math.min(1,parent.width/width,parent.height/height)
            Rectangle {
                id: surface
                readonly property real t: lab.boot
                readonly property real v: lab.fraction(t*(lab.mode===2?1.33:1))
                readonly property real rise: lab.mode===0 ? Math.pow(1-v,3) : Math.pow(1-v,2)*(1-(lab.mode===2?1.5:1.80)*v)
                width:1060;height:660;radius:14;color:paletteLab.canvas;clip:true
                opacity:1-Math.pow(1-lab.fraction(t*1.75),3)
                scale:1-(lab.mode===0?.06:lab.mode===1?.1:.084)*rise
                y:(lab.mode===0?12:lab.mode===2?26:45)*rise
                Rectangle {
                    width:parent.width;height:64;color:paletteLab.titlebar
                    Row {
                        x:28;anchors.verticalCenter:parent.verticalCenter;spacing:12
                        Image {width:38;height:38;source:lab.assets+"merurin.png"}
                        Column {
                            T.UiText {theme:paletteLab;text:"e7灰风工具箱";font.bold:true;font.pixelSize:16}
                            T.UiText {theme:paletteLab;text:"e7 huifeng tools";color:theme.muted;font.pixelSize:12}
                        }
                    }
                    Rectangle {
                        visible:lab.mode===2 && lab.boot<1;width:260;height:64;x:lab.boot*1450-300
                        gradient: Gradient {orientation:Gradient.Horizontal
                            GradientStop {position:0;color:"transparent"}
                            GradientStop {position:.5;color:Qt.alpha(paletteLab.accent,.09)}
                            GradientStop {position:1;color:"transparent"}
                        }
                    }
                    Row { anchors.right:parent.right;anchors.rightMargin:24;anchors.verticalCenter:parent.verticalCenter
                        Btn {text:"离线演示 · 不连接 MuMu";glyph:"monitor";onClicked:lab.go(4)}
                        Btn {glyph:lab.night?"moon":"sun";onClicked:lab.night=!lab.night}
                    }
                }
                Rectangle {
                    y:64;height:43;width:parent.width;color:paletteLab.chrome
                    opacity:lab.mode===2?lab.fraction((lab.boot-.14)*4):1
                    Repeater {
                        model:5
                        Btn {required property int index;x:24+index*116;y:4;width:114;height:35
                            appearance:bar.current===index?"link":"nav";text:lab.names[index];glyph:["home","shop","diamond","history","settings"][index]
                            font.bold:bar.current===index
                            onClicked:lab.go(index)
                        }
                    }
                    Rectangle {anchors.bottom:parent.bottom;width:parent.width;height:1;color:paletteLab.line}
                    Rectangle {
                        id:bar;property int current: lab.page>4?1:lab.page
                        x:29+116*current;width:104;height:3;radius:2;y:40;color:paletteLab.accent
                        Behavior on x {enabled:lab.mode!==0; NumberAnimation {duration:lab.pace*300;easing.type:Easing.OutCubic}}
                        scale:lab.mode===2?1+.11*Math.sin(lab.enter*Math.PI):1
                    }
                }
                Item {
                    y:107;width:1060;height:553;clip:true
                    Loader {
                        id:ghost;active:false;enabled:false;x:28-lab.direction*16*lab.enter;y:24;width:1004
                        opacity:1-lab.fraction(lab.enter*3.4);scale:1-.035*lab.enter
                    }
                    Flickable {
                        id:scroll;anchors.fill:parent;contentHeight:body.height+48;boundsBehavior:Flickable.StopAtBounds
                        ScrollBar.vertical:ScrollBar{}
                        Loader {
                            id:body;width:1004
                            readonly property real rest:Math.pow(1-lab.enter,3)
                            x:28+rest*(lab.mode===0?(lab.card?10:0):lab.direction*(lab.mode===1?22:lab.card?-22:32))
                            y:24+rest*(lab.mode===0?(lab.card?20:14):lab.card?18:4)+(1-lab.stage(0))*22
                            scale:1-rest*(lab.mode===2?(lab.card?.042:.018):lab.card?.016:0)
                            opacity:(1-rest*[.31,.46,.65][lab.mode])*lab.stage(0)
                            sourceComponent: lab.pages[lab.page]
                            onLoaded:scroll.contentY=0
                        }
                    }
                }
            }
        }
    }
    readonly property var pages:[home,shop,radar,chart,setup,run,result]
    Component { id:home; Loader { sourceComponent: lab.homeStyle ? newHome : oldHome } }
    Component { id:newHome; Dashboard {studio:lab} }
    Component { id:oldHome;OriginalHomePage {
        id:front;theme:paletteLab;latest:lab.sample
        function find(root,name) {
            if(root.objectName===name)return root
            for(let child of root.children){let item=find(child,name);if(item)return item}
            return null
        }
        Component.onCompleted: {
            for(let [i,name] of ["homeShopButton","latestRunCard","homeGearButton"].entries()){
                const item=find(front,name)
                if(item) item.opacity=Qt.binding(()=>lab.stage(i+1))
            }
        }
        onOpenTool:dest=>lab.go(dest==="shop"?1:dest==="gear"?2:3,true)} }
    Component {id:shop;Loader {sourceComponent:lab.layoutMode===0?classic:redesign}}
    Component {id:classic;OriginalShopPage {
        theme:paletteLab;toolbox:lab.modelDataSource;target:lab.count;customText:lab.custom;simulationText:"30";fastMode:lab.fast
        onSelectTarget:n=>lab.choose(n)
        onEditCustom:v=>lab.edit(v)
        onChangeFastMode:v=>lab.fast=v
        onStartBookmarksRequested:lab.go(5)
        onStartRequested:lab.go(5)
        onHistoryRequested:lab.go(3)
        onSettingsRequested:lab.go(4)
    }}
    Component {id:redesign; Shop {studio:lab}}
    Component {id:run; Results {studio:lab;running:true}}
    Component {id:result; Settlement {studio:lab}}
    Component {id:radar; Detail {studio:lab;kind:2}}
    Component {id:chart; Detail {studio:lab;kind:3}}
    Component {id:setup; Detail {studio:lab;kind:4}}
}

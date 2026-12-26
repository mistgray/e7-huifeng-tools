pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Shapes
import "../../app/qml" as T

Item {
    id: badge
    required property var studio
    required property var rating
    property bool big:false
    readonly property int level:studio.theme.luckAccent(rating.tier)
    readonly property color tone:rating.color
    readonly property bool dark:studio.night
    readonly property bool stars:studio.mode===2
    readonly property bool royal:level===2
    readonly property real unit:studio.pace
    implicitWidth:copy.implicitWidth+(big?60:34)
    implicitHeight:big?64:35
    property real phase:0
    property real pass:0
    NumberAnimation on phase {
        running:badge.royal&&badge.visible;from:0;to:1;duration:4200*badge.unit;loops:Animation.Infinite
    }
    function play(){ sweep.stop(); pass=0; if(level && visible) sweep.restart() }
    Component.onCompleted:play()
    Connections { target:badge.studio;function onBeatChanged(){Qt.callLater(badge.play)} }
    SequentialAnimation {
        id:sweep
        PauseAnimation {duration:420*badge.unit}
        NumberAnimation {target:badge;property:"pass";from:0;to:1;duration:960*badge.unit;easing.type:Easing.InOutSine}
    }
    readonly property real pulse: royal ? .5-.5*Math.cos(phase*2*Math.PI) : 0
    Repeater {
        model:badge.royal?3:0
        Rectangle {
            required property int index
            anchors.fill:parent;anchors.margins:-2-index*2
            radius:height/2;color:badge.tone
            opacity:(.045+.055*badge.pulse)*(1-index*.23)
        }
    }
    Rectangle {
        anchors.fill:parent;radius:height/2;color:badge.studio.theme.surface
        Rectangle {
            anchors.fill:parent;radius:height/2
            gradient:Gradient {
                orientation:Gradient.Horizontal
                GradientStop {position:0;color:Qt.alpha(badge.tone,.21)}
                GradientStop {position:.54;color:Qt.alpha(badge.tone,badge.dark?.21:.07)}
                GradientStop {position:1;color:Qt.alpha(badge.tone,.18)}
            }
            border.width:badge.royal?2:1;border.color:Qt.alpha(badge.tone,.64)
        }
        Rectangle {
            visible:badge.royal;anchors.fill:parent;radius:height/2
            color:badge.tone;opacity:badge.pulse*.13
        }
    }
    Shape {
        anchors.fill:parent
        visible:badge.pass>0 && badge.pass<1
        preferredRendererType:Shape.CurveRenderer
        ShapePath {
            strokeWidth:-1
            fillGradient:LinearGradient {
                x1:badge.width*(2*badge.pass-.78);y1:badge.height
                x2:badge.width*(2*badge.pass-.22);y2:0
                GradientStop {position:0;color:Qt.alpha(badge.tone,0)}
                GradientStop {position:.36;color:Qt.alpha(badge.tone,.38)}
                GradientStop {position:.53;color:Qt.alpha("white",badge.dark?.52:.78)}
                GradientStop {position:.68;color:Qt.alpha(badge.tone,.31)}
                GradientStop {position:1;color:Qt.alpha(badge.tone,0)}
            }
            PathRectangle {width:badge.width;height:badge.height;radius:badge.height/2}
        }
    }
    Row {
        id:copy;anchors.centerIn:parent;spacing:big?9:5
        Rectangle {width:big?10:6;height:width;radius:width;color:badge.tone;anchors.verticalCenter:parent.verticalCenter}
        T.UiText {theme:badge.studio.theme;font.bold:true;font.pixelSize:big?23:14;text:badge.rating.tier+"  "+badge.rating.percentile
            color:Qt.tint(theme.ink,Qt.alpha(badge.tone,badge.dark?.55:.36))}
    }
    Repeater {
        model:badge.royal&&badge.stars?2:0
        T.Icon {
            required property int index
            name:"sparkle";width:(badge.big?20:14)-index*2;height:width
            color:badge.dark?Qt.lighter(badge.tone,1.65):badge.tone
            x:[.88,.03,.71][index]*badge.width;y:(index===0?0:badge.height)-height/2
            opacity:Math.pow(Math.max(0,Math.sin(2*Math.PI*(badge.phase+index*.5))),4)
            scale:opacity;rotation:35*opacity
        }
    }
}

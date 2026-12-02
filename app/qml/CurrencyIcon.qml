import QtQuick

Item {
    id: icon
    required property string name
    property int size: 22
    implicitWidth: size
    implicitHeight: size
    Accessible.ignored: true

    Image {
        id: artwork
        anchors.fill: parent
        source: icon.name ? "../assets/" + icon.name + ".png" : ""
        fillMode: Image.PreserveAspectFit
        mipmap: true
    }
}

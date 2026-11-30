import QtQuick

Text {
    required property Theme theme
    color: theme.ink
    font.family: "Microsoft YaHei UI"
    font.pixelSize: 14
    textFormat: Text.PlainText
}

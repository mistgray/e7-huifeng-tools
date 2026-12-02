import QtQuick
import QtQuick.Layouts

ColumnLayout {
    id: heading
    required property Theme theme
    required property string title
    required property string summary
    spacing: 5

    UiText {
        theme: heading.theme
        text: heading.title
        font.pixelSize: 34
        font.weight: Font.Bold
        Accessible.role: Accessible.Heading
    }
    UiText {
        theme: heading.theme
        text: heading.summary
        visible: text.length > 0
        color: theme.muted
        Layout.fillWidth: true
        wrapMode: Text.Wrap
    }
}

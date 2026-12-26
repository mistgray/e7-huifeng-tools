import QtQuick
import QtQuick.Layouts

ConfirmationDialog {
    id: plan
    required property var environment
    readonly property var installers: toolbox.fribbelsInstallers
    property string componentName: ""
    property string operation: ""
    property var rows: []
    property string snapshot: ""
    property bool revised: false
    signal chooseProgram()
    preferredWidth: 570
    objectName: "installPlanDialog"
    title: "确认装备获取所需的组件"
    readonly property bool blocked: !!installers.state.active || environment.checking || toolbox.busy
    readonly property bool batch: !componentName

    function build() {
        const packages = installers.state.components
        const list = batch ? environment.items.filter(item =>
            item.needsDownload && !packages[item.name].prepared).map(item => item.name) : [componentName]
        return list.map(name => {
            const pkg = packages[name]
            const local = pkg.phase === "ready" && !(name === "Fribbels" && !pkg.canInstall && (batch || operation === "deploy"))
            const action = operation === "open" ? "打开安装包，按提示手动安装"
                : operation === "download" || name === "Npcap" ? "只下载，稍后手动安装"
                : name === "Fribbels" ? "解压到工具箱内，自动填入位置"
                : "安装到 Windows，更新命令行路径"
            return {name, action, local, file: pkg.file, size: local ? 0 : pkg.downloadSize}
        })
    }
    function prepare(name = "", mode = "") {
        componentName = name
        operation = mode
        revised = false
        refresh()
        if (rows.length && !blocked)
            open()
    }
    function refresh() {
        rows = build()
        snapshot = JSON.stringify([rows, toolbox.gearSettings.executable, environment.items])
    }
    function execute() {
        if (blocked || (batch && !environment.verified))
            return
        const previous = snapshot
        refresh()
        if (!rows.length || previous !== snapshot) {
            revised = true
            return
        }
        close()
        if (batch)
            toolbox.downloadMissingFribbelsInstallers()
        else if (operation === "open")
            installers.openInstaller(componentName)
        else if (operation === "install")
            installers.install(componentName)
        else
            installers.download(componentName, operation !== "download")
    }
    onOpened: cancel.forceActiveFocus(Qt.TabFocusReason)

    body: [
        UiText {
            theme: plan.theme
            text: plan.revised ? "环境或安装包已变化，请重新核对清单。"
                : "预计下载 " + (plan.rows.reduce((sum, row) => sum + row.size, 0) / 1048576).toFixed(1)
                    + " MiB。仅执行下列操作。"
            color: plan.revised ? theme.logWarning : theme.muted
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        },
        ColumnLayout {
            Layout.fillWidth: true
            Repeater {
                model: plan.rows
                delegate: RowLayout {
                    required property var modelData
                    Layout.fillWidth: true
                    Layout.topMargin: 7
                    Layout.bottomMargin: 7
                    UiText { theme: plan.theme; text: modelData.name; font.weight: Font.Bold; Layout.preferredWidth: 92 }
                    UiText {
                        theme: plan.theme
                        text: modelData.action
                        wrapMode: Text.Wrap
                        Layout.fillWidth: true
                        color: modelData.name === "Npcap" ? theme.logWarning : theme.ink
                    }
                    UiText {
                        theme: plan.theme
                        text: modelData.local ? "本地安装包" : (modelData.size / 1048576).toFixed(1) + " MiB"
                        color: theme.muted
                        font.pixelSize: 13
                    }
                }
            }
        },
        UiText {
            theme: plan.theme
            text: "系统可能请求管理员权限。首次安装运行组件后建议重启 Windows 再检查，工具箱不会自动重启电脑。"
            color: theme.muted
            wrapMode: Text.Wrap
            Layout.fillWidth: true
        }
    ]
    footer: RowLayout {
        ActionButton {
            theme: plan.theme
            appearance: "link"
            text: "选择已有配装器"
            visible: plan.rows.some(row => row.name === "Fribbels")
            Layout.leftMargin: 12
            Layout.bottomMargin: 12
            onClicked: { plan.reject(); plan.chooseProgram() }
        }
        Item { Layout.fillWidth: true }
        ActionButton {
            id: cancel
            objectName: "cancelInstallPlan"
            theme: plan.theme
            text: "取消"
            Layout.bottomMargin: 12
            onClicked: plan.reject()
        }
        ActionButton {
            theme: plan.theme
            objectName: "acceptInstallPlan"
            appearance: "primary"
            text: plan.operation === "open" ? "打开安装包"
                : plan.operation === "download" || (plan.rows.length === 1 && plan.rows[0].name === "Npcap")
                ? "确认下载" : plan.rows.every(row => row.local) ? "确认安装" : "确认下载并安装"
            enabled: !plan.blocked && plan.rows.length > 0 && (!plan.batch || plan.environment.verified)
            Layout.bottomMargin: 12
            Layout.rightMargin: 14
            onClicked: plan.execute()
        }
    }
}

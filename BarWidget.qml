import QtQuick
import Quickshell
import qs.Commons
import qs.Ui

// Bar button for the ZeroTier plugin: an icon that dims when the node is
// offline / has no connected network, and toggles the popup in Panel.qml.
BarWidget {
    id: root
    moduleName: "io.github.pipefunk.zerotier"

    implicitWidth: button.implicitWidth
    implicitHeight: button.implicitHeight

    readonly property bool opened: panelLoader.item ? panelLoader.item.opened === true : false
    readonly property bool popoutSwitchClosing: panelLoader.item
        ? panelLoader.item.popoutSwitchClosing === true : false
    readonly property bool connected: panelLoader.item ? panelLoader.item.connected === true : false
    readonly property string summary: panelLoader.item ? panelLoader.item.summary : "ZeroTier"

    function injectPanel() {
        var p = panelLoader.item;
        if (!p) return;
        if ("bar" in p) p.bar = root.bar;
        if ("settings" in p) p.settings = root.settings;
        if ("anchorItem" in p) p.anchorItem = button;
        if ("hostWidget" in p) p.hostWidget = root;
    }
    function open() { if (panelLoader.item) panelLoader.item.open() }
    function close() { if (panelLoader.item) panelLoader.item.close() }
    function togglePanel() { if (panelLoader.item && panelLoader.item.toggle) panelLoader.item.toggle() }
    function closeForPopoutSwitch() { if (panelLoader.item) panelLoader.item.closeForPopoutSwitch() }

    onBarChanged: injectPanel()
    onSettingsChanged: injectPanel()

    Loader {
        id: panelLoader
        active: true
        source: Qt.resolvedUrl("Panel.qml")
        visible: false
        onLoaded: { root.injectPanel(); Qt.callLater(root.injectPanel); }
    }

    BarIconButton {
        id: button
        anchors.fill: parent
        bar: root.bar
        // nf-md-lan_connect / nf-md-lan_disconnect
        text: root.connected ? "󰌘" : "󰌙"
        opacity: root.connected ? 1.0 : 0.55
        slotSize: Style.bar.statusSlot
        tooltipText: root.summary
        onPressed: function (b) { if (b === Qt.LeftButton) root.togglePanel() }
    }
}

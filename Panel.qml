import QtQuick
import Quickshell
import Quickshell.Io
import qs.Commons
import qs.Ui

// ZeroTier popup: node status, joined networks (status, IPs), join / leave.
// All data comes from `zerotier-cli -j`, which needs a readable auth token
// (see README: ~/.zeroTierOneAuthToken).
Panel {
    id: root
    moduleName: "felipe.zerotier"
    ipcTarget: "felipe.zerotier"
    manageIpc: false

    property var anchorItem: null
    property var hostWidget: null
    readonly property var barIdentity: hostWidget || root

    readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
    readonly property color fg: Color.popups.text
    readonly property color muted: Util.alpha(fg, 0.55)

    // ---- model ------------------------------------------------------------
    property string nodeId: ""
    property string nodeStatus: ""      // ONLINE / TUNNELED / OFFLINE
    property string version: ""
    property var networks: []
    property string errorText: ""
    property string flashText: ""
    property bool busy: false

    readonly property int okCount: {
        var n = 0;
        for (var i = 0; i < networks.length; i++) if (networks[i].status === "OK" && networks[i].allowManaged !== false) n++;
        return n;
    }
    readonly property bool connected: errorText === "" && nodeStatus !== "OFFLINE" && okCount > 0
    readonly property string summary: {
        if (errorText !== "") return "ZeroTier: unavailable";
        if (networks.length === 0) return "ZeroTier: " + nodeStatus.toLowerCase() + ", no networks";
        return "ZeroTier: " + okCount + "/" + networks.length + " networks connected";
    }

    function open() { controller.show(); refresh(); }
    function close() { controller.hide(); }
    function toggle() { opened ? close() : open(); }
    function switchPanel(direction) {
        if (bar && typeof bar.switchPanelFrom === "function")
            return bar.switchPanelFrom(barIdentity, direction);
        return false;
    }

    function refresh() {
        if (!readProc.running) readProc.running = true;
    }

    function flash(msg) {
        root.flashText = msg;
        flashTimer.restart();
    }

    function ingest(out) {
        var parts = out.split("\n---\n");
        try {
            if (parts.length < 2) throw new Error(out);
            var info = JSON.parse(parts[0]);
            var nets = JSON.parse(parts[1]);
            root.nodeId = info.address || "";
            root.nodeStatus = info.online === true ? "ONLINE" : (info.online === false || !info.online) ? "OFFLINE" : String(info.online);
            root.version = info.version || "";
            nets.sort(function (a, b) { return (a.name || a.id).localeCompare(b.name || b.id); });
            root.networks = nets;
            root.errorText = "";
        } catch (e) {
            var msg = out.trim();
            root.networks = [];
            root.nodeStatus = "";
            root.errorText = msg !== "" ? msg : "No response from zerotier-cli";
        }
    }

    function runAction(args, note) {
        if (actionProc.running) return;
        root.busy = true;
        actionProc.note = note;
        actionProc.command = ["zerotier-cli"].concat(args);
        actionProc.running = true;
    }

    function copy(text) {
        Quickshell.execDetached(["wl-copy", text]);
        flash("Copied " + text);
    }

    function statusColor(s, enabled) {
        if (enabled === false) return root.muted;
        if (s === "OK") return Color.accent;
        if (s === "ACCESS_DENIED" || s === "NOT_FOUND" || s === "PORT_ERROR" || s === "CLIENT_TOO_OLD")
            return Color.urgent;
        return root.muted;
    }
    function statusLabel(s, enabled) {
        if (enabled === false) return "Disconnected";
        if (s === "OK") return "Connected";
        if (s === "REQUESTING_CONFIGURATION") return "Requesting…";
        if (s === "ACCESS_DENIED") return "Not authorized";
        if (s === "NOT_FOUND") return "Not found";
        return s;
    }
    function ipOnly(a) { var i = a.indexOf("/"); return i < 0 ? a : a.substring(0, i); }

    Timer {
        interval: Math.max(3, +root.setting("refreshIntervalSec", 15)) * 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
    Timer { id: flashTimer; interval: 2000; onTriggered: root.flashText = "" }

    Process {
        id: readProc
        command: ["sh", "-c", "zerotier-cli -j info 2>&1; echo; echo ---; zerotier-cli -j listnetworks 2>&1"]
        stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.ingest(text) }
    }

    Process {
        id: actionProc
        property string note: ""
        stdout: StdioCollector { id: actionOut; waitForEnd: true }
        onExited: function (code) {
            root.busy = false;
            var res = actionOut.text.trim();
            if (code !== 0 || res.indexOf("200") < 0 && res.indexOf("OK") < 0 && res.indexOf("{") < 0)
                root.flash(res !== "" ? res : "Failed");
            else
                root.flash(note);
            root.refresh();
        }
    }

    KeyboardPanel {
        id: panel
        anchorItem: root.anchorItem
        bar: root.bar
        owner: root.barIdentity
        open: root.opened
        focusTarget: keys
        contentWidth: panel.fittedContentWidth(Style.space(400))
        contentHeight: panel.fittedContentHeight(body.implicitHeight)

        PanelKeyCatcher {
            id: keys
            anchors.fill: parent
            blocked: joinField.activeFocus
            onCloseRequested: root.close()
            onTabRequested: function (direction) { root.switchPanel(direction); }
            onTextKey: function (t) { if (t === "r") root.refresh(); }

            Column {
                id: body
                width: parent.width
                spacing: Style.space(10)

                // ---- header ----
                Item {
                    width: parent.width
                    implicitHeight: Math.max(hdr.implicitHeight, refreshBtn.implicitHeight)
                    height: implicitHeight

                    Column {
                        id: hdr
                        anchors.left: parent.left
                        anchors.right: refreshBtn.left
                        anchors.verticalCenter: parent.verticalCenter
                        spacing: Style.space(2)
                        Row {
                            spacing: Style.space(6)
                            Text {
                                text: "ZeroTier"
                                color: root.fg
                                font.family: root.fontFamily
                                font.pixelSize: Style.font.subtitle
                                font.bold: true
                            }
                            Text {
                                anchors.baseline: parent.children[0].baseline
                                visible: root.nodeStatus !== ""
                                text: "— " + root.nodeStatus.toLowerCase()
                                color: root.nodeStatus === "OFFLINE" ? Color.urgent : root.muted
                                font.family: root.fontFamily
                                font.pixelSize: Style.font.caption
                            }
                        }
                        Text {
                            visible: root.nodeId !== ""
                            text: "Node " + root.nodeId + (root.version !== "" ? "  ·  v" + root.version : "")
                            color: root.muted
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.caption
                            MouseArea {
                                anchors.fill: parent
                                cursorShape: Qt.PointingHandCursor
                                onClicked: root.copy(root.nodeId)
                            }
                        }
                    }
                    Button {
                        id: refreshBtn
                        anchors.right: parent.right
                        anchors.verticalCenter: parent.verticalCenter
                        text: "Refresh"
                        fontFamily: root.fontFamily
                        onClicked: root.refresh()
                    }
                }

                // ---- error / setup hint ----
                Column {
                    width: parent.width
                    visible: root.errorText !== ""
                    spacing: Style.space(4)
                    Text {
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: root.errorText
                        color: Color.urgent
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.bodySmall
                    }
                    Text {
                        width: parent.width
                        wrapMode: Text.Wrap
                        text: "Is zerotier-one running, and is the auth token readable?\nRun install-token.sh from the plugin folder (once)."
                        color: root.muted
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                    }
                }

                // ---- networks ----
                Text {
                    visible: root.errorText === "" && root.networks.length === 0
                    text: "No networks joined yet."
                    color: root.muted
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                }

                Repeater {
                    model: root.networks

                    delegate: Column {
                        id: net
                        required property var modelData
                        width: body.width
                        spacing: Style.space(3)

                        Item {
                            width: parent.width
                            implicitHeight: nameCol.implicitHeight
                            height: implicitHeight

                            Column {
                                id: nameCol
                                anchors.left: parent.left
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                spacing: Style.space(1)
                                Row {
                                    spacing: Style.space(6)
                                    Rectangle {
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: Style.space(8)
                                        height: width
                                        radius: width / 2
                                        color: root.statusColor(net.modelData.status, net.modelData.allowManaged)
                                    }
                                    Text {
                                        text: net.modelData.name && net.modelData.name !== ""
                                            ? net.modelData.name : "(unnamed)"
                                        color: root.fg
                                        font.family: root.fontFamily
                                        font.pixelSize: Style.font.body
                                        font.bold: true
                                    }
                                    Text {
                                        anchors.baseline: parent.children[1].baseline
                                        text: root.statusLabel(net.modelData.status, net.modelData.allowManaged)
                                        color: root.statusColor(net.modelData.status, net.modelData.allowManaged)
                                        font.family: root.fontFamily
                                        font.pixelSize: Style.font.caption
                                    }
                                }
                                Text {
                                    text: net.modelData.id + "  ·  " + (net.modelData.type || "")
                                        + (net.modelData.portDeviceName ? "  ·  " + net.modelData.portDeviceName : "")
                                    color: root.muted
                                    font.family: root.fontFamily
                                    font.pixelSize: Style.font.caption
                                    MouseArea {
                                        anchors.fill: parent
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: root.copy(net.modelData.id)
                                    }
                                }
                            }
                        }

                        Repeater {
                            model: net.modelData.assignedAddresses || []
                            delegate: Text {
                                required property string modelData
                                leftPadding: Style.space(14)
                                text: modelData + "   (click to copy)"
                                color: root.fg
                                font.family: root.fontFamily
                                font.pixelSize: Style.font.bodySmall
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: root.copy(root.ipOnly(parent.modelData))
                                }
                            }
                        }

                        Item {
                            width: parent.width
                            height: btns.implicitHeight
                            Row {
                                id: btns
                                anchors.right: parent.right
                                spacing: Style.space(6)
                                Button {
                                    text: net.modelData.allowManaged === false ? "Connect" : "Disconnect"
                                    fontFamily: root.fontFamily
                                    enabled: !root.busy
                                    onClicked: {
                                        var on = net.modelData.allowManaged === false;
                                        root.runAction(["set", net.modelData.id, "allowManaged=" + (on ? "1" : "0")],
                                            (on ? "Connected " : "Disconnected ") + net.modelData.id);
                                    }
                                }
                                Button {
                                    text: "Leave"
                                    fontFamily: root.fontFamily
                                    enabled: !root.busy
                                    onClicked: root.runAction(["leave", net.modelData.id], "Left " + net.modelData.id)
                                }
                            }
                        }

                        Rectangle {
                            width: parent.width
                            height: 1
                            color: Util.alpha(root.fg, 0.12)
                        }
                    }
                }

                // ---- join ----
                Row {
                    width: parent.width
                    spacing: Style.space(6)
                    TextField {
                        id: joinField
                        width: parent.width - joinBtn.width - parent.spacing
                        placeholderText: "Network ID (16 hex digits)"
                        font.family: root.fontFamily
                        maximumLength: 16
                        validator: RegularExpressionValidator { regularExpression: /[0-9a-fA-F]{0,16}/ }
                        onAccepted: joinBtn.clicked()
                        Keys.onEscapePressed: { joinField.focus = false; keys.forceActiveFocus(); }
                    }
                    Button {
                        id: joinBtn
                        anchors.verticalCenter: joinField.verticalCenter
                        text: "Join"
                        fontFamily: root.fontFamily
                        enabled: !root.busy && joinField.text.length === 16
                        onClicked: {
                            if (joinField.text.length !== 16) return;
                            root.runAction(["join", joinField.text.toLowerCase()], "Joined " + joinField.text);
                            joinField.text = "";
                        }
                    }
                }

                Text {
                    width: parent.width
                    visible: root.flashText !== ""
                    text: root.flashText
                    wrapMode: Text.Wrap
                    color: Color.accent
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                }
            }
        }
    }
}

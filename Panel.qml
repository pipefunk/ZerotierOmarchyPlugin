import QtQuick
import Quickshell.Io
import qs.Commons
import qs.Commons as Commons
import qs.Ui

// ZeroTier popup: node status, joined networks (status, IPs), join / leave.
// All data comes from `zerotier-cli -j`, which needs a readable auth token
// (see README: ~/.zeroTierOneAuthToken).
Panel {
    id: root
    moduleName: "io.github.pipefunk.zerotier"
    ipcTarget: "io.github.pipefunk.zerotier"
    manageIpc: false

    property var anchorItem: null
    property var hostWidget: null
    readonly property var barIdentity: hostWidget || root

    readonly property string fontFamily: bar ? bar.fontFamily : Style.font.family
    readonly property color fg: Commons.Color.popups.text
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
        if (errorText !== "") return strings.t("summary.unavailable");
        if (networks.length === 0) return strings.t("summary.noNetworks").arg(nodeStatusLabel());
        return strings.t("summary.connected").arg(okCount).arg(networks.length);
    }

    // Error kind from ingest(): "", "notInstalled", "token", "service", "other".
    property string errorKind: ""

    Translations { id: strings; directory: Qt.resolvedUrl("i18n") }

    function nodeStatusLabel() {
        if (nodeStatus === "ONLINE") return strings.t("node.status.online");
        if (nodeStatus === "OFFLINE") return strings.t("node.status.offline");
        if (nodeStatus === "TUNNELED") return strings.t("node.status.tunneled");
        return nodeStatus.toLowerCase();
    }
    // Raw zerotier-cli output is untrusted: it is only ever shown as plain text.
    readonly property string errorTitle: {
        if (errorKind === "notInstalled") return strings.t("error.notInstalled");
        if (errorKind === "token") return strings.t("error.token");
        if (errorKind === "service") return strings.t("error.service");
        if (errorKind === "timeout") return strings.t("error.timeout");
        return errorText;
    }
    readonly property string errorHint: {
        if (errorKind === "notInstalled") return strings.t("error.notInstalled.hint");
        if (errorKind === "token") return strings.t("error.token.hint");
        if (errorKind === "service") return strings.t("error.service.hint");
        return strings.t("error.other.hint");
    }

    function open() { controller.show(); refresh(); }
    function close() { controller.hide(); }
    function toggle() { opened ? close() : open(); }
    function switchPanel(direction) {
        if (bar && typeof bar.switchPanelFrom === "function")
            return bar.switchPanelFrom(barIdentity, direction);
        return false;
    }

    // Bounds for every ZeroTier process: output is capped at the source (head -c),
    // `timeout` ends a hung zerotier-cli, and the watchdogs below clear the busy
    // state even if a process never starts.
    function refresh() {
        if (readProc.running) return;
        readWatch.restart();
        readProc.running = true;
    }
    function readTimedOut() {
        readProc.running = false;
        root.networks = [];
        root.nodeStatus = "";
        root.errorText = strings.t("error.timeout");
        root.errorKind = "timeout";
    }

    function flash(msg) {
        root.flashText = msg;
        flashTimer.restart();
    }

    // zerotier-cli output is untrusted input: keep only well-formed, bounded
    // values before anything reaches the UI or a command line.
    function str(v, max) { return typeof v === "string" ? v.substring(0, max) : ""; }
    function sanitizeNetwork(n) {
        if (!n || typeof n !== "object" || !/^[0-9a-f]{16}$/.test(n.id || "")) return null;
        var addrs = [];
        var raw = Array.isArray(n.assignedAddresses) ? n.assignedAddresses : [];
        for (var i = 0; i < raw.length && addrs.length < 8; i++)
            if (typeof raw[i] === "string" && /^[0-9a-fA-F:.]{2,45}\/[0-9]{1,3}$/.test(raw[i])) addrs.push(raw[i]);
        var dev = str(n.portDeviceName, 32);
        return {
            id: n.id,
            name: str(n.name, 64),
            status: str(n.status, 32),
            type: str(n.type, 16),
            portDeviceName: /^[A-Za-z0-9._-]*$/.test(dev) ? dev : "",
            assignedAddresses: addrs,
            allowManaged: n.allowManaged !== false,
            allowGlobal: n.allowGlobal === true,
            allowDefault: n.allowDefault === true,
            allowDNS: n.allowDNS === true
        };
    }

    function ingest(out) {
        readWatch.stop();
        var failMsg = out;
        try {
            if (out.length > 400000) throw new Error("too large");
            // Output layout: <info>\n@@ztp@@\n<networks>\n@@ztp@@\n<info exit> <networks exit>
            var parts = out.split("\n@@ztp@@\n");
            if (parts.length !== 3) throw new Error("bad output");
            var codes = parts[2].trim().split(" ");
            if (codes[0] !== "0") { failMsg = parts[0]; throw new Error("info failed"); }
            if (codes[1] !== "0") { failMsg = parts[1]; throw new Error("listnetworks failed"); }
            var info = JSON.parse(parts[0]);
            var raw = JSON.parse(parts[1]);
            if (!info || typeof info !== "object" || !Array.isArray(raw)) throw new Error(out);
            var nets = [];
            for (var i = 0; i < raw.length && nets.length < 32; i++) {
                var n = sanitizeNetwork(raw[i]);
                if (n) nets.push(n);
            }
            root.nodeId = /^[0-9a-f]{10}$/.test(info.address || "") ? info.address : "";
            root.nodeStatus = !info.online ? "OFFLINE" : (info.tcpFallbackActive === true ? "TUNNELED" : "ONLINE");
            root.version = /^[0-9A-Za-z.-]{1,24}$/.test(info.version || "") ? info.version : "";
            nets.sort(function (a, b) { return (a.name || a.id).localeCompare(b.name || b.id); });
            root.networks = nets;
            root.errorText = "";
            root.errorKind = "";
        } catch (e) {
            var msg = failMsg.trim().substring(0, 400);
            root.networks = [];
            root.nodeStatus = "";
            if (msg === "") {
                root.errorText = strings.t("error.noResponse");
                root.errorKind = "other";
            } else {
                root.errorText = msg;
                if (/zerotier-cli.*(not found|no such file)/i.test(msg)) root.errorKind = "notInstalled";
                else if (/authtoken|authentication token|auth token/i.test(msg)) root.errorKind = "token";
                else if (/error connecting|connection refused|9993/i.test(msg)) root.errorKind = "service";
                else root.errorKind = "other";
            }
        }
    }

    function runAction(args, note) {
        if (actionProc.running) return;
        root.busy = true;
        actionProc.note = note;
        actionProc.command = ["bash", "-c",
            'set -o pipefail; timeout 10 zerotier-cli "$@" 2>&1 | head -c 4096', "bash"].concat(args);
        actionWatch.restart();
        actionProc.running = true;
    }

    function copy(text) {
        if (copyProc.running) return;
        copyProc.pendingText = text;
        copyProc.command = ["sh", "-c", 'command -v wl-copy >/dev/null 2>&1 && exec timeout 3 wl-copy -- "$1"', "sh", text];
        copyProc.running = true;
    }

    function statusColor(s, enabled) {
        if (enabled === false) return root.muted;
        if (s === "OK") return Commons.Color.accent;
        if (s === "ACCESS_DENIED" || s === "NOT_FOUND" || s === "PORT_ERROR" || s === "CLIENT_TOO_OLD")
            return Commons.Color.urgent;
        return root.muted;
    }
    function statusLabel(s, enabled) {
        if (enabled === false) return strings.t("network.status.disconnected");
        if (s === "OK") return strings.t("network.status.connected");
        if (s === "REQUESTING_CONFIGURATION") return strings.t("network.status.requesting");
        if (s === "ACCESS_DENIED") return strings.t("network.status.denied");
        if (s === "NOT_FOUND") return strings.t("network.status.notFound");
        return s;
    }
    function ipOnly(a) { var i = a.indexOf("/"); return i < 0 ? a : a.substring(0, i); }

    Timer {
        // Poll at the configured rate while the popup is open; when it is closed
        // only keep the bar icon fresh, at no faster than every 30 s.
        interval: Math.max(root.opened ? 3 : 30, +root.setting("refreshIntervalSec", 15)) * 1000
        running: true
        repeat: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
    Timer { id: flashTimer; interval: 2000; onTriggered: root.flashText = "" }

    Process {
        id: readProc
        command: ["bash", "-c",
            "set -o pipefail\n" +
            "a=$(timeout 5 zerotier-cli -j info 2>&1 | head -c 16384); ra=$?\n" +
            "b=$(timeout 5 zerotier-cli -j listnetworks 2>&1 | head -c 262144); rb=$?\n" +
            "printf '%s\\n@@ztp@@\\n%s\\n@@ztp@@\\n%s %s\\n' \"$a\" \"$b\" \"$ra\" \"$rb\""]
        stdout: StdioCollector { waitForEnd: true; onStreamFinished: root.ingest(text) }
    }

    // Watchdogs: a process that hangs or never starts must not leave the popup busy.
    Timer { id: readWatch; interval: 14000; onTriggered: root.readTimedOut() }
    Timer {
        id: actionWatch
        interval: 13000
        onTriggered: {
            actionProc.running = false;
            root.busy = false;
            root.flash(strings.t("error.timeout"));
            root.refresh();
        }
    }

    Process {
        id: copyProc
        property string pendingText: ""
        onExited: function (code) {
            root.flash(code === 0 ? strings.t("flash.copied").arg(pendingText) : strings.t("flash.noClipboard"));
        }
    }

    Process {
        id: actionProc
        property string note: ""
        stdout: StdioCollector { id: actionOut; waitForEnd: true }
        onExited: function (code) {
            actionWatch.stop();
            root.busy = false;
            var res = actionOut.text.trim();
            if (code !== 0)
                root.flash(res !== "" ? res.substring(0, 200) : strings.t("flash.failed"));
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
                                textFormat: Text.PlainText
                                text: "ZeroTier"
                                color: root.fg
                                font.family: root.fontFamily
                                font.pixelSize: Style.font.subtitle
                                font.bold: true
                            }
                            Text {
                                anchors.baseline: parent.children[0].baseline
                                visible: root.nodeStatus !== ""
                                textFormat: Text.PlainText
                                text: "— " + root.nodeStatusLabel()
                                color: root.nodeStatus === "OFFLINE" ? Commons.Color.urgent : root.muted
                                font.family: root.fontFamily
                                font.pixelSize: Style.font.caption
                            }
                        }
                        Text {
                            visible: root.nodeId !== ""
                            textFormat: Text.PlainText
                            text: strings.t("node.line").arg(root.nodeId) + (root.version !== "" ? "  ·  " + strings.t("node.version").arg(root.version) : "")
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
                        text: strings.t("refresh")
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
                        textFormat: Text.PlainText
                        text: root.errorTitle
                        color: Commons.Color.urgent
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.bodySmall
                    }
                    Text {
                        width: parent.width
                        wrapMode: Text.Wrap
                        textFormat: Text.PlainText
                        text: root.errorHint
                        color: root.muted
                        font.family: root.fontFamily
                        font.pixelSize: Style.font.caption
                    }
                }

                // ---- networks ----
                Text {
                    visible: root.errorText === "" && root.networks.length === 0
                    textFormat: Text.PlainText
                    text: strings.t("networks.none")
                    color: root.muted
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.bodySmall
                }

                Repeater {
                    model: root.networks

                    delegate: Column {
                        id: net
                        required property var modelData
                        property bool confirmLeave: false
                        property bool showOptions: false
                        Timer { id: confirmTimer; interval: 4000; onTriggered: net.confirmLeave = false }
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
                                        textFormat: Text.PlainText
                                        text: net.modelData.name && net.modelData.name !== ""
                                            ? net.modelData.name : strings.t("network.unnamed")
                                        color: root.fg
                                        font.family: root.fontFamily
                                        font.pixelSize: Style.font.body
                                        font.bold: true
                                    }
                                    Text {
                                        anchors.baseline: parent.children[1].baseline
                                        textFormat: Text.PlainText
                                        text: root.statusLabel(net.modelData.status, net.modelData.allowManaged)
                                        color: root.statusColor(net.modelData.status, net.modelData.allowManaged)
                                        font.family: root.fontFamily
                                        font.pixelSize: Style.font.caption
                                    }
                                }
                                Text {
                                    textFormat: Text.PlainText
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

                        Text {
                            visible: net.modelData.status === "OK" && net.modelData.allowManaged !== false
                                && (net.modelData.assignedAddresses || []).length === 0
                            leftPadding: Style.space(14)
                            textFormat: Text.PlainText
                            text: strings.t("network.noIp")
                            color: root.muted
                            font.family: root.fontFamily
                            font.pixelSize: Style.font.bodySmall
                        }

                        Repeater {
                            model: net.modelData.assignedAddresses || []
                            delegate: Text {
                                required property string modelData
                                leftPadding: Style.space(14)
                                textFormat: Text.PlainText
                                text: strings.t("address.copyHint").arg(modelData)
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

                        // Same four per-network switches as the Windows client.
                        Column {
                            width: parent.width
                            visible: net.showOptions
                            spacing: Style.space(2)
                            Repeater {
                                model: [
                                    { key: "allowManaged", label: "opt.managed" },
                                    { key: "allowGlobal", label: "opt.global" },
                                    { key: "allowDefault", label: "opt.default" },
                                    { key: "allowDNS", label: "opt.dns" }
                                ]
                                delegate: Toggle {
                                    required property var modelData
                                    width: parent.width
                                    label: strings.t(modelData.label)
                                    titleSize: Style.font.bodySmall
                                    fontFamily: root.fontFamily
                                    checked: net.modelData[modelData.key] === true
                                    onClicked: {
                                        if (root.busy) return;
                                        var on = net.modelData[modelData.key] !== true;
                                        root.runAction(["set", net.modelData.id, modelData.key + "=" + (on ? "1" : "0")],
                                            strings.t("flash.updated").arg(net.modelData.id));
                                    }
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
                                    text: strings.t("button.options")
                                    fontFamily: root.fontFamily
                                    onClicked: net.showOptions = !net.showOptions
                                }
                                Button {
                                    text: net.modelData.allowManaged === false ? strings.t("button.connect") : strings.t("button.disconnect")
                                    fontFamily: root.fontFamily
                                    enabled: !root.busy
                                    onClicked: {
                                        var on = net.modelData.allowManaged === false;
                                        root.runAction(["set", net.modelData.id, "allowManaged=" + (on ? "1" : "0")],
                                            strings.t(on ? "flash.connected" : "flash.disconnected").arg(net.modelData.id));
                                    }
                                }
                                Button {
                                    text: net.confirmLeave ? strings.t("button.leaveConfirm") : strings.t("button.leave")
                                    fontFamily: root.fontFamily
                                    enabled: !root.busy
                                    onClicked: {
                                        if (!net.confirmLeave) {
                                            net.confirmLeave = true;
                                            confirmTimer.restart();
                                            return;
                                        }
                                        net.confirmLeave = false;
                                        confirmTimer.stop();
                                        root.runAction(["leave", net.modelData.id], strings.t("flash.left").arg(net.modelData.id));
                                    }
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
                        placeholderText: strings.t("join.placeholder")
                        font.family: root.fontFamily
                        maximumLength: 16
                        validator: RegularExpressionValidator { regularExpression: /[0-9a-fA-F]{0,16}/ }
                        onAccepted: joinBtn.clicked()
                        Keys.onEscapePressed: { joinField.focus = false; keys.forceActiveFocus(); }
                    }
                    Button {
                        id: joinBtn
                        anchors.verticalCenter: joinField.verticalCenter
                        text: strings.t("button.join")
                        fontFamily: root.fontFamily
                        enabled: !root.busy && joinField.text.length === 16
                        onClicked: {
                            if (joinField.text.length !== 16) return;
                            root.runAction(["join", joinField.text.toLowerCase()], strings.t("flash.joined").arg(joinField.text));
                            joinField.text = "";
                        }
                    }
                }

                Text {
                    width: parent.width
                    visible: root.flashText !== ""
                    textFormat: Text.PlainText
                    text: root.flashText
                    wrapMode: Text.Wrap
                    color: Commons.Color.accent
                    font.family: root.fontFamily
                    font.pixelSize: Style.font.caption
                }
            }
        }
    }
}

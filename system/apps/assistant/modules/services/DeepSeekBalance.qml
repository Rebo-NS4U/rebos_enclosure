pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

// DeepSeek account balance shown in the assistant. The helper reads the API
// key from its private file and returns only the balance figures.
Singleton {
    id: root

    readonly property string scriptPath: Qt.resolvedUrl("../../scripts/deepseek_balance.py").toString().replace(/^file:\/\//, "")

    property string currency: ""
    property string total: ""
    property string granted: ""
    property bool available: true
    property bool loading: false
    property bool failed: false
    property string error: ""
    property double checkedAt: 0

    readonly property bool hasValue: total.length > 0
    readonly property string symbol: {
        switch (currency) {
        case "USD": return "$";
        case "CNY": return "¥";
        case "EUR": return "€";
        case "GBP": return "£";
        default: return currency.length > 0 ? currency + " " : "";
        }
    }
    readonly property string summary: hasValue ? symbol + total : ""
    readonly property string tooltipTitle: hasValue ? "DeepSeek balance" : "DeepSeek balance unavailable"
    readonly property string tooltipDescription: {
        let lines = [];
        if (hasValue) {
            let amount = currency + " " + total + " total";
            if (granted.length > 0 && Number(granted) > 0 && granted !== total)
                amount += " · " + currency + " " + granted + " granted";
            if (!available)
                amount += " · account unavailable";
            lines.push(amount);
        }
        if (failed)
            lines.push(error.length > 0 ? error : "Could not read the balance");
        if (loading)
            lines.push("Refreshing…");
        if (checkedAt > 0)
            lines.push("Checked " + new Date(checkedAt * 1000).toLocaleTimeString());
        lines.push("Click to refresh");
        return lines.join("\n");
    }

    function refresh() {
        if (!process.running)
            process.running = true;
    }

    Process {
        id: process
        command: ["python3", root.scriptPath]
        onRunningChanged: root.loading = running
        stdout: StdioCollector {
            id: output
        }
        onExited: exitCode => {
            let data = null;
            try {
                data = JSON.parse(output.text);
            } catch (e) {}
            if (exitCode !== 0 || !data || data.ok !== true) {
                root.failed = true;
                root.error = data && data.error ? String(data.error) : "Could not read the DeepSeek balance";
                return;
            }
            const info = (data.balances || [])[0];
            if (!info || !info.total) {
                root.failed = true;
                root.error = "DeepSeek returned no balance information";
                return;
            }
            root.failed = false;
            root.error = "";
            root.available = data.available !== false;
            root.currency = String(info.currency || "");
            root.total = String(info.total);
            root.granted = String(info.granted || "");
            root.checkedAt = Number(data.checkedAt || 0);
        }
    }

    Timer {
        interval: 300000
        repeat: true
        running: true
        triggeredOnStart: true
        onTriggered: root.refresh()
    }
}

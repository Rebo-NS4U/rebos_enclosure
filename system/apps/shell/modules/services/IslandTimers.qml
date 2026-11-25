pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root
    property var entries: StateService.get("islandTimers", [])
    property double now: Date.now()
    function save(items) {
        entries = items;
        StateService.set("islandTimers", items);
    }
    function cancel(id: int) {
        save(entries.filter(timer => timer.id !== id));
    }

    function start(minutes: int): bool {
        if (!StateService.initialized || minutes < 1 || minutes > 1440) return false;
        now = Date.now();
        const id = entries.reduce((largest, timer) => Math.max(largest, timer.id), 0) + 1;
        save(entries.concat([{id, minutes, end: now + minutes * 60000}])
                         .sort((a, b) => a.end - b.end));
        return true;
    }

    function remaining(end: double): string {
        const seconds = Math.max(0, Math.ceil((end - now) / 1000));
        return Math.floor(seconds / 60) + ":" + String(seconds % 60).padStart(2, "0");
    }

    Timer {
        interval: 250
        repeat: true
        running: root.entries.length > 0
        onTriggered: {
            root.now = Date.now();
            if (root.entries[0].end > root.now) return;
            const expired = root.entries.filter(t => t.end <= root.now);
            root.save(root.entries.filter(t => t.end > root.now));
            for (const t of expired)
                Notifications.notifyInternal({appName: "Timer", summary: t.minutes + " min timer finished"});
        }
    }

    IpcHandler {
        target: "timer"
        function start(minutes: int): bool { return root.start(minutes); }
    }
}

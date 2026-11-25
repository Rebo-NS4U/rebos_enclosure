pragma Singleton
import QtQuick
import Quickshell

Singleton {
    id: root
    property var events: StateService.get("calendarAgenda", [])
    function save(items) {
        events = items;
        StateService.set("calendarAgenda", items);
    }
    function add(title: string, when: date): bool {
        const time = when.getTime();
        if (!StateService.initialized || !title.trim() || !(time > Date.now())) return false;
        save(events.concat([{title: title.trim(), time}]).sort((a, b) => a.time - b.time));
        return true;
    }
    Timer {
        running: StateService.initialized && root.events.length > 0
        interval: 1000
        repeat: true
        onTriggered: {
            const now = Date.now();
            if (root.events[0].time > now) return;
            const due = root.events.filter(event => event.time <= now);
            root.save(root.events.filter(event => event.time > now));
            for (const event of due)
                Notifications.notifyInternal({appName: "Calendar", summary: event.title});
        }
    }
}

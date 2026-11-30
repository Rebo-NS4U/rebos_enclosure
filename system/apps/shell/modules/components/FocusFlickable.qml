pragma ComponentBehavior: Bound

import QtQuick

Flickable {
    id: root

    clip: true

    Connections {
        target: root.Window.window ?? null

        function onActiveFocusItemChanged() {
            const focused = root.Window.window.activeFocusItem;
            if (!root.interactive || !focused)
                return;

            let parentItem = focused.parent;
            while (parentItem && parentItem !== root.contentItem)
                parentItem = parentItem.parent;
            if (!parentItem)
                return;

            const top = focused.mapToItem(root, 0, 0).y;
            const bottom = top + focused.height;
            if (top < 0)
                root.contentY = Math.max(root.originY, root.contentY + top);
            else if (bottom > root.height)
                root.contentY = Math.min(root.originY + root.contentHeight - root.height,
                                         root.contentY + bottom - root.height);
        }
    }
}

pragma Singleton
pragma ComponentBehavior: Bound

import QtQuick
import TheLine.Ui
import Quickshell
import Quickshell.Io
import Quickshell.Services.Notifications

// The notification daemon (org.freedesktop.Notifications), the store and the toast timing.
// Low urgency: the pulse only, no toast. Critical: the toast stays twice as long.
// If another daemon already owns the bus name (Sleex while testing), only `push` from IPC works.
Singleton {
    id: root

    property var list: []           // newest first, {id, app, title, body, time, read, urgency, ref}
    property var toast: null        // the notification shown in the clock tile, or null
    property var lastToast: null    // kept so the toast text can fade out
    property bool dnd: false
    // Do not disturb: the button, or the schedule (Settings > Notifications).
    readonly property bool quiet: dnd || (Config.dndScheduled && Config.within(Config.dndFrom, Config.dndTo, Time.now))
    property var _pending: null
    property int _seq: 0

    readonly property int unread: list.filter(n => !n.read).length

    // What the daemon's Notification object is, to dismiss it: a notification from the bus, not a string (the welcome's
    // demo card passes a word) or nothing.
    function drop(n) {
        if (typeof n?.ref?.dismiss === "function")
            n.ref.dismiss();
    }

    // urgency: 0 low, 1 normal, 2 critical. ref: the daemon's Notification object, if it came from the bus.
    // transient: shown, but not kept in the list.
    function push(app, title, body, urgency, ref, transient) {
        const n = {
            id: ++_seq,
            app: app,
            title: title,
            body: body,
            time: Qt.formatDateTime(new Date(), "HH:mm"),
            read: UiState.openPanel === "tc",
            urgency: urgency ?? 1,
            ref: ref ?? null
        };
        if (transient) {
            drop(n);
        } else {
            // the daemon keeps a notification until it is told: the ones pushed out of the list are let go
            const all = [n].concat(list);
            for (const old of all.slice(20))
                drop(old);
            list = all.slice(0, 20);
        }
        remember(app);
        // muted apps go to the list silently; urgent ones get through do not disturb unless that is turned off
        const muted = (Config.notifMuted ?? []).indexOf(app) >= 0;
        const hushed = quiet && !(n.urgency === 2 && Config.dndUrgent);
        const toastable = n.urgency > 0 && !muted && !hushed && UiState.openPanel !== "tc";
        _pending = toastable ? n : null;
        // (a muted app or do not disturb makes no pulse either: the list is all they do)
        if (!muted && !hushed)
            LineState.pulse(toastable && toast === null, n.urgency === 2 ? Theme.error : Theme.accent);
        if (n.urgency === 2 && toastable)
            LineState.flash(Theme.error, 2);
        if (toastable)
            showDelay.restart();
    }

    // Every app that ever sent a notification, for Settings > Notifications to mute
    // (~/.local/state/the-line/notif-apps.json).
    function remember(app) {
        let known = [];
        try {
            known = JSON.parse(seen.text() || "[]");
        } catch (e) {}
        if (app === "" || known.indexOf(app) >= 0)
            return;
        seen.setText(JSON.stringify(known.concat([app]).sort()));
    }

    FileView {
        id: seen
        path: Quickshell.env("HOME") + "/.local/state/the-line/notif-apps.json"
        blockLoading: true
        printErrors: false
    }

    function markAllRead() {
        if (unread === 0)
            return;
        list = list.map(n => Object.assign({}, n, { read: true }));
    }

    function clear() {
        for (const n of list)
            drop(n);
        list = [];
    }

    // A click on a card: the notification's default action if it has one, then it goes away.
    function activate(id) {
        const n = list.find(x => x.id === id);
        if (!n)
            return;
        const action = n.ref?.actions?.find(a => a.identifier === "default");
        if (action)
            action.invoke();
        else
            drop(n);
        list = list.filter(x => x.id !== id);
        UiState.close();
    }

    // Swiped away in the list: gone without its action, and the panel stays open.
    function dismiss(id) {
        const n = list.find(x => x.id === id);
        if (!n)
            return;
        drop(n);
        list = list.filter(x => x.id !== id);
    }

    // The daemon's notification was replaced by the same app (a progress, a track): its text is the new one.
    function refresh(ref) {
        const same = x => x?.ref === ref;
        const fresh = n => Object.assign({}, n, { title: ref.summary, body: ref.body });
        list = list.map(n => same(n) ? fresh(n) : n);
        if (same(toast))
            toast = fresh(toast);
        if (same(lastToast))
            lastToast = fresh(lastToast);
    }

    // The first cards of the list as a model of their own: a change in the list keeps the cards that stay, so one being
    // swiped is not rebuilt under the finger, and one swiped away doesn't come back for a moment.
    readonly property int cardCount: 4
    property alias cards: cardModel
    ListModel {
        id: cardModel
    }
    function syncCards() {
        const want = list.slice(0, cardCount);
        for (let i = cardModel.count - 1; i >= 0; i--) {
            if (!want.some(n => n.id === cardModel.get(i).nid))
                cardModel.remove(i);
        }
        want.forEach((n, i) => {
            const row = { nid: n.id, app: n.app, title: n.title, body: n.body, time: n.time, read: n.read, urgency: n.urgency };
            let at = -1;
            for (let k = 0; k < cardModel.count; k++) {
                if (cardModel.get(k).nid === n.id)
                    at = k;
            }
            if (at < 0) {
                cardModel.insert(i, row);
            } else {
                if (at !== i)
                    cardModel.move(at, i, 1);
                cardModel.set(i, row);
            }
        });
    }
    onListChanged: syncCards()

    function forget(ref) {
        list = list.filter(x => x.ref !== ref);
    }

    // Who has the notification service on the bus. A notification sent while the shell wasn't there yet (a restart takes a
    // second) makes D-Bus start another daemon (mako, dunst) that then keeps the name for the whole session, and nothing
    // would show here, with no word of why.
    Process {
        id: ownerCheck
        command: ["sh", "-c", "pid=$(dbus-send --session --dest=org.freedesktop.DBus --print-reply /org/freedesktop/DBus "
            + "org.freedesktop.DBus.GetConnectionUnixProcessID string:org.freedesktop.Notifications 2>/dev/null | awk '/uint32/ { print $2 }'); "
            + "[ -n \"$pid\" ] && cat \"/proc/$pid/comm\""]
        stdout: StdioCollector {
            onStreamFinished: {
                const owner = text.trim();
                if (owner !== "" && owner !== "qs" && owner !== "quickshell")
                    LineState.alert("Notifications", owner + " has the notification service", Theme.error, 3);
            }
        }
    }
    Timer {
        running: true
        interval: 6000
        onTriggered: ownerCheck.running = true
    }

    NotificationServer {
        keepOnReload: true
        bodySupported: true
        bodyMarkupSupported: false
        actionsSupported: true
        persistenceSupported: true

        onNotification: notification => {
            notification.tracked = true;
            notification.closed.connect(() => root.forget(notification));
            const urgency = notification.urgency === NotificationUrgency.Critical ? 2 : (notification.urgency === NotificationUrgency.Low ? 0 : 1);
            notification.summaryChanged.connect(() => root.refresh(notification));
            notification.bodyChanged.connect(() => root.refresh(notification));
            root.push(notification.appName || "notification", notification.summary, notification.body, urgency, notification, notification.transient);
        }
    }

    Connections {
        target: UiState

        function onOpenPanelChanged() {
            if (UiState.openPanel === "tc") {
                root.markAllRead();
                holdTimer.stop();
                root.toast = null;
            }
        }
    }

    // The pulse draws the tile's outline first; the tile grows into it once the dashes reach the bottom corners.
    Timer {
        id: showDelay
        interval: LineState.tileDelay
        onTriggered: {
            if (UiState.openPanel === "tc" || !root._pending)
                return;
            root.toast = root._pending;
            root.lastToast = root._pending;
            holdTimer.interval = root._pending.urgency === 2 ? Anim.toastHold * 2 : Anim.toastHold;
            holdTimer.restart();
        }
    }

    Timer {
        id: holdTimer
        onTriggered: root.toast = null
    }
}

pragma Singleton

import QtQuick
import TheLine.Ui
import Quickshell
import Quickshell.Io
import Quickshell.Services.Pam

// The lock screen's state (modules/lock). lock(): every screen is captured first (uncompressed, ~70 ms), so the lock
// can start from what was on it, then the session lock is taken. PAM runs as soon as it is up: with face sign-in on, howdy tries
// first and says so; then it asks for the password, typed on the line.
//   phase  ""  →  "locking" (the line glides down)  →  "locked"  →  "unlocking" (accent fills the line)  →  ""
// A face or a fingerprint first, only when asked for in this lock (a button on the lock screen, Tab: every lock starts
// with it off, so the camera isn't lit the moment the screen locks): the lock then asks PAM with the
// stack "the-line" (session/the-line-pam), three runs at most per lock, after that "the-line-password": the password only.
// While locked, $XDG_RUNTIME_DIR/the-line/locked exists: a shell that starts again after a crash locks again at once
// (Hyprland keeps the session locked meanwhile: misc:allow_session_lock_restore).
Singleton {
    id: root

    property bool locked: false
    property string phase: ""
    property string buffer: ""
    // Typed while PAM thinks about the password just sent (after a wrong one it waits about two seconds before it says
    // so): kept, and it is the start of the next try.
    property string queued: ""
    readonly property int maxLength: 256
    property int refusedLength: 0     // how long the refused password was, for the ticks to drain
    property string message: ""       // from PAM (howdy: "Identifying you…"), or after a failure
    property bool messageIsError: false
    property int failures: 0
    property bool waiting: false      // the password is out, PAM hasn't answered yet
    // Bumped at each wrong password, for the surfaces to drain their ticks and shake the line.
    property int refused: 0
    // Seconds before a test lock opens by itself (lockTest); 0 = a real lock.
    property int testSeconds: 0

    // Face / fingerprint. bioKinds: what the stack can try (["face"], ["fingerprint"], both), read from
    // session/the-line-pam; bioTries: runs this lock that tried it; the third is the last.
    // The PAM services: the root-owned ones of install.sh (/etc/pam.d/the-line-lock, the-line-lock-bio), or, where those are
    // missing, the fallback stacks session/the-line-pam writes in the user's folder (the same folder it writes to).
    readonly property string pamDir: (Quickshell.env("XDG_CONFIG_HOME") || Quickshell.env("HOME") + "/.config") + "/the-line/pam"
    property bool systemStack: false
    property bool probed: false      // session/the-line-pam has said which of the two it is
    property int probeWaits: 0
    readonly property string passwordService: systemStack ? "the-line-lock" : "the-line-password"
    readonly property string bioService: systemStack ? "the-line-lock-bio" : "the-line"
    readonly property int bioMax: 3
    property var bioKinds: []
    property int bioTries: 0
    property bool restarting: false
    property bool asked: false       // the run going now has asked for a response (a stack that fails before asking is broken)
    property int troubles: 0         // PAM runs in a row that did not start, broke off, or failed without asking
    property bool bioRun: false      // the run going now tries it
    readonly property bool bioAvailable: bioKinds.length > 0
    property bool bioArmed: false    // asked for in this lock; off again at every lock
    readonly property bool bioOn: bioArmed && bioAvailable
    // the three tries are used up (the third one, while it runs, still counts as a try)
    readonly property bool bioSpent: bioOn && bioTries >= bioMax && !bioRun
    readonly property string bioName: bioKinds.join(" or ")

    readonly property string stateDir: Quickshell.env("XDG_RUNTIME_DIR") + "/the-line"
    readonly property string marker: stateDir + "/locked"
    readonly property string captureDir: stateDir + "/lock-capture"

    // The capture of a screen taken just before locking ("" when there is none).
    property var captured: ({})

    function captureOf(screen) {
        return captured[screen] ? "file://" + captureDir + "/" + screen + ".ppm" : "";
    }

    // A lock is on its way (the capture runs): another request has nothing to add.
    property bool pending: false

    function lock() {
        if (locked || pending)
            return;
        probe();   // the next lock sees what is set up by then
        testSeconds = 0;
        if (capture.running) {
            // an earlier capture never finished: the screen locks without one rather than not at all
            captured = {};
            engage();
            return;
        }
        pending = true;
        capture.screens = Quickshell.screens.map(s => s.name);
        capture.running = true;
        captureTimeout.restart();
    }

    function lockTest(seconds) {
        // development only: it opens a lock by itself, and must never reach a real one
        if (Quickshell.env("THE_LINE_DEV") !== "1" || locked || pending)
            return;
        lock();
        testSeconds = Math.max(5, seconds);
    }

    // After the capture (or without it, if it is slow: before a suspend there is no time to wait).
    function engage() {
        if (locked)
            return;
        pending = false;
        captureTimeout.stop();
        buffer = "";
        message = "";
        messageIsError = false;
        failures = 0;
        bioTries = 0;
        bioArmed = false;
        waiting = false;
        phase = "locking";
        queued = "";
        locked = true;
        Quickshell.execDetached(["sh", "-c", "mkdir -p \"$1\" && : > \"$2\"", "sh", stateDir, marker]);
        startPam.restart();
        if (testSeconds > 0)
            testTimer.restart();
    }

    // The compositor ended the lock without us asking (another locker holds the session, it refused ours): this is not
    // locked any more, and must not go on thinking so (tiles folded, PAM asking, lock() doing nothing).
    function compositorEnded() {
        if (!locked)
            return;
        restarting = true;
        if (pam.active)
            pam.abort();
        bioWatch.stop();
        release.stop();
        releaseLate.stop();
        testTimer.stop();
        startPam.stop();
        locked = false;
        phase = "";
        buffer = "";
        queued = "";
        waiting = false;
        pending = false;
        UiState.unlocking = false;
        Quickshell.execDetached(["sh", "-c", "rm -f \"$1\" \"$2\"/*.ppm", "sh", marker, captureDir]);
        LineState.alert("Lock ended", "the compositor ended the lock", Theme.error, 3);
    }

    function type(text) {
        if (phase === "unlocking")
            return;
        if (waiting) {
            if (!bioRun && buffer.length + queued.length < maxLength)
                queued += text;
            return;
        }
        if (buffer.length >= maxLength)
            return;
        buffer += text;
        if (messageIsError) {
            message = "";
            messageIsError = false;
        }
    }

    function erase(all) {
        if (phase === "unlocking")
            return;
        if (waiting) {
            if (!bioRun)
                queued = all ? "" : queued.slice(0, -1);
            return;
        }
        buffer = all ? "" : buffer.slice(0, -1);
    }

    function submit() {
        if (phase === "unlocking" || waiting || buffer === "")
            return;
        if (pam.responseRequired) {
            waiting = true;
            pam.respond(buffer);
        } else {
            // howdy still looking: the password waits for PAM's question (pamMessage below)
            waiting = true;
        }
    }

    // The way out (PAM said yes): the surfaces fill the line, then the curtain takes over (UnlockCurtain).
    function succeed() {
        waiting = false;
        bioWatch.stop();
        phase = "unlocking";
        testTimer.stop();
        release.restart();
    }

    // The lock is let go once the shell's own surface draws the same frame under it (UnlockCurtain).
    Timer {
        id: release
        interval: Anim.d(420)
        onTriggered: {
            UiState.unlocking = true;
            releaseLate.restart();
        }
    }
    Timer {
        id: releaseLate
        interval: 60
        onTriggered: {
            root.locked = false;
            root.phase = "";
            root.buffer = "";
            root.queued = "";
            // the marker, and the pictures of every screen taken for the lock: nothing of them stays in the runtime folder
            Quickshell.execDetached(["sh", "-c", "rm -f \"$1\" \"$2\"/*.ppm", "sh", root.marker, root.captureDir]);
        }
    }

    Timer {
        id: testTimer
        interval: root.testSeconds * 1000
        onTriggered: {
            if (pam.active)
                pam.abort();
            root.succeed();
        }
    }

    // The button on the lock screen (and Tab): face / fingerprint on or off, for this lock. The run that is going is ended
    // and a new one started with the other stack. Turning it on gives the three tries back.
    function toggleBiometrics() {
        if (!bioAvailable || (waiting && !bioRun) || phase === "unlocking")
            return;
        bioArmed = !bioArmed;
        bioTries = 0;
        message = "";
        messageIsError = false;
        restart();
    }

    // PAM didn't start, broke off, or refused without asking anything (not a wrong password): try again, slower each time
    // (a broken stack used to be asked 20 times a second, for ever), the password alone once the biometric stack is
    // the likelier culprit, and ask session/the-line-pam again which services there are.
    function pamTrouble() {
        waiting = false;
        troubles++;
        if (bioRun && troubles >= 2)
            bioTries = bioMax;
        bioRun = false;
        bioWatch.stop();
        if (message === "" || !messageIsError)
            message = "the password check isn't answering, trying again";
        messageIsError = true;
        probed = false;
        probeWaits = 0;
        probe();
        if (locked) {
            startPam.interval = Math.min(5000, 250 * (1 << Math.min(troubles, 5)));
            startPam.restart();
        }
    }

    // A face or a fingerprint that gets no answer (fprintd waits 30 s, howdy its own time): the password alone after 20 s.
    Timer {
        id: bioWatch
        interval: 20000
        onTriggered: {
            if (!root.bioRun || !pam.active)
                return;
            root.bioTries = root.bioMax;
            root.message = root.bioName + " · no answer · password only";
            root.messageIsError = false;
            root.restart();
        }
    }

    function restart() {
        if (!locked)
            return;
        restarting = true;
        if (pam.active)
            pam.abort();
        startPam.interval = 150;
        startPam.restart();
    }

    Timer {
        id: startPam
        interval: 50
        onTriggered: {
            startPam.interval = 50;
            root.restarting = false;
            if (!root.locked || pam.active)
                return;
            // which services to ask isn't known until the script has answered (a lock after a crash starts at once)
            if (!root.probed && root.probeWaits++ < 40) {
                startPam.restart();
                return;
            }
            // the stack is picked here, once, not bound: counting this run must not change what it runs with
            const withBio = root.bioOn && root.bioTries < root.bioMax;
            root.bioRun = withBio;
            pam.config = withBio ? root.bioService : root.passwordService;
            if (withBio) {
                root.bioTries++;
                root.message = root.bioName + " · try " + root.bioTries + " of " + root.bioMax;
                root.messageIsError = false;
            }
            root.asked = false;
            pam.start();
            // a service that isn't there is not started, and says nothing
            if (!pam.active)
                root.pamTrouble();
            else if (withBio)
                bioWatch.restart();
        }
    }

    Timer {
        id: settle
        interval: Anim.d(900)
        running: root.phase === "locking"
        onTriggered: if (root.phase === "locking") root.phase = "locked"
    }

    PamContext {
        id: pam

        // the system's services, or the fallback stacks of session/the-line-pam (the service is set at each start, see startPam)
        configDirectory: root.systemStack ? "/etc/pam.d" : root.pamDir
        config: "the-line-password"

        onPamMessage: {
            root.troubles = 0;
            if (responseRequired) {
                root.asked = true;
                // a password typed while howdy was still looking goes out now
                if (root.waiting && root.buffer !== "")
                    respond(root.buffer);
                return;
            }
            root.message = message;
            root.messageIsError = messageIsError;
        }
        onCompleted: result => {
            if (root.restarting)
                return;
            bioWatch.stop();
            if (result === PamResult.Success) {
                root.succeed();
                return;
            }
            if (!root.asked) {
                root.pamTrouble();
                return;
            }
            root.troubles = 0;
            root.waiting = false;
            root.failures++;
            root.refusedLength = root.buffer.length;
            root.buffer = root.queued;
            root.queued = "";
            root.bioRun = false;
            root.message = root.bioSpent ? "not this one · password only from here" : "not this one";
            root.messageIsError = true;
            root.refused++;
            if (root.locked)
                startPam.restart();
        }
        onError: err => {
            if (root.restarting)
                return;
            bioWatch.stop();
            root.pamTrouble();
        }
    }

    Process {
        id: capture

        property var screens: []

        command: ["sh", "-c", "mkdir -p -m 700 \"$1\" && : > \"$2\" && rm -f \"$1\"/*.ppm; d=$1; shift 2; for o; do timeout -k 0.5 1 grim -t ppm -o \"$o\" \"$d/$o.ppm\" & done; wait",
            "sh", root.captureDir, root.marker].concat(screens)
        onExited: {
            // a capture that ends after the lock engaged without it (or after the unlock) must not lock again
            if (!root.pending)
                return;
            const c = {};
            for (const s of capture.screens)
                c[s] = true;
            root.captured = c;
            root.engage();
        }
    }
    Timer {
        id: captureTimeout
        interval: 250
        onTriggered: {
            capture.running = false;
            root.captured = {};
            root.engage();
        }
    }

    // Asks session/the-line-pam which PAM services to use and what the biometric one can try (its `# the-line: face` lines).
    function probe() {
        if (!probeProc.running)
            probeProc.running = true;
    }

    Component.onCompleted: probe()

    Process {
        id: probeProc
        command: [Config.session("the-line-pam")]
        stdout: StdioCollector {
            onStreamFinished: {
                const kinds = [];
                let system = false;
                for (const line of text.split("\n")) {
                    const m = line.match(/^#\s*the-line:\s*(\w+)/);
                    if (!m)
                        continue;
                    if (m[1] === "system")
                        system = true;
                    else if (m[1] !== "legacy" && kinds.indexOf(m[1]) < 0)
                        kinds.push(m[1]);
                }
                root.bioKinds = kinds;
                root.systemStack = system;
                root.probed = true;
            }
        }
        onExited: root.probed = true
    }

    // Locked when the shell went down: lock again at once (no capture: the screens show the old lock's frame).
    Process {
        running: true
        command: ["test", "-e", root.marker]
        onExited: code => {
            if (code === 0) {
                root.captured = {};
                root.engage();
            }
        }
    }
}

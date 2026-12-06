import QtQuick
import Quickshell
import qs.services

// The launcher's model (the top-left tile grown into the launcher, WorkspaceTile): what is typed, what it finds, the
// rows as drawn (headings between kinds), and what Enter, Tab and the arrows do. The query lives in UiState, so IPC can
// open the launcher with a search typed in.
QtObject {
    id: root

    required property string screenName
    property bool active: false   // the launcher is open on this screen

    onQueryChanged: selected = 0

    // Launcher state. The query lives in UiState so IPC can open the launcher with a search typed in.
    // A first character can narrow it to one kind of result (`prefixes`; "?" lists them).
    readonly property string query: UiState.launcherQuery
    property int selected: 0
    readonly property int maxRows: 9
    readonly property var prefixes: [
        { p: "=", name: "Calculate", about: "= 2^10, = 5 mi to km, = sqrt(2)" },
        { p: ">", name: "Run in a terminal", about: "> htop" },
        { p: ":", name: "The Line's shortcuts", about: ": clipboard, : visualiser" },
        { p: "/", name: "A settings section", about: "/ wifi, / keyboard" },
        { p: "?", name: "These prefixes", about: "" }
    ]
    readonly property string prefix: {
        const c = query.replace(/^\s+/, "").charAt(0);
        return c !== "" && prefixes.some(x => x.p === c) ? c : "";
    }
    readonly property string rest: prefix !== "" ? query.replace(/^\s+/, "").slice(1).trim() : query.trim()
    readonly property var egg: active && (prefix === "" || prefix === ">") ? Eggs.command(rest) : null
    readonly property bool showCalc: active && (prefix === "" || prefix === "=") && Calc.result !== ""
    // "wifi", "keyboard", "night": the settings app's sections, after the apps (two at most; every one with "/").
    readonly property var sections: !active ? [] : prefix === "/" ? SettingsSections.find(rest)
        : prefix === "" ? SettingsSections.search(query).slice(0, 2) : []
    // The shell's own tools: a few under the apps, all of them with ":".
    readonly property var tools: !active ? [] : prefix === ":" ? Tools.search(rest, maxRows)
        : prefix === "" ? Tools.search(query, query.trim() === "" ? 4 : 2) : []
    readonly property var apps: !active || prefix !== "" || egg ? [] : Apps.search(query, Math.max(2, maxRows - (showCalc ? 1 : 0) - sections.length - tools.length))
    readonly property bool showRun: !egg && ((prefix === ">" && rest !== "")
        || (prefix === "" && query.trim() !== "" && apps.length === 0 && sections.length === 0 && tools.length === 0 && !showCalc))
    readonly property var results: {
        if (prefix === "?")
            return prefixes.map(x => ({ kind: "prefix", prefix: x }));
        return (egg ? [{ kind: "egg", egg: egg }] : [])
            .concat(showCalc ? [{ kind: "calc" }] : [])
            .concat(showRun ? [{ kind: "run" }] : [])
            .concat(apps.map(a => ({ kind: "app", app: a })))
            .concat(sections.map(sec => ({ kind: "settings", section: sec })))
            .concat(tools.map(t => ({ kind: "tool", tool: t })))
            .slice(0, maxRows);
    }
    // The heading each result goes under; one is written where it changes.
    function heading(r) {
        return ({ calc: "CALC", run: "RUN", egg: "RUN", app: "APPS", settings: "SETTINGS", tool: "SHORTCUTS", prefix: "PREFIXES" })[r.kind] ?? "";
    }
    // The rows as drawn: a heading before each new kind, then the results (`ri`: index in results).
    readonly property var rows: {
        const out = [];
        let last = "";
        results.forEach((r, i) => {
            const h = heading(r);
            if (h !== last)
                out.push({ head: h });
            last = h;
            out.push({ ri: i });
        });
        if (out.length === 0)
            out.push({ head: prefix === ":" ? "SHORTCUTS" : prefix === "/" ? "SETTINGS" : "NOTHING FOUND" });
        return out;
    }
    readonly property real rowsH: rows.reduce((h, r) => h + (r.head !== undefined ? 24 : 32), 0)

    function move(delta) {
        if (results.length > 0)
            selected = (selected + delta + results.length) % results.length;
    }

    function activate(index) {
        const r = results[index];
        if (!r)
            return;
        if (r.kind === "prefix") {
            UiState.launcherQuery = r.prefix.p === "?" ? "" : r.prefix.p;
            return;
        }
        // closing empties the search (and the calculator's answer): read what it says first
        const here = screenName;
        const command = rest;
        if (r.kind === "calc")
            Calc.copy();
        UiState.close();
        if (r.kind === "app")
            Apps.launch(r.app);
        else if (r.kind === "settings")
            Quickshell.execDetached([Config.session("the-line-settings"), r.section.id]);
        else if (r.kind === "tool")
            r.tool.run(here);
        else if (r.kind === "egg")
            Eggs.run(r.egg, here);
        else if (r.kind === "run")
            Apps.runInTerminal(command);
    }

    function complete() {
        const r = results[selected];
        if (r?.kind === "app")
            UiState.launcherQuery = r.app.name;
        else if (r?.kind === "calc")
            UiState.launcherQuery = Calc.result;
        else if (r?.kind === "tool")
            UiState.launcherQuery = ": " + r.tool.name;
        else if (r?.kind === "prefix")
            UiState.launcherQuery = r.prefix.p;
    }
}

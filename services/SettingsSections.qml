pragma Singleton

import QtQuick
import Quickshell

// The settings app's sections, in the spine's order: read by the app (settings/services/Registry.qml) and by the
// launcher, which offers "Settings › Network" when you type "wifi". A section's words are searched too.
// `hidden`: the sections that are not on the spine, opened from their parent's page (Add-ons) and found by the searches:
// Kagemusha's, each add-on's that has settings (its manifest's `settings`, services/Addons.qml), and each tool's changelog.
Singleton {
    id: root

    readonly property var list: [
        { id: "network", name: "Network", keywords: "wifi wi-fi wireless ethernet internet connection", plan: "Wi-Fi networks, connect, forget, Ethernet" },
        { id: "bluetooth", name: "Bluetooth", keywords: "devices pair headphones", plan: "Scan, pair, connect, forget devices" },
        { id: "sound", name: "Sound", keywords: "audio volume speakers microphone output input", plan: "Output and input devices, per-app volume" },
        { id: "displays", name: "Displays", keywords: "monitor screen resolution scale refresh primary", plan: "Resolution, scale, position, primary screen" },
        { id: "input", name: "Input", keywords: "keyboard layout touchpad mouse tap natural scroll", plan: "Keyboard layout, touchpad speed, tap, natural scroll" },
        { id: "appearance", name: "Appearance", keywords: "theme look colour color accent wallpaper motion animation icons", plan: "Wallpaper, accent, icon theme, motion" },
        { id: "workspaces", name: "Workspaces", keywords: "workspace app rule floating sleeve", plan: "Bind an app to a workspace, remembered floating apps, Sleeve" },
        { id: "shortcuts", name: "Shortcuts", keywords: "keys keybinds bindings hotkeys", plan: "Every shortcut, edit app keys, rebind The Line's keys" },
        { id: "power", name: "Power & idle", keywords: "idle dim lock suspend sleep battery charge power button", plan: "Dim, lock and suspend times, power button, battery charge limit" },
        { id: "notifications", name: "Notifications", keywords: "dnd do not disturb toast", plan: "Do not disturb schedule, muted apps" },
        { id: "nightlight", name: "Night light", keywords: "blue light warm temperature evening", plan: "Temperature and schedule" },
        { id: "storage", name: "Storage", keywords: "disk drive space partition usage mount fstab", plan: "Disks and their partitions, what fills your home" },
        { id: "apps", name: "Default apps", keywords: "browser file manager terminal open with mime", plan: "Browser, file manager, terminal, viewers" },
        { id: "signin", name: "Sign-in", keywords: "howdy face fingerprint login password", plan: "Howdy face models, fingerprints" },
        { id: "system", name: "System", keywords: "hostname name date time timezone clock specifications hardware kernel", plan: "Computer name, date and time, time zone, specifications" },
        { id: "addons", name: "Add-ons", keywords: "addon add-on extension plugin install remove new community rinne kagemusha kokuin", plan: "Install, remove and set up The Line's add-ons" },
        { id: "line", name: "The Line", keywords: "shell bar line levels clipboard voice", plan: "Level steps, clipboard history, Kira's voice" },
        { id: "updates", name: "Updates", keywords: "update upgrade new version flux packages kernel base changelog what's new release notes", plan: "What there is to install, and what changed" },
        { id: "about", name: "About", keywords: "version credits author creator links github website", plan: "Version, what it runs on, who made it" }
    ]

    // Kira's own tools, each with its changelog: a page of its own under Updates. `addon`: only when it is installed.
    readonly property var tools: [
        { id: "the-line", name: "The Line", about: "This desktop: the line, its tiles and Settings" },
        { id: "flux", name: "flux", about: "Installs and updates everything" },
        { id: "base", name: "Kira base", about: "What starts the computer and keeps it running" },
        { id: "kernel", name: "Shinigami", about: "Kira's Linux kernel" },
        { id: "rinne", name: "Rinne", about: "Conway's Game of Life as a living wallpaper", addon: true },
        { id: "kagemusha", name: "Kagemusha", about: "A decoy screen", addon: true },
        { id: "kokuin", name: "Kokuin", about: "How this computer boots", addon: true }
    ]

    readonly property var hidden: tools.map(t => ({
        id: "changes:" + t.id, name: "What's new in " + t.name, parent: "updates", keywords: "changelog", plan: t.about
    })).concat([
        { id: "kagemusha", name: "Kagemusha", parent: "addons", keywords: "decoy screen bigger fake virtual resolution 2k 4k 5k evdi", plan: "A decoy screen: apps see a bigger one" }
    ]).concat(Addons.list.filter(m => m.settings).map(m => ({
        id: "addon:" + m.id, name: m.name ?? m.id, parent: "addons", keywords: "addon " + (m.settings.keywords ?? ""), plan: m.about ?? ""
    })))
    readonly property var all: list.concat(hidden)

    // Sections whose name or one of whose words starts with every word typed ("wifi", "key", "night li").
    function search(query) {
        const words = query.trim().toLowerCase().split(/\s+/).filter(w => w !== "");
        if (words.length === 0 || query.trim().length < 3)
            return [];
        return all.filter(s => {
            const all = (s.name + " " + s.keywords).toLowerCase().split(/[\s\-]+/);
            return words.every(w => all.some(a => a.startsWith(w)));
        });
    }

    // The launcher's "/" prefix: from the first letter, every section of the spine when nothing is typed (nine at most).
    function find(query) {
        const words = query.trim().toLowerCase().split(/\s+/).filter(w => w !== "");
        return (words.length === 0 ? list : all).filter(s => {
            const all = (s.name + " " + s.keywords).toLowerCase().split(/[\s\-]+/);
            return words.every(w => all.some(a => a.startsWith(w)));
        }).slice(0, 9);
    }
}

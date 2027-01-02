#!/bin/sh
# Installs The Line, the Quickshell desktop shell for Hyprland.
#
#   sudo ./install.sh               install (or update) system-wide, under /usr
#   sudo ./install.sh --dev         link /usr/share/the-line to this checkout instead: what you edit here is live
#   sudo ./install.sh --greeter     also put The Line's login screen first in greetd (Kira's start-greeter.sh)
#   sudo ./install.sh --ui=DIR      install The Line UI (the design language) from a checkout of github.com/shinigami-os/the-line-ui
#   ./install.sh --check            only look at what is installed and what is missing
#   sudo ./install.sh --uninstall   remove it (your ~/.config/the-line stays where it is)
#   DESTDIR=/tmp/pkg ./install.sh   install into a staging directory (packaging: no root, no checks)
#
#   --force                         go on even when a required program is missing
#
# The Line UI is a QML module of its own (TheLine.Ui, package kira-the-line-ui on Kira Linux). When it is not installed,
# a checkout of it next to this one (../the-line-ui, or THE_LINE_UI=DIR) is installed with the shell; --dev links it
# instead of copying it. It is shared with the other apps that draw with it, so --uninstall leaves it in place.
#
# Then log out and pick "The Line" in the login screen's session list.
set -eu

src="$(cd "$(dirname "$0")" && pwd)"
dest="${DESTDIR:-}"
share="$dest/usr/share"
bin="$dest/usr/bin"
tree="$share/the-line"
libexec="$dest/usr/libexec/the-line"

mode=install
greeter=
force=
ui=
for arg in "$@"; do
    case "$arg" in
    --dev) mode=dev ;;
    --check) mode=check ;;
    --uninstall) mode=uninstall ;;
    --greeter) greeter=1 ;;
    --force) force=1 ;;
    --ui=*) ui="${arg#--ui=}" ;;
    -h | --help) sed -n '2,17p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *) echo "unknown option: $arg (see --help)" >&2; exit 2 ;;
    esac
done

if [ -t 1 ]; then
    bold=$(printf '\033[1m'); dim=$(printf '\033[2m'); red=$(printf '\033[31m'); green=$(printf '\033[32m'); plain=$(printf '\033[0m')
else
    bold=; dim=; red=; green=; plain=
fi
say() { printf '%s\n' "$*"; }
step() { printf '%s%s%s\n' "$bold" "$*" "$plain"; }
die() { printf '%s%s%s\n' "$red" "$*" "$plain" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

# ------------------------------------------------------------------------------------------------ what it needs

# "program  what it is for", one per line. The names are the programs, not the packages: they differ per distribution.
required="qs           Quickshell 0.3 or later: the shell itself
Hyprland      the compositor (0.55 or later: the session's configuration is Lua)
start-hyprland  starts Hyprland for the session
dbus-run-session  the session bus
pipewire      audio
wireplumber   audio sessions
wpctl         volume keys (WirePlumber)
nmcli         Wi-Fi and networks (NetworkManager)
loginctl      lock, sleep, power
grim          screenshots, and the lock screen's first frame
wl-copy       clipboard (wl-clipboard)
cliphist      clipboard history
hypridle      idle: dim, lock, suspend
foot          the default terminal
python3       The Line's helper scripts
jq            the settings written into hypridle, keys, workspaces and input files (without it they are left as they are)"

recommended="brightnessctl  brightness keys, the screen backlight
playerctl     media keys
qalc          the launcher's calculator
cava          the music visualiser
qt6ct         icon themes in Qt apps
slurp         screenshots of an area
matugen       an accent taken from the wallpaper
mpv           thumbnails of video wallpapers"

optional="hyprsunset   night light
ddcutil       the brightness of external monitors
hyprpicker    the colour picker
flameshot     screenshots with annotations
wf-recorder   screen recording
tesseract     text from a screenshot (OCR)
python3-cv2    the QR code scanner (package py3-opencv)
sfdisk        changing partitions in Settings > Storage (with partx, e2fsprogs, and btrfs-progs, ntfsprogs, exfatprogs, dosfstools for those kinds)
yazi          the file manager in the terminal
voxel         the graphical file manager (package kira-voxel on Kira, github.com/AxOS-project/Voxel elsewhere)
howdy         face sign-in
fprintd-list  fingerprint sign-in
parec         the microphone test in Settings > Sound (pulseaudio-utils, libpulse)
cage          the login screen (greetd)"

version_of() { "$@" 2>/dev/null | grep -oE '[0-9]+\.[0-9]+(\.[0-9]+)?' | head -n1; }

# 0 when $1 (1.2.3) is at least $2 (1.2)
version_ge() {
    a_major=${1%%.*}; rest=${1#*.}; a_minor=${rest%%.*}
    b_major=${2%%.*}; rest=${2#*.}; b_minor=${rest%%.*}
    [ "$a_major" -gt "$b_major" ] || { [ "$a_major" -eq "$b_major" ] && [ "$a_minor" -ge "$b_minor" ]; }
}

missing_required=0

# A program on the PATH, or for what is not one: a Python module
present() {
    case "$1" in
    python3-cv2) python3 -I -c 'import cv2' 2>/dev/null ;;
    *) have "$1" ;;
    esac
}

# check <label> <list>: prints what is missing; counts the required ones
check_list() {
    label=$1
    list=$2
    found=0
    total=0
    lines=
    while IFS= read -r line; do
        [ -n "$line" ] || continue
        prog=${line%% *}
        total=$((total + 1))
        if present "$prog"; then
            found=$((found + 1))
        else
            lines="$lines
  $red-$plain $prog$dim  ${line#"$prog"}$plain"
            [ "$label" = required ] && missing_required=$((missing_required + 1))
        fi
    done <<EOF
$list
EOF
    printf '%s%-12s%s %d of %d found\n' "$bold" "$label" "$plain" "$found" "$total"
    [ -z "$lines" ] || printf '%s\n' "${lines#
}"
}

# Qt's QML import path: where The Line UI (TheLine/Ui) has to be
qml_dir() {
    qtpaths6 --query QT_INSTALL_QML 2>/dev/null || echo /usr/lib/qt6/qml
}

# a checkout of The Line UI to install from: --ui=DIR, THE_LINE_UI, or the one next to this checkout
ui_source() {
    for d in "$ui" "${THE_LINE_UI:-}" "$src/../the-line-ui"; do
        if [ -n "$d" ] && [ -f "$d/TheLine/Ui/qmldir" ]; then
            (cd "$d" && pwd)
            return 0
        fi
    done
    return 1
}

# The version a kit declares in its qmldir (singleton Version 1.N); a kit from before Version is 1.0.
kit_version() { # kit_version <the TheLine directory of a kit>
    v=$(sed -n 's/^singleton Version \([0-9][0-9]*\.[0-9][0-9]*\) .*/\1/p' "$1/Ui/qmldir" 2>/dev/null | head -n1)
    echo "${v:-1.0}"
}

# The kit version this shell asks for: its entry point's `import TheLine.Ui 1.N` (none: any kit will do).
ui_needed() {
    v=$(sed -n 's/^import TheLine\.Ui \([0-9][0-9]*\.[0-9][0-9]*\)$/\1/p' "$src/shell.qml" | head -n1)
    echo "${v:-1.0}"
}

# 0 when a kit is installed and the one in a checkout we can install from is newer
ui_outdated() {
    from_ui=$(ui_source) || return 1
    [ -f "$(qml_dir)/TheLine/Ui/qmldir" ] || return 1
    ! version_ge "$(kit_version "$(qml_dir)/TheLine")" "$(kit_version "$from_ui/TheLine")"
}

check_deps() {
    step "Checking what The Line needs"
    check_list required "$required"
    check_list recommended "$recommended"
    check_list optional "$optional"

    # The Line's design language, a QML module of its own (github.com/shinigami-os/the-line-ui)
    qml=$(qml_dir)
    if [ -f "$qml/TheLine/Ui/qmldir" ]; then
        have_ui=$(kit_version "$qml/TheLine")
        need_ui=$(ui_needed)
        if ui_outdated || { [ -n "$ui" ] && ui_source >/dev/null; }; then
            say "  ${dim}TheLine.Ui $have_ui is installed, and gets updated from $(ui_source)${plain}"
        elif ! version_ge "$have_ui" "$need_ui"; then
            if have flux; then
                hint="sudo flux install kira-the-line-ui"
            else
                hint="update the checkout of github.com/shinigami-os/the-line-ui next to this one, or --ui=DIR"
            fi
            say "  ${red}-${plain} TheLine.Ui$dim  $have_ui is installed, this shell needs $need_ui: $hint${plain}"
            missing_required=$((missing_required + 1))
        fi
    elif from=$(ui_source); then
        say "  ${dim}TheLine.Ui (the design language) is not installed yet: it will be from $from${plain}"
    else
        if have flux; then
            hint="sudo flux install kira-the-line-ui"
        else
            hint="git clone https://github.com/shinigami-os/the-line-ui next to this checkout (or --ui=DIR)"
        fi
        say "  ${red}-${plain} TheLine.Ui$dim  the design language: $hint${plain}"
        missing_required=$((missing_required + 1))
    fi
    # The native half (github.com/shinigami-os/the-line-core): the sampler of /proc and the sensors, the backlight and cava readers
    if [ ! -f "$qml/TheLine/Core/qmldir" ]; then
        if have flux; then
            hint="sudo flux install kira-the-line-core"
        else
            hint="build github.com/shinigami-os/the-line-core (cmake, see its README); with --dev, link its build/TheLine/Core into the-line-ui/TheLine/"
        fi
        say "  ${red}-${plain} TheLine.Core$dim  the native readers: $hint${plain}"
        missing_required=$((missing_required + 1))
    fi
    if have qs; then
        v=$(version_of qs --version)
        if [ -n "$v" ] && ! version_ge "$v" 0.3; then
            say "  ${red}-${plain} Quickshell $v is too old (0.3 or later)"
            missing_required=$((missing_required + 1))
        fi
    fi
    if have Hyprland; then
        v=$(version_of Hyprland --version)
        if [ -n "$v" ] && ! version_ge "$v" 0.55; then
            say "  ${red}-${plain} Hyprland $v is too old: the session's configuration is Lua (0.55 or later)"
            missing_required=$((missing_required + 1))
        fi
    fi
    if have fc-list; then
        fc-list : family | grep -qi raleway || say "  ${dim}no Raleway font: the shell falls back to a default one${plain}"
        fc-list : family | grep -qiE 'IBM Plex Mono|JetBrains Mono' || say "  ${dim}no IBM Plex Mono (or JetBrains Mono) font: figures and keys fall back to a default one${plain}"
    fi
    if ! python3 -I -c 'import PIL' 2>/dev/null; then
        say "  ${dim}python3 has no Pillow: The Line's cursor theme can't be drawn (the default cursors stay)${plain}"
    fi
    say "  ${dim}Qt Multimedia (the ffmpeg backend) is needed for video wallpapers, adw-gtk3 and Kvantum for other apps' colours${plain}"
    if have pacman; then
        say "  ${dim}Arch and AxOS: pacman -S hyprland pipewire pipewire-pulse wireplumber networkmanager wl-clipboard cliphist hypridle foot python python-pillow grim slurp brightnessctl playerctl libqalculate cava qt6ct matugen mpv qt6-multimedia-ffmpeg ttf-ibm-plex greetd cage jq; Quickshell, Voxel and the Raleway font from the AUR or the AxOS repository${plain}"
    fi
}

# ------------------------------------------------------------------------------------------------ what it puts where

# the runtime tree: what the shell, the session and the settings app read
runtime="shell.qml VERSION services modules settings greeter session assets cursor"

put() { # put <mode> <from> <to>
    install -Dm"$1" "$2" "$3"
}

# What the shell, the login screen and the root helper run must belong to root and be writable by nobody else: a copy
# made with cp -a would keep the checkout's owner, and a program of that user could then rewrite code that runs as root.
copy_tree() { # copy_tree <from> <to>
    cp -R "$1" "$2"
    chmod -R u=rwX,go=rX "$2"
}

# Puts the directory $1 where $2 is. With mv --exchange the two trade places in one step: a running shell sees the old tree or
# the new one, never none. Without it the old one is moved aside first (a moment with nothing there), then the new one in.
swap_dir() {
    if [ -d "$2" ] && [ ! -L "$2" ] && mv --exchange "$1" "$2" 2>/dev/null; then
        rm -rf "$1"   # (it holds the old one now)
    else
        rm -rf "$2.old"
        if [ -e "$2" ] || [ -L "$2" ]; then
            mv "$2" "$2.old"
        fi
        mv "$1" "$2"
        rm -rf "$2.old"   # (a link to a checkout from --dev: only the link goes)
    fi
}

install_tree() {
    step "Installing to ${tree#"$dest"}"
    mkdir -p "$share"
    if [ "$mode" = dev ]; then
        [ -L "$tree" ] || [ ! -e "$tree" ] || die "$tree is a real directory: remove it first (sudo rm -r $tree)"
        ln -sfn "$src" "$tree"
        say "  linked to $src"
        say "  ${dim}dev mode: the shell and the login screen run code from this checkout, for every user${plain}"
    else
        # the new tree is made beside the old one, then swapped in: a running shell never sees half of it
        rm -rf "$tree.new"
        mkdir "$tree.new"
        for item in $runtime; do
            copy_tree "$src/$item" "$tree.new/"
        done
        chmod 755 "$tree.new"
        # what a checkout holds besides the program: build output, caches, git's ignore lists
        rm -rf "$tree.new/cursor/build"
        find "$tree.new" \( -name .gitignore -o -name __pycache__ -o -name '*.pyc' \) -exec rm -rf {} + 2>/dev/null || true
        swap_dir "$tree.new" "$tree"
        say "  copied ($(cat "$src/VERSION" 2>/dev/null || echo '?'))"
    fi
}

# The Line UI, from a checkout: copied, or with --dev linked so that what is edited there is live too
install_ui() {
    qml=$(qml_dir)
    # (a link left by --dev is replaced by a copy: it points into a checkout; a kit older than the checkout's is updated)
    if [ -f "$qml/TheLine/Ui/qmldir" ] && [ -z "$ui" ] && { [ "$mode" = dev ] || [ ! -L "$qml/TheLine" ]; } && ! ui_outdated; then
        return 0
    fi
    from=$(ui_source) || return 0
    step "Installing The Line UI to $qml/TheLine"
    mkdir -p "$qml"
    if [ "$mode" = dev ] && { [ -L "$qml/TheLine" ] || [ ! -e "$qml/TheLine" ]; }; then
        ln -sfn "$from/TheLine" "$qml/TheLine"
        say "  linked to $from/TheLine"
    else
        rm -rf "$qml/TheLine.new"
        copy_tree "$from/TheLine" "$qml/TheLine.new"
        # TheLine.Core lives in the same directory: it stays (-L: a link into a build, from --dev, becomes a copy)
        if [ -d "$qml/TheLine/Core" ]; then
            rm -rf "$qml/TheLine.new/Core"
            cp -RL "$qml/TheLine/Core" "$qml/TheLine.new/Core"
            chmod -R u=rwX,go=rX "$qml/TheLine.new/Core"
        fi
        swap_dir "$qml/TheLine.new" "$qml/TheLine"
        say "  copied from $from"
    fi
}

install_files() {
    step "Installing the session, the settings app and the polkit policy"
    if [ "$mode" = dev ]; then
        mkdir -p "$bin"
        ln -sf "${tree#"$dest"}/session/the-line-session" "$bin/the-line-session"
    else
        put 755 "$src/session/the-line-session" "$bin/the-line-session"
    fi
    # the helper polkit runs as root is a copy of its own, root's, even in dev mode (its path is in the polkit policy)
    # and there twice: each name has its own polkit action (see the script)
    put 755 "$src/session/the-line-settings-helper" "$libexec/the-line-settings-helper"
    put 755 "$src/session/the-line-settings-helper" "$libexec/the-line-settings-admin"
    put 755 "$src/session/the-line-storage" "$libexec/the-line-storage"
    put 644 "$src/session/the-line.desktop" "$share/wayland-sessions/the-line.desktop"
    put 644 "$src/session/the-line-settings.desktop" "$share/applications/the-line-settings.desktop"
    put 644 "$src/session/the-line-session.target" "$dest/usr/lib/systemd/user/the-line-session.target"
    put 644 "$src/session/the-line-mimeapps.list" "$dest/etc/xdg/the-line-mimeapps.list"
    put 644 "$src/session/org.kira.the-line.settings.policy" "$share/polkit-1/actions/org.kira.the-line.settings.policy"

    # the settings app's icon, in the size it has
    icon="$src/assets/icons/the-line-settings.png"
    size=$(python3 -I -c 'import struct,sys; d=open(sys.argv[1],"rb").read(24); print(struct.unpack(">I",d[16:20])[0])' "$icon" 2>/dev/null || echo 256)
    put 644 "$icon" "$share/icons/hicolor/${size}x${size}/apps/the-line-settings.png"
    if [ -z "$dest" ]; then
        have gtk-update-icon-cache && gtk-update-icon-cache -q "$share/icons/hicolor" 2>/dev/null || true
        have update-desktop-database && update-desktop-database -q "$share/applications" 2>/dev/null || true
    fi
}

# The lock screen's PAM services, root's own (the old ones lived in the user's home, where anything running as the user
# could rewrite them). They ask the system's login stack when it has one (Debian: common-auth, Arch and Fedora:
# system-auth), so the machine's policy (lockout, SSSD, LDAP) applies to the lock too. -auth: no complaint in the log
# when howdy or fprintd isn't installed. A file an administrator edited (our first line removed) is left as it is.
pam_mark="Written by The Line"
write_pam() { # write_pam <name> <lines>
    f="$dest/etc/pam.d/$1"
    if [ -e "$f" ] && ! grep -q "$pam_mark" "$f"; then
        say "  $f is not ours, left as it is"
        return
    fi
    mkdir -p "$dest/etc/pam.d"
    printf '%s\n' "$2" > "$f.new" && chmod 644 "$f.new" && mv -f "$f.new" "$f"
}
install_pam() {
    step "Writing the lock screen's PAM services"
    if [ -e /etc/pam.d/common-auth ]; then
        auth="auth     include  common-auth"
        account="account  include  common-account"
    elif [ -e /etc/pam.d/system-auth ]; then
        auth="auth     include  system-auth"
        account="account  include  system-auth"
    else
        auth="auth     required  pam_unix.so"
        account="account  required  pam_unix.so"
    fi
    write_pam the-line-lock "# $pam_mark (install.sh). The lock screen asks for the password with the system's own stack.
$auth
$account"
    write_pam the-line-lock-bio "# $pam_mark (install.sh). The lock screen with a face (howdy) or a fingerprint first: 'sufficient', if they
# don't know you the password is still asked. The lock screen offers them only when they are installed and set up.
-auth    sufficient  pam_howdy.so
-auth    sufficient  pam_fprintd.so
$auth
$account"
}

install_cursor() {
    step "Drawing The Line's cursor theme"
    if python3 -I -c 'import PIL' 2>/dev/null; then
        python3 -I "$src/cursor/build.py" "$share/icons/TheLine" >/dev/null && say "  $share/icons/TheLine"
    else
        say "  skipped: python3 needs Pillow (the default cursors stay)"
    fi
}

install_greeter() {
    step "Putting The Line's login screen first in greetd"
    [ -z "$dest" ] || { say "  skipped: not into a staging directory"; return; }
    "$tree/greeter/install-greetd"
}

uninstall() {
    step "Removing The Line"
    greetd=/etc/greetd/start-greeter.sh
    if [ -z "$dest" ] && [ -e "$greetd.before-the-line" ]; then
        mv -f "$greetd.before-the-line" "$greetd"
        say "  login screen: $greetd is back as it was"
    fi
    rm -rf "$tree" "$tree.new" "$libexec"
    if [ -z "$dest" ] && [ -L "$(qml_dir)/TheLine" ]; then
        rm -f "$(qml_dir)/TheLine"
        say "  the link from --dev to the UI in a checkout is removed"
    fi
    rm -f "$bin/the-line-session" "$share/wayland-sessions/the-line.desktop" "$dest/usr/lib/systemd/user/the-line-session.target" "$dest/etc/xdg/the-line-mimeapps.list" "$share/applications/the-line-settings.desktop" \
        "$share/polkit-1/actions/org.kira.the-line.settings.policy"
    for f in the-line-lock the-line-lock-bio; do
        ! grep -q "$pam_mark" "$dest/etc/pam.d/$f" 2>/dev/null || rm -f "$dest/etc/pam.d/$f"
    done
    rm -f "$share"/icons/hicolor/*/apps/the-line-settings.png
    rm -rf "$share/icons/TheLine"
    if [ -z "$dest" ]; then
        # what Settings wrote into /etc, each only if it is ours
        for f in /etc/udev/rules.d/61-the-line-charge-limit.rules /etc/elogind/logind.conf.d/50-the-line.conf /etc/systemd/logind.conf.d/50-the-line.conf; do
            if grep -q "Written by The Line" "$f" 2>/dev/null; then
                rm -f "$f"
                say "  $f removed"
            fi
        done
        if grep -q 'pam_howdy.so  # the-line' /etc/pam.d/greetd 2>/dev/null; then
            grep -v 'pam_howdy.so  # the-line' /etc/pam.d/greetd > /etc/pam.d/greetd.new && mv -f /etc/pam.d/greetd.new /etc/pam.d/greetd
            say "  face sign-in is out of /etc/pam.d/greetd"
        fi
    fi
    say "  done. Your settings in ~/.config/the-line and the state in ~/.local/state/the-line were left alone."
    say "  ${dim}The Line UI (TheLine.Ui) stays installed: the other apps that draw with it use it too.${plain}"
    say "  ${dim}Other apps' colours and the GNOME settings The Line changed are each user's: before this, they run${plain}"
    say "  ${dim}  /usr/share/the-line/session/the-line-app-theme --restore   (it goes with the tree)${plain}"
}

# ------------------------------------------------------------------------------------------------ go

case "$mode" in
check)
    check_deps
    [ "$missing_required" -eq 0 ] && exit 0 || exit 1
    ;;
uninstall)
    [ -n "$dest" ] || [ "$(id -u)" -eq 0 ] || die "Run it as root: sudo ./install.sh --uninstall"
    uninstall
    exit 0
    ;;
esac

[ -n "$dest" ] || [ "$(id -u)" -eq 0 ] || die "Run it as root: sudo ./install.sh (or DESTDIR=<dir> ./install.sh to stage it)"

if [ -z "$dest" ]; then
    check_deps
    if [ "$missing_required" -gt 0 ] && [ -z "$force" ]; then
        die "
$missing_required required thing(s) missing: install them, then run this again (or --force to install anyway)."
    fi
    say
fi

[ -n "$dest" ] || install_ui
install_tree
install_files
install_pam
install_cursor
[ -z "$greeter" ] || install_greeter

say
printf '%sThe Line is installed.%s Log out and choose "The Line" in the session list of your login screen.\n' "$green" "$plain"
say "The first login tells the story of the line (it is replayed by typing \"welcome\" in the launcher)."
[ -n "$greeter" ] || say "${dim}Its own login screen: sudo ${tree#"$dest"}/greeter/install-greetd (Kira's greetd setup), or ./install.sh --greeter.${plain}"
say "${dim}Add-ons (Rinne, Kagemusha, Kokuin): Settings > Add-ons on Kira, or each one built from its repo (see the README).${plain}"

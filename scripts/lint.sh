#!/bin/sh
# qmllint over the shell, the settings app and the greeter. Quickshell's own types are built into the quickshell program, so
# qmllint can't see them and reports about a thousand "unqualified" / "import" / "unresolved type" notes: those are only
# counted. What it fails on are the findings that are mistakes: a property that hides a base property (property-override),
# an id that hides a member (id-shadows-member), a syntax error. ("required property" is left out: a Variants delegate
# gets modelData from Quickshell, which qmllint can't know.)
#   scripts/lint.sh
cd "$(dirname "$0")/.." || exit 1
lint=$(command -v qmllint || command -v qmllint6 || echo /usr/lib/qt6/bin/qmllint)
files=$(find shell.qml modules services settings greeter -name '*.qml' -not -type l | sort)
# shellcheck disable=SC2086
all=$("$lint" -I /usr/lib/qt6/qml $files 2>&1)
bad=$(printf '%s\n' "$all" | grep -E "^Error|\[(property-override|id-shadows-member|syntax)\]")
others=$(printf '%s\n' "$all" | grep -cE "^Warning")
if [ -n "$bad" ]; then
    printf '%s\n' "$bad"
    echo "qmllint: the findings above are mistakes ($others other notes not counted)"
    exit 1
fi
echo "qmllint: no mistakes ($others notes about types qmllint can't see, not counted)"

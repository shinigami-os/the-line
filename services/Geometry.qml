pragma Singleton

import QtQuick
import TheLine.Ui
import Quickshell

// The shell's own sizes: the workspace part of the top-left tile. (The tile height is the design language's: Theme.)
// And the holds that "reduce motion" and the motion speed must not shorten: they are time given to a person, not motion.
Singleton {
    readonly property int wsCell: 20                   // one workspace cell on the ruler
    readonly property int wsBlockW: 26 + 10 * wsCell   // workspace part of the top-left tile
    readonly property int musicW: 200                  // music part of the top-left tile, added while a player is active

    readonly property int confirmHoldMs: 700           // holding a power action until it happens
    readonly property int alertHoldMs: 4500            // what the middle tile says about an alert
    readonly property int flashOnMs: 200               // the flash: lit ...
    readonly property int flashOffMs: 150              // ... and dark between two flashes
}

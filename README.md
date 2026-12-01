# Buds Menu — realme TWS controller for macOS

A native macOS menu bar app for realme earbuds (developed and tested on **realme Buds Air7**).
The realme Link app doesn't run on the Mac, and macOS treats the buds as a plain headset.
This app talks to the earbuds' own control protocol (OPOv1, over a classic Bluetooth RFCOMM channel).

<p align="center">
  <img src="docs/panel.png" width="560" alt="Buds Menu panel with battery, noise control, sound effects and feature switches">
</p>

<p align="center">
  <img src="docs/panel-touch.png" width="420" alt="Touch controls expanded">
  &nbsp;
  <img src="docs/panel-disconnected.png" width="260" alt="Compact panel shown while the earbuds are disconnected">
</p>

## Features

- Battery for left / right / case, with charging and in-ear status
- Noise control: Noise Cancellation (Smart / Max / Moderate / Mild), Transparency, Off
- Sound effects: Balanced, Bass Boost, Clear Vocals, Clear Bass
- Game mode, Spatial audio, In-ear detection, Dual connection
- Touch controls per earbud (double tap, triple tap, touch & hold)
- Dual-connection device list with connect / disconnect
- Firmware and codec info, Find my buds, Open at login

## Build

Requires macOS 15+ and Xcode / Swift 6.

```sh
./build.sh            # builds "Buds Menu.app"
./build.sh install    # also copies it to /Applications
```

The app is ad-hoc signed and sandboxed with only the Bluetooth entitlement. On first launch,
allow Bluetooth access. Only one app can hold the earbuds' control channel at a time, so quit
other earbud controllers while using it.

Debug: launch with `BUDSMENU_TRACE=1` to log every frame to stderr.

Screenshots: `"./Buds Menu.app/Contents/MacOS/BudsMenu" --screenshot docs` renders the README
images offscreen with sample data (no Bluetooth needed). Because the app is sandboxed, the files
are written to `~/Library/Containers/local.rony747.budsmenu/Data/tmp/screenshots`; copy them
into `docs/`.

## Protocol notes

```
aa <len:varint> 00 00 <cmd> <type> <seq> <payloadLen:u16le> <payload…>
```

Type `01` = get, `81` = reply, `04` = set, `84` = set ack, `02` = status push.

| Feature | Get | Set payload |
|---|---|---|
| Battery | `06` | — |
| Noise mode | `0c [01 01]` | `04 [01 01 v]` — Off 01, Transparency 02, Mild 04, Max 08, Moderate 10, Smart 20 |
| EQ preset | `0f` | `06 [v]` — Balanced 0, Bass Boost 1, Clear Vocals 2, Clear Bass 3 |
| Feature switch | `0d [n ids…]` | `03 [id on]` — in-ear 04, game 06, dual 11, spatial 1b |
| Touch | `08` | `01 [01 side 01 gesture action]` |
| Find | — | `00 [01/00]` |

Values were confirmed on the device and cross-checked against realme Link's own tables,
Gadgetbridge's OPPO driver, Realme-TWS-Mac-Controller and OnePlusBuds4Mac.

Not affiliated with realme, OPPO or OnePlus.

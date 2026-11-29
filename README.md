# Click2Whoosh

A tiny macOS menu bar app that connects a **Zwift Click V2 (right puck)** to **MyWhoosh**.

It reads the puck over Bluetooth and presents itself to MyWhoosh as an
[OpenBikeControl](https://openbikecontrol.org) controller over the local network.
No keystrokes, no Accessibility permission.

## Use

1. `./build.sh` (needs Xcode), then copy `Click2Whoosh.app` to `/Applications`.
2. Open it; allow Bluetooth and Local Network access.
3. In MyWhoosh, connect the **Click2Whoosh** controller. Quit BikeControl first, it advertises the same kind of service.
4. In the app window, pick a MyWhoosh action for each button (`+`, B, A, Y, Z).
   Defaults: `+` shift up, B shift down, A select, Y menu.

The menu bar icon is filled when both the puck and MyWhoosh are connected.

## Limits

- Right puck only. The left puck locks itself against third-party apps, and its workaround is not implemented.
- The puck may need a keep-awake if it goes quiet after a few minutes (not implemented).
- Only tested by simulation so far, not yet confirmed against real hardware and MyWhoosh.

## Credits

The Zwift Click V2 Bluetooth details come from [BikeControl](https://github.com/OpenBikeControl/bikecontrol),
which is licensed for **non-commercial use only**. Please respect that license.
The MyWhoosh side follows the MIT-licensed
[OpenBikeControl protocol](https://github.com/OpenBikeControl/openbikecontrol-protocol).
Not affiliated with Zwift, MyWhoosh or OpenBikeControl.

## Layout

- `Sources/Buttons.swift`: puck buttons and the MyWhoosh actions
- `Sources/ZwiftPuck.swift`: Bluetooth connection to the puck
- `Sources/OBCServer.swift`: OpenBikeControl server MyWhoosh connects to
- `Sources/Views.swift`, `Sources/App.swift`: settings window, menu bar item
- `AppIcon.icon/`: Liquid Glass icon; `Assets/make_icon.swift` regenerates the bike layer

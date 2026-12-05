# iZeroth

**iZeroth** is a pocket smartphone OS inside World of Warcraft — complete with a home screen, dock, lock-screen widget, push banners/toasts, unread icon badges, Dynamic Island live activities, touch/drag momentum scrolling, and a clean Lua SDK so any addon can ship an app on the phone.

## Usage

* `/phone` (or bind **Toggle phone** under Keybindings → *iZeroth*) pulls the phone out or puts it away.
* `/phone <app>` opens a registered app directly (e.g. `/phone scrolls`, `/phone yell`, `/phone settings`).
* `/phone mode` switches the phone on or off; `/phone reset` resets its screen position.
* Drag the bezel to reposition the phone anywhere on screen.

## Ecosystem Apps

* **[AzNet](https://github.com/Topping/AzNet)** — Decentralized peer-to-peer gossip transport, 189-bit Schnorr identity signatures, and CRDT storage layer.
* **[iZeroth: Scrolls](https://github.com/Topping/iZeroth_Scrolls)** — Decentralized community boards, nested comment threads, and CRDT voting powered by AzNet.
* **[iZeroth: Yell](https://github.com/Topping/iZeroth_Yell)** — Live world chatter and microblogging feed on your phone.
* **[iZeroth: Transit](https://github.com/Topping/iZeroth_Transit)** — Route planner, live boat/zeppelin departures, and interactive map on your phone.

## Building an App (`SDK v2`)

Add `## OptionalDeps: iZeroth` to your addon's `.toc` and register your app table via `iZeroth.RegisterApp(...)`. Full documentation of lifecycle hooks, deep-linking payloads, Dynamic Island activities, gestures, and `iZeroth.Kit` UI widgets (`K.Text`, `K.Input`, `K.Button`, `K.Chip`, `K.Toggle`, `K.Row`, `K.Ring`) is in **[SDK.md](SDK.md)**.

## License

Code is released under the [MIT License](LICENSE). Bundled Inter typeface files in `Media/Fonts/` are licensed under the SIL Open Font License 1.1 (`Media/Fonts/LICENSE.txt`).

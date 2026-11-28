# iZeroth app SDK (version 2)

iZeroth is the phone. An app is a table your addon hands to `iZeroth.RegisterApp`.
The phone gives the app a screen, an icon on the home screen, notifications,
a badge, a Dynamic Island activity slot, a home-screen widget and a section in
Settings.

An app is **built for the phone's screen**: 280 wide, 530 tall for the body
(the full screen is 280 by 600; the status bar takes 46 at the top and the
home bar 24 at the bottom). Do not re-parent a desktop window into it. Lay it
out as one column.

## Setup

In your `.toc`:

```
## OptionalDeps: iZeroth
```

In your Lua, after your own files have loaded:

```lua
if iZeroth and iZeroth.RegisterApp then
    iZeroth.RegisterApp({ id = "notes", name = "Notes", glyph = "book", color = { 0.94, 0.62, 0.15 }, Build = ... })
end
```

Register at file load or at `PLAYER_LOGIN`. Later also works: the icon appears
when you register.

## The app table

| Field | Meaning |
|---|---|
| `id` | Required. Short lowercase string, unique. `/phone <id>` opens the app. |
| `name` | Label under the icon. |
| `glyph` | One of the kit's glyph names (see `Media\i-*.tga`), drawn on the tile. |
| `icon` | Instead of `glyph`: a path to your own texture. |
| `color`, `ink` | Tile colour and glyph colour, `{ r, g, b }` in 0..1. |
| `order` | Lower comes first on the home screen. The first four apps sit in the dock. |
| `Build(page, body, width, height)` | Called once, the first time the app is opened. Create your frames as children of `body`. `page` is the whole screen, if you want to draw under the status bar (a map does). |
| `OnShow(page)` | Every time the app comes on screen. Refresh here. |
| `OnHide(page)` | The app left the screen or the phone was put away. Stop timers, clear focus. |
| `OnOpen(payload)` | The user tapped the icon, a notification, the Dynamic Island, the widget, or another addon called `iZeroth.Open(id, payload)` (after `OnShow`). `payload` is whatever deep-link table or value was passed, or `nil`. |
| `OnBack()` | Escape, left-edge swipe, or the bottom-left Back/Home pill was triggered. Return `true` if you handled it (went back a level); otherwise the phone goes home. The centre Home bar always goes home. |
| `CanBack()`, `BackLabel()` | Optional. Return `true` (or a short string like `"Back"`) while your app is on a sub-page so the bottom-left pill reads `< Back` instead of `< Home`. Call `iZeroth.SyncBack()` when your sub-page depth changes. |
| `OnSwipe(direction)` | The user dragged left or right across your app (`"left"` or `"right"`). Use it for tabs or paging. Not called for a swipe in from the left edge: that is Back. |
| `Widget()` | Called once a second while the home screen shows. Return `nil`, or `{ label, title, text, icon, color, payload }` to own the home-screen widget (`payload` is forwarded to `OnOpen` when tapped). The first app with something to say wins. |
| `settings` | `{ { "Label", get, set }, ... }`: switches shown under your app's name in Settings. |

Errors inside these functions are caught, printed once and recorded in
`iZeroth.failures`.

## Phone functions

| Call | Does |
|---|---|
| `iZeroth.Notify(id, title, text, glyph, payload)` | A banner on the phone, or a toast when it is put away. Clicking opens the app and passes `payload` to `OnOpen(payload)`. |
| `iZeroth.SetBadge(id, n)` | Red count on the icon. `nil` or `0` clears it. Opening the app clears it too, unless the app sets `keepBadge = true`. |
| `iZeroth.SetIsland(id, opts)` | Expands the Dynamic Island pill with `{ text, icon, color, duration, app, payload }` (default `duration = 3.5` seconds; `0` keeps it until `ClearIsland(id)`). Tapping opens `app` with `payload`. |
| `iZeroth.ClearIsland(id)` | Collapses the Dynamic Island activity (`id` optional). |
| `iZeroth.Open(id, payload)` | Pull the phone out with this app showing and pass `payload` to `OnOpen(payload)`. |
| `iZeroth.Back()`, `iZeroth.SyncBack()` | Step back one level (`OnBack`, else home), and refresh the bottom-left `< Back` / `< Home` pill label. |
| `iZeroth.Show(id)`, `iZeroth.Hide()`, `iZeroth.Home()`, `iZeroth.Toggle()` | Move around without the `OnOpen` call. |
| `iZeroth.IsShown()`, `iZeroth.App()` | Is the phone out, and which app is on screen (`"home"` for the home screen). |
| `iZeroth.ModeOn()`, `iZeroth.OnMode(fn)` | Is the phone switched on; `fn(on)` when that changes. |
| `iZeroth.EnsureApp(id)` | Run the app's `Build` now instead of on first open. |
| `iZeroth.SW`, `.SH`, `.TOP`, `.BOTTOM` | 280, 600, 46, 24. |

## Gestures

A press and drag with the left mouse button is read as a finger. The phone
handles these itself; apps get them for free:

- Dragging up or down over a `Scroller` scrolls it, and it coasts when let go.
- Dragging up from the home bar goes home.
- Dragging right from the left edge is Back (`OnBack`, else home).
- Any other sideways drag calls your `OnSwipe`.
- Holding Shift and dragging, anywhere on the phone, moves the phone.

A drag that starts on a button does not click it. That relies on your buttons
taking the default left click; a button registered for other clicks gets
`"LeftButtonUp"` back after a drag. A frame that handles its own dragging (a
map you pan) should not sit inside a `Scroller`.

## Parts to build with

Layout helpers on `iZeroth`:

| Call | Gives |
|---|---|
| `Title(parent, text)` | Large app title; returns the text and the `y` below it. |
| `Header(parent, title, opts)` | 40 px sub-page bar (`backLabel`, `onBack`, `rightLabel`, `rightIcon`, `rightKind`, `onRight`); returns the bar (`bar.back`, `bar.title`, `bar.right`) and `-41`. |
| `Scroller(parent, top, bottom)` | Returns `view, content`. Put rows in `content`, then `content.SetContentHeight(h)`. Mouse wheel and touch-drag scroll. |
| `Label(parent, y, text)` | Small grey section label; returns the next `y`. |
| `Card(parent, y, height)` | Rounded card, full width with margins. |
| `Toggles(parent, y, defs)` | A card of switches; returns the next `y` and the toggles. |

Widgets in `iZeroth.Kit` (`K`): `K.Text(parent, size, color, weight, opts)`,
`K.Input(parent, opts)` (`width`, `height`, `multiLine`, `maxLetters`, `placeholder`, `icon`, `onChanged`, `onEnter`, `onEscape`; methods `:GetText()`, `:SetText(s)`, `:Focus()`, `:Blur()`),
`K.Button(parent, label, kind, opts)`, `K.Toggle`, `K.Chip`, `K.Icon(parent, glyph, size, color)`,
`K.Divider`, `K.Slice` (rounded panels), `K.Tween` (animation), colours in `K.C`
and text sizes in `K.SIZE`. `K.Dur(seconds)` formats a duration.

## A complete app

```lua
if not (iZeroth and iZeroth.RegisterApp) then return end
local Z, K = iZeroth, iZeroth.Kit
local ui = {}

Z.RegisterApp({
    id = "gold", name = "Gold", glyph = "coins", color = { 0.94, 0.62, 0.15 }, ink = { 0.2, 0.13, 0 },
    Build = function(page, body, width)
        local _, y = Z.Title(body, "Gold")
        local card = Z.Card(body, y, 70)
        ui.amount = K.Text(card, 26, K.C.text, "medium")
        ui.amount:SetPoint("LEFT", card, "LEFT", 16, 0)
    end,
    OnShow = function()
        ui.amount:SetText(math.floor(GetMoney() / 10000) .. " g")
    end,
    Widget = function()
        if GetMoney() < 10000 then return { label = "Gold", title = "You are broke", text = "Under one gold left" } end
    end,
})
```

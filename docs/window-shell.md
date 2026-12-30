# Window shell — closing it, and the overlay shape

The window shell is floor 2 of the AppKit policy (CLAUDE.md, "AppKit 使用可ポリシー";
[glossary §6](glossary.md#6-the-appkit-floors)): a `.nonactivatingPanel` that floats
without stealing focus. AppKit owns the shell only; what it shows is SwiftUI through
`NSHostingView`. The factory and its helpers are `Sources/ThemeKit/WindowShell.swift`.

## Closing a shell

`ShellDismissMonitor` watches the ways a user dismisses a shell and calls one
`dismiss` closure for all of them. It never closes the panel: the host does, usually
with `ShellFade().fadeOut(panel)`.

| the user | knob | default |
|---|---|---|
| presses Esc while this app gets the keys | `start(onEscape:)` | on |
| clicks another window of this app, with the left or right button | `start(onOutsideClick:)` | on |
| clicks another app, the desktop, the Dock or the menu bar, with any button | `onOtherAppClick` | off |
| presses ⌘W while the shell is key | `onCommandW` | off |
| presses the title bar's close button | `onCloseButton` | off |

The last three are properties, read by `start`. A popover that never steals focus wants
all five. glance turns `onOutsideClick` off: its only other windows are the menus and
share sheets of its own text.

```swift
let monitor = ShellDismissMonitor()
monitor.onOtherAppClick = true
monitor.onCommandW = true
monitor.onCloseButton = true
monitor.start(panel: panel) { monitor.stop(); ShellFade().fadeOut(panel) }
```

- A shell that is not key gets no keys, so Esc and ⌘W work only after a click in it.
  A click in another app is the way out that always works.
- Esc during a conversion belongs to the input method and closes nothing. In glance's find
  bar, one Esc turned Kotoeri's conversion back into its kana, the next removed the kana,
  and the one after that closed the bar (VMs of macOS 27.3 and 26.5, 2026-12-31). With
  azooKey the first Esc closed its candidate list, and the bar also stayed until the text
  was gone (macOS 27.3 VM, the same day).
- A press on the shell's title bar is not a click in another app, though a global event
  monitor reports it like one. The user can drag the shell and it stays up.
- A click on the candidate list of Kotoeri, the Japanese input method of macOS, closes
  nothing, though macOS hosts the list in a window of this process and both kinds of event
  monitor report the click. Seen with glance's find bar in VMs of macOS 27.3 and 26.5 on
  2026-12-31. azooKey draws its list in a process of its own, so a click there is a click in
  another app (facet, macOS 27.3 VM, the same day).
- With `onCloseButton` off, AppKit closes the panel and the host is not told.
- With `onCloseButton` on, the panel must come from `makeWindowShell`. If its delegate
  implements `windowShouldClose`, AppKit asks the delegate and not the shell.
- `ShellFade.fadeOut` orders the panel out on a timer, so it also ends while the display
  sleeps. An animation's completion handler is called only once the display wakes.

Tests: `WindowShellTests` (the keys, the close button, clicks inside the app, the fade).
Live check: prism, WindowShell bench, the two `popover ·` triggers. Each row of the table
and the fade with the display asleep were seen there in a macOS 26 VM on 2026-12-22.

## The overlay shape

An **overlay** is a shell that only shows. It floats at a level above other windows,
every click falls through it to whatever is beneath, it never takes key, it never
activates its app, and it stays up while its app is inactive.

| piece | module | what |
|---|---|---|
| `WindowShellSpec.overlay(level:collectionBehavior:hasShadow:)` | ThemeKit | the spec of the shape; `makeWindowShell` builds the window |
| `OverlayShell<Content>` | ThemeKitUI | the window plus its SwiftUI host: `show(at:)`, `hide()`, `rootView` |
| `overlayLocalRect(_:in:)` | ThemeKit | a rect in global screen space → the overlay content's top-left space |
| `ChildOverlayGlue` | ThemeKit | rides an overlay on a parent window, `outset` larger, through its moves and resizes |

Code: `Sources/ThemeKit/WindowShellOverlay.swift`, `Sources/ThemeKitUI/OverlayShell.swift`.
Live check: prism, WindowShell bench, the three `overlay ·` triggers.

### Its properties

The middle column is what sill sets and why. The right three columns are the
overlays that facet built by hand until it moved to `OverlayShell`, as they were on
2026-12-15: the tree's hover preview, the drop preview of a real window (the DnD
veil), and the line-pets window.

| property | sill overlay, and why | hover preview | DnD veil | line-pets |
|---|---|---|---|---|
| window | `ShellPanel` (`NSPanel`), `[.borderless, .nonactivatingPanel]`: floats without activating the app | `NSPanel`, same mask | same | same |
| key | never: `canBecomeKey == false`, so ordering it in cannot resign the host's key window or its IME | never (borderless panel) | never | never |
| clicks | `ignoresMouseEvents = true`: the overlay shows; every click lands beneath it | same | same | same, plus a `hitTest` → nil view (redundant) |
| level | `.statusBar` by default, a knob. A host that must stay operable on top raises itself above (facet's tree panel) | `.statusBar` | `.statusBar` | the tree panel's level |
| Spaces | every Space, `.stationary` in Mission Control, `.fullScreenAuxiliary`, `.ignoresCycle` (out of the ⌘-backtick window cycle, which it can never be the target of) — `overlayCollectionBehavior`, a knob | the first three, no `.ignoresCycle` | same | the tree panel's (`addChildWindow` adds `.ignoresCycle`) |
| shadow | off by default, a knob. Traced from the content's alpha, so a rounded card casts a rounded shadow; `OverlayShell` re-traces it on every `show(at:)` and content change | on | off | off |
| background | clear and non-opaque: the content decides every pixel | same | same | same |
| hides while the app is inactive | no (`hidesOnDeactivate = false`). An `.accessory` app is never active, so the `NSPanel` default would keep the overlay off screen | no | no | **not set — the `NSPanel` default, yes** |
| ordering in | `orderFrontRegardless`: shows while the app is inactive, without activating it | `orderFront(nil)` | `orderFront(nil)` | with the tree panel, as its child |
| placement | `show(at:)` with a rect in AppKit screen space (bottom-left origin); a child rides its parent through `ChildOverlayGlue` | `setFrame` to the rect beside the row | `setFrame` to the screen | `syncPetWindow()`, called wherever the panel frame changes |
| content | SwiftUI in an `NSHostingView` with `sizingOptions = []` (the caller's frame is the frame; by default the host pins its window to the content's ideal size) and `safeAreaRegions = []` (content space is exactly the window's) | `NSImageView` | `NSView.draw` | `NSView.draw` (sill's `drawLinePets`) |

### Content that draws at screen positions

A hosted SwiftUI view draws from the overlay's top-left, +y down; AppKit hands out
screen rects from the primary display's bottom-left, +y up. `overlayLocalRect(rect,
in: overlayFrame)` converts one to the other against the overlay's own frame, so the
same call serves a card beside a row and a veil over a whole display. The DnD veil's
slots are exactly this: screen rects in, holes cut with an even-odd fill
(`FillStyle(eoFill: true)`) in a `Canvas`.

### Covering every display

macOS draws a window on one display only, while "Displays have separate Spaces" is on,
which is its default. A single overlay over the union of the displays
(`screenUnionFrame()`) therefore leaves all but one of them bare (seen in prism, a macOS
26 VM with two displays, 2026-12-23). Put one overlay on each display, at its
`NSScreen.frame`, and rebuild them when `ScreenReconfigGlue` reports a change. prism's
`click-through · every display` trigger does this.

### Line-pets: the same shape, riding a parent

The pets window is the overlay shape too. What it adds is where it sits: a child of
the tree panel, `pad` larger on every side, so sprites can straddle the panel's edge
that the panel's own clipped view would cut in half. That is `ChildOverlayGlue`:

```swift
let pets = OverlayShell(rootView: LinePetsView(pets: pets, inset: pad,
                                               scale: scale, speed: speed))
glue.attach(pets.panel, to: treePanel, outset: pad)
```

The glue copies the parent's level and Spaces (keeping the child out of the window
cycle), adds the child above it, and keeps its
frame at the parent's grown by `outset` on every move and resize, the live-resize ticks
included. A level or Spaces change on the parent posts no notification: call `sync()`.
`LinePetsView` (ThemeKitUI) runs on its own clock and takes `inset` (the pad) and a
pace: `speed` in points per second, or `lapSeconds`, one lap per that many seconds
whatever the track's size. facet's `[tree] pet-lap-seconds` (and halo's
`pet-lap-seconds`) is the second: the view re-derives its speed from its own size every
frame, so the tree panel, whose height follows its rows, keeps its lap time and its
pets keep their place on the lap through a resize. The same formula for the AppKit
`drawLinePets` is `linePetSpeed(around:lapSeconds:)` (Effects).

The clock costs CPU for as long as it runs, so two things bound it. It draws at most
`maxFramesPerSecond` frames, 30 by default. In an `OverlayShell` it draws none while
AppKit reports that the window cannot be seen: ordered out, gone with its parent, or
wholly covered. A SwiftUI clock in any other window goes on in all three cases.

Two pets in an 800 × 500 pt `OverlayShell` on a 60 Hz display, four runs of each
(macOS 26 VM, release build, 2026-12-23):

| | CPU, per cent of a core |
|---|---|
| 60 frames per second | 11.4 to 13.4, median 11.9 |
| 30 frames per second | 5.7 to 11.3, median 6.7 |
| ordered out | 0.1 to 0.2 |

## The blurred background

A shell's window is clear, so its content draws the background.
`ThemedBackdropView` (ThemeKitUI) is that background, and the palette decides what
it shows:

| palette | background |
|---|---|
| no `vibrancyMaterial` (every theme but `system`) | the theme's `background`: opaque, or translucent at `backgroundAlpha` |
| a `vibrancyMaterial`, `background` nil (`system`, with `.menu`) | the material: what is behind the window, blurred; tinted when `backgroundAlpha` is set |
| a `vibrancyMaterial` and a `background` | the `background`; the material shows under it when `backgroundAlpha` is below 1 |

```swift
TreeContent()
    .themedBackdrop(palette, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
```

The blur is cut to the shape, any `Shape`, and the cut follows a resize
(`ThemedBackdropMaterialTests`). The window's shadow follows the same outline (seen
in prism, macOS 26 VM, 2026-12-22). An app that
wants a material its theme does not carry puts it in the palette:
`palette.with(background: .some(nil), vibrancyMaterial: .some(.hudWindow))`. The other
fills (`.solid`, `.scrim`, `.clear`) never blur.

The blur is an `NSVisualEffectView`, which belongs to floor 2 like the window it
fills. Code: `Sources/ThemeKitUI/BackdropMaterial.swift`. Live check: prism, the
Backdrop bench, and the WindowShell bench's "blurred backdrop" trigger, in `system`
and in any other theme.

## The parent: a borderless shell the user resizes

facet's tree panel, which the pets ride, is a window shell too: `makeWindowShell` with
`keyMode: .onDemand` (key only when its content needs it, the IME search field), level
`.statusBar + 1` (above its own overlays, so it stays operable), and
`WindowShellSpec.resizable`, which puts `.resizable` on a `.borderless` window — the
only way a borderless window gets the OS edge and corner resize (no `Chrome` case
does). The panel takes key only in keyboard navigation: the host switches
`ShellPanel.keyMode` between `.never` and `.onDemand` at run time, and the
`becomesKeyOnlyIfNeeded` the spec set stays.

## Other overlays in the family (2026-12-15)

Each was a hand-built click-through window on that date, and each fits
`.overlay(level:collectionBehavior:)` with no new knob. By 2026-12-27 each was an
`OverlayShell` with SwiftUI content.

| app | overlay | level | Spaces | shadow |
|---|---|---|---|---|
| perch | hint canvas, search, grid (`NSPanel`, screen union) | `.statusBar` | the sill default | off |
| halo | focus ring (`NSWindow`) | `.floating` | desktop-local: `[.stationary, .ignoresCycle, .fullScreenAuxiliary]` | off |
| wand | cast trail, burst, decal (`NSWindow`) | `.screenSaver` | the sill default | off |

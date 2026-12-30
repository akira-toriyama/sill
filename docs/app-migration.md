# Moving an app's screens to sill

This page is for whoever moves the screens of an app onto `ThemeKitUI` and the window
shell, or builds the first screens of a new app on them. facet, perch, wand, halo and
glance have made the move, and what each uses of sill is in
[DESIGN.md §6](DESIGN.md#6-per-app-migration-done). The other parts have pages of their
own: [the command line](clikit.md), [the config file](config-schema.md),
[the daemon link](daemon-link.md) and [the windows](window-shell.md).

## The rule: a move removes no capability

What the app could do before the move, it can do after it.

- When a sill part lacks something, add it to the part in sill. Do not leave the
  capability out, and do not keep a hand-drawn copy of the part in the app. The
  exceptions are under [Decisions already made](#decisions-already-made).
- Do not ask the maintainer to choose between keeping a capability and dropping it.
  Ask only when a measurement shows that there is no way to keep it.
- A design document that lists a capability as dropped decides nothing. Only a decision
  of the maintainer about that one capability does. A decision that the look may change
  covers the look, not what the app does.
- Remove what the maintainer has decided to drop before the move, in a pull request of
  its own. Then nobody ports it.

## Before the move

1. **Write the capability table**, `docs/capabilities.md` in the app
   ([halo's](https://github.com/akira-toriyama/halo/blob/main/docs/capabilities.md),
   [wand's](https://github.com/akira-toriyama/wand/blob/main/docs/capabilities.md)).
   Take the rows from the running app as well as from its source, because source can
   hold code that nothing calls. Besides what each screen shows, list:
   - every input: right-click, modifier keys, drags, clicks on blank space;
   - what resets when a screen closes, hides or loses focus. An old view lost that state
     when it was destroyed, and a view model that outlives the view keeps it;
   - section headers apart from rows;
   - every way the app is installed, such as the formula, `package.sh` and an install
     script.
2. **Drive the old version in a VM first.** Add a
   [capsule](https://github.com/akira-toriyama/capsule/blob/main/docs/design.md) profile
   for each screen that will move, and get it green on the version before the move. Then
   a failure after the move is the move's. See each new check fail once, on a build that
   is broken on purpose (`CAPSULE_PATCH`).
   - A green gate covers what its driver checks and nothing else. Check the other rows
     of the table by hand.
   - Give the fixture the shapes that hide faults: a grid of two rows or more, a list
     longer than its panel, every render mode.
   - Check sequences too: search, clear, hide, show again.
3. **Build the screen from sill parts alone, beside the old one**, in a throwaway
   program. Write each difference as a row: before, after, what sill needs to make them
   equal. The third column is the list of sill pull requests. Release those first, and
   raise the app's pin before you judge the new screen.
4. **Write the old answers into tests.** For the config file, commit sample files with
   what the old code made of them
   ([facet's fixtures](https://github.com/akira-toriyama/facet/tree/main/Tests/Fixtures/config)).
   For the drawing, use `comparePicture` in
   [`TestSupport`](../Sources/TestSupport/PictureComparison.swift).
5. **Take the decisions out of the views.** What a key does goes in a pure state machine
   (perch's
   [`ModeKeys`](https://github.com/akira-toriyama/perch/blob/main/Sources/PerchCore/ModeKeys.swift)).
   What is on the screen at a given time goes in a value that knows no window and no
   clock (perch's
   [`OverlayScene`](https://github.com/akira-toriyama/perch/blob/main/Sources/PerchAdapterMacOS/OverlayScene.swift),
   wand's
   [`CastScene`](https://github.com/akira-toriyama/wand/blob/main/Sources/WandAdapterMacOS/CastScene.swift)).
   Tests reach both, and the pull request that changes the drawing changes nothing else.

## The pull request that moves a screen

- **Delete the old view in the same pull request**, with the tests and the functions
  that only it used. An old view that stays keeps its tests green, and nobody sees that
  nothing calls it. To find what is left over, delete it and build: a search for a name
  misses a member that shares its name with another.
- **Correct the rows of the capability table** in the same pull request, so that the
  reviewer can check each row against the code.
- **As the reviewer, break the new code in several places and run the tests.** A break
  that no test notices is a missing test.
- **Test against sill's function, not a copy of its rule.** A copy stays green when sill
  changes. A host that sizes its window to a list calls `ListItem.contentHeight`.
- **Compare the speed of the old and the new build in one VM, running them alternately.**
  The load on the host changes the numbers from one run to the next.
- **When the pull request also crosses a major version of sill**, the `bite` check may be
  unable to judge it.
  [swift-bite.md](https://github.com/akira-toriyama/.github/blob/main/docs/swift-bite.md)
  has the waiver, which every commit must carry.

After the last screen, compare the README, the config template and the formula's caveats
with the code, sentence by sentence. Install the app in a VM in each way that the table
lists, and run the commands of the caveats in their order. The release itself follows
[Releasing a family app](https://github.com/akira-toriyama/.github/blob/main/docs/app-release.md).

## What to set on sill's parts

The defaults are the look of the kit, not the look of the app. Set each of these to what
the app had. The doc comment of each setting has the details.

| Part | By default | For another result |
|---|---|---|
| `AnimatedBorderView` | with an effect, the line breathes up to 2.5 times `lineWidth` and loops its colours | `breathTo: lineWidth`, `cyclesColors = false` |
| | a `lineWidth` of 0 draws nothing | one pixel is `1 / displayScale` |
| | the line and its glow are cut at the view's own frame | make the view larger than the line, and bring the line in with `shape` |
| | a see-through colour gets denser where the glow draws the line again | an opaque colour, and `.opacity` on the view |
| | the clock of a moving line runs on in a window that is ordered out | take the view out while the window is hidden |
| `ThemedListView`, `ThemedGridView` | takes the keyboard focus, handles keys, and shows the focus ring of macOS | `takesKeyboardFocus` off, when the app handles the keys |
| `ThemedListStyle.usesVibrantInks` | a rounded `clipShape` or a mask around the list stops the effect | give the round corners to the backdrop |
| Text on an accent fill | black or white, whichever has more contrast. On the blue of macOS that is black, where a macOS menu has white | `ListItem.accentInk` |
| `ThemedPillView` | one view per pill | `ThemedPillCanvasView`, for hundreds of pills |
| A pill's `borderEffect` | replaces the border of a match too | no effect on a pill that matched |
| `ThemedBackdropView` with a blur | draws its shape into a mask image again whenever the shape changes | a `Rectangle` cut with `clipShape`, when a large outline changes on each key press |
| `ParticleBurstView`, `InkSplatterView` | every one-shot effect looks the same | a new random `seed` for each trigger |
| `ThemedMenu` opened at a point | closes when its host window moves or changes size | `dismissesOnHostFrameChange = false` |
| `WindowShellSpec.Chrome.hud` | has a title bar | `.borderless`, with the corners in SwiftUI |

halo's
[`RingView`](https://github.com/akira-toriyama/halo/blob/main/Sources/Halo/RingView.swift)
shows the five settings of the border, and perch's
[`OverlayView`](https://github.com/akira-toriyama/perch/blob/main/Sources/PerchAdapterMacOS/OverlayView.swift)
the cut of the backdrop.

What a menu acts on can change or disappear while the menu is open. Keep the id of the
window or the row, and check that it still exists before the action runs. Close a menu that
can only hold an index when the indexes shift.

## What SwiftUI does

The linked files have the code, and most of them have the measurement too.

- **The first drawing of a process is late.** It compiles Metal code on the main thread, and
  a short effect can be over before it shows. Draw once at start, in a window with an
  `alphaValue` of 0
  ([wand's `warmUp`](https://github.com/akira-toriyama/wand/blob/main/Sources/WandAdapterMacOS/CastOverlay.swift)).
- **A drag ends without `onEnded` when its view leaves the hierarchy.** Hide the view that
  is dragged with `opacity`, not with `if`, and put no branch around it that the drag
  changes ([`RowPointer`](../Sources/ThemeKitUI/ThemedListDrag.swift)). An app with a drag
  of its own also ends it on the mouse-up that a local event monitor sees
  ([facet's overviews](https://github.com/akira-toriyama/facet/blob/main/Sources/FacetApp/Controller%2BOverview.swift)).
- **`clipShape` cuts the picture and not the clicks.** A view outside the clip still takes
  hover, clicks and drags. Check the point against the visible part
  ([facet's rail](https://github.com/akira-toriyama/facet/blob/main/Sources/FacetViewRail/RailViewModel.swift)).
- **State written while a view is being attached is lost.** That is a write in
  `onChange(of:initial:)`, and a direct one in `onAppear`. Give the value in `init`, or
  write it in the next turn of the main actor
  ([`AnimatedBorderView`](../Sources/ThemeKitUI/AnimatedBorderView.swift)).
- **A window that hides and shows other content in one turn keeps its old views**, and the
  next drawing can block the main thread. Give each showing an `.id` of its own
  ([perch's `OverlayView`](https://github.com/akira-toriyama/perch/blob/main/Sources/PerchAdapterMacOS/OverlayView.swift)).
- **A `Canvas` can keep an old picture** while the window server is overloaded. Give each
  still picture an `.id` of its own
  ([`ThemedPillCanvasView`](../Sources/ThemeKitUI/ThemedPillCanvasView.swift)).
- **A copy of a view that is made to measure it reports positions too.** Leave the
  reporting out of the copy
  ([wand's `TomeToolBar`](https://github.com/akira-toriyama/wand/blob/main/Sources/WandAdapterMacOS/TomeLevelView.swift)).
- **`scaleEffect` draws every step on the main thread.** To scale a whole window as it
  opens, use Core Animation
  ([wand's `PanelController`](https://github.com/akira-toriyama/wand/blob/main/Sources/WandAdapterMacOS/PanelController.swift)).
- **`@State` does not build on a Mac that has the macOS 27 SDK and no Xcode**, and a
  formula builds there. Write [`@ViewState`](../Sources/ThemeKitUI/ViewState.swift).

## What macOS does

Windows:

- **A window is drawn on one display only**
  ([Covering every display](window-shell.md#covering-every-display)).
- **A closed panel is not free at once.** It cannot show again until it has faded out, and
  some of the panels that an app makes and closes stay in memory. Make the panels once. To
  go from one content to the next without a gap, take turns between two
  ([perch's `SearchWindow`](https://github.com/akira-toriyama/perch/blob/main/Sources/PerchAdapterMacOS/SearchMode.swift)).
- **An app that is never active gets no tooltips, no pointer shapes, and no events from a
  tracking area with `.activeInActiveApp`.** Set
  `allowsToolTipsWhenApplicationIsInactive` on the panel, and use `.activeAlways`. For the
  pointer shape there is no replacement
  (`showsPointerAffordances` in [`ThemedListStyle`](../Sources/ThemeKitUI/ListStyle.swift)).
- **A panel gets no hover after another app's window is dropped over it**, until the pointer
  leaves and comes back. facet covers the panel with a clear window for a moment
  ([`PanelPointerReentry`](https://github.com/akira-toriyama/facet/blob/main/Sources/FacetApp/PanelPointerReentry.swift)).
- **`windowDidResize` also reports the app's own `setFrame`.** Save a size as the user's only
  while `inLiveResize` is true
  ([facet's `PanelHost`](https://github.com/akira-toriyama/facet/blob/main/Sources/FacetApp/PanelHost.swift)).

Clicks and text:

- **A local event monitor that swallows a click can hide it from the other monitors**, such
  as the one that closes an open menu. Close the menu in the monitor that swallows the click
  ([facet's overviews](https://github.com/akira-toriyama/facet/blob/main/Sources/FacetApp/Controller%2BOverview.swift)).
- **A click on the candidate list of an input method reaches the app's event monitors like a
  click outside the panel** ([Closing a shell](window-shell.md#closing-a-shell)).
  `ShellDismissMonitor` leaves the shell up for Kotoeri's list. A global monitor that the app
  adds itself must skip an event whose `windowNumber` is that of a window of `NSApp`.
- **A text field that loses the focus commits the text being composed**, and `onChange` comes
  once more. facet clears its filter before it takes the focus away, so its tree stays filtered
  (macOS 26.5 VM, 2026-12-27). Clear the filter last.

Event taps, for an app that intercepts keys or mouse buttons:

- **macOS turns off a tap whose callback takes about a second, and the event goes to the app
  below.** perch runs its tap on a thread of its own, and the callback returns at once
  ([`KeyTap`](https://github.com/akira-toriyama/perch/blob/main/Sources/PerchAdapterMacOS/KeyTap.swift)).
  wand's tap stays on the main thread, and relies on the first drawing being done at start.
- **A mouse event that is posted before the callback returns goes wrong**, `eventSourceUserData`
  takes a value only once, and a key's release must go the way of its press. All three are
  measured in `KeyTap`.
- **A button whose press the tap swallowed reads as not pressed.** A timeout or an emergency key
  must ask the tap, not `CGEventSource.buttonState`
  ([wand's `FailsafeMonitor`](https://github.com/akira-toriyama/wand/blob/main/Sources/WandAdapterMacOS/FailsafeMonitor.swift)).

## Decisions already made

- **A part that one app needs stays in that app.** facet's rail draws its own row of
  cells, because no other app has one.
- **`ThemedListView` is for rows to choose.** The rows of perch's search have no selection
  and no focus, and its pills sit on the elements they name, so perch draws them itself.
- **`ThemedToolBarView` takes no image and does not report the button under the pointer.** wand
  needs both, so it draws its own toolbar.
- **No app has a setting that ignores Reduce Motion.** sill's effects stand still under it, and
  the maintainer decided that halo follows the system
  ([halo's table](https://github.com/akira-toriyama/halo/blob/main/docs/capabilities.md#2-the-ring)).
- **Each app decides what it runs on when `config.toml` is not TOML at start.** halo runs on its
  defaults. facet manages no desktop until the file is right.

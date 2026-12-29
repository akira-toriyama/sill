// swift-tools-version:6.0
// sill — shared theming library for the swift app family
// (facet / wand / perch / halo / glance).
//
// ONE repo, MANY modules, ONE version — the swift-collections layout:
//   * each public module is BOTH a target (Sources/<Name>/) AND its
//     own library product, all shipped under ONE git tag. The exception is
//     ColorBridge, which Effects and PaletteKit re-export. EditDistance
//     has no product either, because it has no public API.
//   * the pure / AppKit split is enforced by the DEPENDENCY GRAPH, not
//     a SwiftPM flag: PaletteKit depends on Palette and imports AppKit;
//     Palette imports nothing platform-specific. A consumer that adds
//     only the `Palette` product transitively links ZERO AppKit.
//   * Effects is the shared DYNAMIC atom (Sendable spec + AppKit
//     animator behind `#if canImport(AppKit)`), depending on Palette
//     for the static base it animates. PaletteKit, in turn, depends on
//     Effects (one acyclic edge) for the `ResolvedPalette.animated(…)`
//     helper that grafts an animated accent onto a resolved palette;
//     Effects never depends back on PaletteKit.
//
// No `Sill` prefix — bare names are idiomatic (swift-algorithms ships
// `Algorithms`; swift-collections ships `OrderedCollections`). The
// pure module is named `Palette` and its primary public type is
// `ThemeSpec` (NOT `Palette`), so there is no module/type collision
// and no umbrella-typealias dance is needed.
//
// macOS 26+ (t-tbar floor bump; consumers adopt when they next bump their
// sill pin). Spelled ".macOS("26.0")" — the string form is the only one both
// toolchains accept: CLT's PackageDescription 6.1 lacks the `.v26` case, and
// raising swift-tools-version to 6.2 would break CLT manifest parsing.
// Linkage is AUTOMATIC (no `type:`) so the consuming app picks static vs
// dynamic.

import PackageDescription

let package = Package(
    name: "sill",
    platforms: [.macOS("26.0")],
    products: [
        .library(name: "Palette", targets: ["Palette"]),
        .library(name: "PaletteKit", targets: ["PaletteKit"]),
        .library(name: "Effects", targets: ["Effects"]),
        .library(name: "Motion", targets: ["Motion"]),
        .library(name: "ConfigSchema", targets: ["ConfigSchema"]),
        .library(name: "CLIKit", targets: ["CLIKit"]),
        .library(name: "LogKit", targets: ["LogKit"]),
        .library(name: "FileWatch", targets: ["FileWatch"]),
        .library(name: "DaemonKit", targets: ["DaemonKit"]),
        .library(name: "Glob", targets: ["Glob"]),
        .library(name: "ScreenCoords", targets: ["ScreenCoords"]),
        .library(name: "Gesture", targets: ["Gesture"]),
        .library(name: "ListCore", targets: ["ListCore"]),
        .library(name: "GridCore", targets: ["GridCore"]),
        .library(name: "PixelArt", targets: ["PixelArt"]),
        .library(name: "ThemeKit", targets: ["ThemeKit"]),
        .library(name: "ThemeKitUI", targets: ["ThemeKitUI"]),
        .library(name: "MarkdownKitUI", targets: ["MarkdownKitUI"]),
        // For TEST targets only, here and in the apps. `swift build -c release`
        // of an app leaves it out while only test targets name it (measured
        // with wand, Swift 6.3.3 and 6.4.2, 2026-12-24).
        .library(name: "TestSupport", targets: ["TestSupport"]),
    ],
    dependencies: [
        // The family's ONE TOML implementation now lives in its own repo
        // (swift-toml-edit / Sill-1): a lossless, round-trippable `Toml.Annotated`
        // DOM that ALSO ships the lossy `parse` projection this package used to
        // vendor as `Sources/Toml`. The module name stays `Toml`,
        // so every consumer's `import Toml` survives untouched; ConfigSchema
        // decodes the nested tree of `parse`. See that repo's README.
        // 2.0.0: `Toml.Value.arrayOfTables` now holds `[Toml.Row]` (row +
        // `SourceSpan`) and the `__line__` key is gone; the family unified on it
        // (chord#148). ConfigSchema's rows are these.
        // 3.0.0: the line-based strict scanner is retired and `parse` delegates
        // to `parseWithSpans` (swift-toml-edit#19) — a rewrite of the engine
        // BEHIND the same `parse` surface.
        // 3.0.2: a `[header]` without a key is in the tree, so ConfigSchema can
        // report an empty `[nope]`.
        // 4.0.0: `parseFlat` and its `Document` are gone, a dotted key inside an
        // inline table nests, and `parse` throws where a string in a multi-line
        // array crosses a line break. An app that also declares swift-toml-edit
        // raises its own requirement together with its sill pin: SwiftPM cannot
        // resolve one without the other.
        .package(url: "https://github.com/akira-toriyama/swift-toml-edit.git",
                 .upToNextMajor(from: "4.0.0")),

        // SwiftDraw (Zlib · zero deps · pure-Swift CoreGraphics SVG renderer,
        // macOS 10.15+) — ThemeKit's SVG rasterizer. The ONLY path that
        // resolves AND compiles on a CommandLineTools-only machine: ✗ NSImage's
        // direct SVG load is the private `_NSSVGImageRep` (nil on macOS 13);
        // ✗ asset catalogs need Xcode/actool. A ThemeKit-ONLY dependency — the
        // pure modules (Palette/…) never link it. See docs/ROADMAP.md item 1.
        //
        // PINNED to 0.24.x. No later release compiles under CommandLineTools:
        // each expands a macro whose plugin ships only inside Xcode.app —
        // `#Preview` (`PreviewsMacros`; `SVGView.swift` from 0.25.0, inside
        // `#if DEBUG`) and `@Entry` (`SwiftUIMacros`; `AsyncSVGView.swift`
        // from 0.29.0, in every configuration). Measured 2026-12-07 with
        // CommandLineTools alone (Swift 6.3.3), `swift build` of each release
        // tag: 0.24.0 builds, and the eleven tags from 0.25.0 to 0.31.0 fail.
        // 0.24.0 predates SVGView and gives the same `SVG(fileURL:)` /
        // `rasterize` / `NSImage(_:)` API.
        //
        // Dependabot keeps proposing a newer release, and the `build` job in
        // build.yml decides: the step "Build (CommandLineTools only)" in the
        // swift-build action of akira-toriyama/.github compiles this package
        // without Xcode, so the proposal is red until a release builds there.
        // Before that step existed, three proposals merged on a green run
        // (#181, #201, #228), and `brew install` of wand v10.1.1 failed on a
        // Mac without Xcode (t-8aaa).
        .package(url: "https://github.com/swhitty/SwiftDraw.git",
                 .upToNextMinor(from: "0.24.0")),
        // swiftlang/, NOT apple/ — the repo moved and `apple/` is the stale
        // redirect. SwiftPM derives the package identity from the URL, so a
        // consumer that pulls both hits "Conflicting identity for
        // swift-markdown", a warning SwiftPM says it will escalate to an error.
        .package(url: "https://github.com/swiftlang/swift-markdown.git", from: "0.4.0"),
    ],
    targets: [
        // Pure, Sendable, AppKit-free. The shared base.
        .target(name: "Palette", dependencies: ["EditDistance"]),

        // The Levenshtein distance behind the did-you-mean hints of CLIKit and
        // Palette, which do not depend on each other. `package` access and no
        // product, so no consumer can name it. Standard library only.
        .target(name: "EditDistance"),

        // Pure, Sendable, AppKit-free COMMAND-LINE GRAMMAR — the family's
        // `<tool> <domain> --<verb> [--<modifier> …]` shape as one table the
        // app declares (`Grammar`), from which CLIKit resolves argv, runs the
        // verb's handler, renders help and exits at one site. A pure atom
        // alongside Palette: zero AppKit, zero Palette. The rules are sill's;
        // the vocabulary, value meaning and handlers stay the app's.
        // docs/clikit.md.
        .target(name: "CLIKit", dependencies: ["EditDistance"]),

        // Pure, AppKit-free two-level LOGGER — the `/tmp/<app>.log` +
        // `<APP>_DEBUG` shape six apps carried as byte-similar copies
        // (facet / wand / perch / chord / halo / glance), lifted once. A
        // pure atom alongside CLIKit: zero AppKit, zero Palette. Mechanism
        // only — the app names itself and decides what to log; an extra
        // channel (chord's watch file) stays app-side.
        .target(name: "LogKit"),

        // AppKit-free CONFIG-FILE WATCHER — the `ConfigWatcher` four apps
        // carried as drifted copies (perch / facet / wand, chord inline),
        // lifted once. A pure atom alongside LogKit: Foundation + kqueue
        // (`DispatchSourceFileSystemObject`), zero AppKit, zero Palette.
        // Mechanism only — the app names the path and decides what a change
        // means; diagnostics leave through an optional `trace` callback, so
        // FileWatch does not depend on LogKit.
        .target(name: "FileWatch"),

        // AppKit-free LINK between a daemon and its own CLI — liveness, the
        // DistributedNotificationCenter command channel and the status file —
        // that facet / perch / wand carried as copies whose `pgrep -f`
        // liveness missed a daemon started through Homebrew's symlink (t-han2)
        // and failed open. Liveness is a lock file the daemon holds with
        // `flock` for its whole life (docs/daemon-link.md). Foundation only,
        // zero AppKit; DNC and flock make it macOS-specific. It depends on
        // CLIKit for the client verbs' `Outcome`, so "no daemon running" and
        // its exit 3 are written once.
        .target(name: "DaemonKit", dependencies: ["CLIKit"]),

        // Pure `*` / `?` match for the family's filters on bundle ids, window
        // titles and input sources. Standard library only.
        .target(name: "Glob"),

        // Pure conversion between CG (y down) and AppKit (y up) global screen
        // coordinates, for points and rects. Foundation only: the caller passes
        // the primary screen's height, so a `*Core` can link it.
        .target(name: "ScreenCoords"),

        // Pure, Sendable, AppKit-free GESTURE RECOGNITION — wand's mouse-
        // stroke recogniser, generalised. Turns timestamped points into a
        // coalesced 4-way direction string (`"DL"`); the app owns the action
        // table, the clock, and the input plumbing. A pure atom alongside
        // Palette / CLIKit: zero AppKit, zero Palette (only a `CGPoint` /
        // `TimeInterval` `Sample` convenience behind a CoreGraphics gate).
        // Mechanism only — `Gesture` owns no vocabulary and no timing.
        .target(name: "Gesture"),

        // Pure, Sendable, AppKit-free HEADLESS CORE for the stateful widgets —
        // selection resolution, roving-highlight math, ComboBox filter/reconcile,
        // Menu keycode→intent. ThemedList/ComboBox/Menu delegate to it as
        // byte-identical thin wrappers; #16/#17 SwiftUI will share the same core.
        // A pure leaf alongside Palette/Gesture/Motion: zero AppKit, zero Palette.
        .target(name: "ListCore"),

        // Pure, Sendable, AppKit-free GRID math — adaptive column count,
        // aspect-fit cell sizing, 2D roving-cursor navigation (ragged last row),
        // and selection reconciliation. The headless core behind ThemeKitUI's
        // native `ThemedGridView` (#17e); a pure leaf alongside Palette/ListCore:
        // zero AppKit, zero Palette (only CGSize/CGFloat behind a CoreGraphics
        // gate). The future `GridDnD.swift` (macOS-26 milestone) lands here.
        .target(name: "GridCore"),

        // Pure, Sendable, AppKit-free PIXEL-SPRITE atom — the arcade line-pets
        // as resolution-independent integer pixel grids: a `PixelSprite` (rows +
        // palette) and the circle-minus-mouth `pacManCells` wedge. A pure atom
        // alongside Palette / Gesture / CLIKit: zero AppKit, zero Palette
        // (sprite-internal detail colours are INTRINSIC, baked on the Effects
        // draw side). atan2 comes from Foundation. Mechanism only — no theming,
        // no clock.
        .target(name: "PixelArt"),

        // Dynamic atom: Sendable EffectSpec + (macOS) AppKit animator.
        // Declared before PaletteKit, which now depends on it. Depends on
        // Motion because the pixel line-pets (chomp mouth-flap / ghost
        // waddle) step their sprites with `Motion.frameStep`. Acyclic — Motion
        // is a pure leaf (it depends on nothing).
        .target(name: "Effects", dependencies: ["Palette", "ColorBridge", "PixelArt", "Motion"]),

        // `NSColor(_: HexColor)` and nothing else. Effects and PaletteKit both
        // re-export it, and that is how a consumer reaches it, so it is the one
        // public module without a product of its own.
        .target(name: "ColorBridge", dependencies: ["Palette"]),

        // Pure, Sendable, AppKit-free ONE-SHOT animation math — the
        // `ThemedTransition` namespace (named Duration/Easing tokens, a
        // `Tween` value, `progress`/`lerp`/`spring`/`dampedSine`). The
        // counterpart to Effects (which owns CYCLIC color motion); this owns
        // TRANSIENT play-once motion. A pure atom alongside Palette/CLIKit:
        // zero AppKit (only `CGRect` lerp overloads behind a CoreGraphics
        // gate), zero Palette — the math is theme-independent.
        .target(name: "Motion"),

        // AppKit resolver. Depends on Effects for the `ResolvedPalette.
        // animated(forTheme:at:)` live-accent helper (composes an
        // `Effects.AnimatedFrame` onto a resolved palette).
        .target(name: "PaletteKit", dependencies: ["Palette", "ColorBridge", "Effects"]),

        // AppKit shared WIDGET KIT — MUI-style themed UI parts.
        // PaletteKit resolves the theme; ThemeKit draws in it.
        // `ThemedTextField` (the first widget) is a rounded/outlined (+ filled
        // / standard) text field: floating label, leading/trailing SF
        // adornments, focus-accent transition, helper/error, IME-aware. Themed
        // by assigning `palette`. @MainActor / AppKit.
        .target(name: "ThemeKit",
                dependencies: ["PaletteKit", "Palette", "Motion", "ListCore",
                               .product(name: "SwiftDraw", package: "SwiftDraw")],
                // No `resources:` — the icon files under Resources/ are
                // embedded in source (IconAssets.generated.swift, written by
                // scripts/icon-assets.sh), so no consumer has a resource
                // bundle to ship or to find at run time. Icons.swift says why.
                exclude: ["Resources"]),

        // SwiftUI bridge layer atop ThemeKit — the family's `NSViewRepresentable`
        // wrappers (`ThemedButtonView`, `ThemedFieldView`, …) that host the REAL
        // AppKit widgets inside SwiftUI, so an app's *View* layer can drive sill
        // parts from an `NSHostingView` shell. The FIRST module in sill to import
        // SwiftUI — SwiftUI compiles on CommandLineTools; the Xcode-only hazard is
        // the `#Preview` macro/plugin, which these bridges DELIBERATELY avoid (a
        // static `previewFrozen`/`preview…` field on the widget gives deterministic
        // capture instead, same reason SwiftDraw is pinned < 0.25). prism is its
        // FIRST consumer (drops its in-tree bridges and `import ThemeKitUI` — no
        // drift). @MainActor / AppKit + SwiftUI; sits ABOVE ThemeKit and MUST
        // NEVER be a dependency of a pure `*Core` (a consumer linking only
        // `Palette` still links zero AppKit AND zero SwiftUI). Effects is declared
        // directly: `AnimatedBorderView` names `EffectSpec` in its own surface, and
        // ThemeKit only reaches Effects transitively (never re-exports it).
        // `Motion` + `PixelArt` are declared for the #17a effect bridges
        // (Particle/InkSplatter/PixelSprite/LinePets): they name
        // `ThemedTransition.frameStep` (Motion) and `PixelSprite`/
        // `pixelSize(cell:)` (PixelArt) directly (the canonical sprites/blitters
        // already arrive via Effects).
        .target(name: "ThemeKitUI",
                dependencies: ["ThemeKit", "PaletteKit", "Palette", "Effects", "Motion", "PixelArt", "GridCore"]),

        // Pure, Sendable, AppKit-free. One declarative `Spec<Root>` that
        // BOTH decodes a `config.toml` (over `Toml`) and emits its JSON
        // Schema for taplo — so the two can never drift. A pure atom
        // alongside Palette (zero AppKit, zero Palette); its `Toml`
        // dependency is now the external swift-toml-edit package.
        .target(name: "ConfigSchema",
                dependencies: [.product(name: "Toml", package: "swift-toml-edit")]),

        // MarkdownKitUI now renders via an NSTextView (floor-3) renderer that parses
        // swift-markdown directly — the old pure `MarkdownKit` (MarkdownBlock model)
        // had no consumer left and was retired (#17f re-architecture).
        .target(
            name: "MarkdownKitUI",
            dependencies: ["PaletteKit", "Palette",
                           .product(name: "Markdown", package: "swift-markdown")]),

        // `prism` — the theme PREVIEW app. The one place in sill with a
        // config.toml. Renders every catalog theme (all roles + font +
        // its OWN mock chrome specimens — never imports an app's View, so
        // no drift debt). The visual verification bench for the catalog.
        .executableTarget(name: "prism", dependencies: ["Palette", "PaletteKit", "Effects", "Motion", "ThemeKit", "ThemeKitUI", "PixelArt", "MarkdownKitUI", "GridCore"]),

        // Shared helpers for the widget test targets, here and in the apps
        // (test targets can't depend on each other, so this is a plain target).
        // The assertions are `#if canImport(XCTest)`-gated to keep the CLT
        // `swift build` bar; the rasteriser needs no XCTest and compiles
        // everywhere.
        .target(name: "TestSupport"),
        .testTarget(name: "TestSupportTests", dependencies: ["TestSupport"]),

        .testTarget(name: "PaletteTests", dependencies: ["Palette"]),
        // MemberImportVisibility: without it a file sees the members of modules
        // it never imported, and HexColorPaletteKitOnlyTests would compile even
        // if PaletteKit stopped re-exporting ColorBridge.
        .testTarget(name: "PaletteKitTests", dependencies: ["PaletteKit", "Effects"],
                    swiftSettings: [.enableUpcomingFeature("MemberImportVisibility")]),
        .testTarget(name: "ThemeKitTests", dependencies: ["ThemeKit", "PaletteKit", "Palette", "Effects", "TestSupport"]),
        .testTarget(name: "ThemeKitUITests", dependencies: ["ThemeKitUI", "PaletteKit", "Palette", "ThemeKit", "ListCore", "TestSupport"]),
        .testTarget(name: "MarkdownKitUITests", dependencies: ["MarkdownKitUI", "PaletteKit", "Palette"]),
        .testTarget(name: "EffectsTests", dependencies: ["Effects", "Palette", "PixelArt", "Motion"],
                    swiftSettings: [.enableUpcomingFeature("MemberImportVisibility")]),
        .testTarget(name: "MotionTests", dependencies: ["Motion"]),
        .testTarget(name: "ConfigSchemaTests",
                    dependencies: ["ConfigSchema", "Palette",
                                   .product(name: "Toml", package: "swift-toml-edit")]),
        .testTarget(name: "CLIKitTests", dependencies: ["CLIKit"]),
        .testTarget(name: "LogKitTests", dependencies: ["LogKit"]),
        .testTarget(name: "FileWatchTests", dependencies: ["FileWatch"]),
        .testTarget(name: "DaemonKitTests", dependencies: ["DaemonKit", "CLIKit"]),
        .testTarget(name: "GlobTests", dependencies: ["Glob"]),
        .testTarget(name: "ScreenCoordsTests", dependencies: ["ScreenCoords"]),
        .testTarget(name: "GestureTests", dependencies: ["Gesture"]),
        .testTarget(name: "ListCoreTests", dependencies: ["ListCore"]),
        .testTarget(name: "GridCoreTests", dependencies: ["GridCore"]),
        .testTarget(name: "PixelArtTests", dependencies: ["PixelArt"]),
        .testTarget(name: "prismTests", dependencies: ["prism"]),
    ]
)

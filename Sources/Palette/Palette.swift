// Palette — the pure, Sendable, AppKit-free theme layer.
//
// A `ThemeSpec` is a value-type description of a theme: hex colors as
// `UInt32` (0xRRGGBB), a `FontKind` enum, and OPTIONAL overrides of the
// derived trio (border / hover / selection) + secondary. PaletteKit
// turns a `ThemeSpec` into resolved `NSColor`s with the derive recipe.
//
// Role names follow a Tailwind-style semantic vocabulary
// (background / foreground / muted / primary / secondary / …) so the
// shared theme contract reads the same across the app family.
//
// This module imports nothing platform-specific, so a consumer that
// only wants the spec (CLI validation, tests, a non-AppKit renderer)
// links zero AppKit.
//
// IMPORTANT naming: the primary public type is `ThemeSpec`, NOT
// `Palette`. The module is named `Palette`; keeping the type distinct
// avoids the `Palette.Palette` / umbrella-typealias problem
// swift-collections hits with `DequeModule.Deque`.

import Foundation   // for `Double`, `floor`; NO AppKit / CoreGraphics.

/// An sRGB color stored as `0xRRGGBB` plus an alpha in `0...1`. Pure
/// value type so the spec stays `Sendable` without AppKit. PaletteKit
/// materializes it to an `NSColor`.
public struct HexColor: Sendable, Hashable {
    /// `0xRRGGBB`. The high byte is ignored.
    public var rgb: UInt32
    /// `0...1`. Defaults to opaque.
    public var alpha: Double

    public init(_ rgb: UInt32, _ alpha: Double = 1) {
        self.rgb = rgb & 0xFF_FFFF
        self.alpha = alpha
    }

    public var r: Double { Double((rgb >> 16) & 0xFF) / 255 }
    public var g: Double { Double((rgb >> 8) & 0xFF) / 255 }
    public var b: Double { Double(rgb & 0xFF) / 255 }

    /// Perceived luminance (Rec. 601 weights), `0...1`. Drives the
    /// dark-vs-light branch of the derive recipe.
    public var luminance: Double { 0.299 * r + 0.587 * g + 0.114 * b }

    /// A copy at a new alpha.
    public func withAlpha(_ a: Double) -> HexColor { HexColor(rgb, a) }
}

/// Which font family a theme draws with. `.menu` is the system UI font
/// at the standard control size — used by the `system` preset so it
/// matches native menus.
public enum FontKind: Sendable, Hashable, CaseIterable {
    case system, mono, rounded, menu
}

/// How a theme's background + base inks are sourced. Replaces the old
/// `background == nil && usesSystemPrimary` resolve gate with an explicit
/// mode so the real cases are distinct — and a case the old gate could
/// not express (concrete fill BUT live OS inks) becomes representable.
///
///   * `.vibrancy`      — no opaque fill (`background == nil`); an
///     `NSVisualEffectView` shows through and the base inks come from the
///     OS (label / secondaryLabel / controlAccent). The `system` preset.
///   * `.fixed`         — a concrete authored `background` with static
///     authored inks. Every editor preset (terminal / dracula / …).
///   * `.systemDynamic` — a concrete authored `background` BUT live OS
///     inks (label / controlAccent), non-adaptive. perch's translucent
///     system pill (a fixed dark fill whose accent tracks the OS) is the
///     witness; unexpressible under the `background == nil` gate.
public enum BackgroundMode: Sendable, Hashable, CaseIterable {
    case vibrancy, fixed, systemDynamic
}

/// `primary == systemPrimarySentinel` (0) means "use the OS
/// `controlAccentColor`" — resolved in PaletteKit, kept out of the pure
/// spec. No real theme uses pure black as a primary accent, so 0 is safe
/// as a sentinel.
public let systemPrimarySentinel: UInt32 = 0

/// Default error/destructive hue when a theme doesn't override it.
public let defaultErrorHex: UInt32 = 0xEF4444

/// One theme, described purely. Theme authors set the FOUR required hues
/// (background / foreground / muted / primary) + font plus optional
/// knobs; PaletteKit derives border / hover / selection / secondary /
/// tertiary from background-luminance + primary unless the matching
/// override is set.
///
/// `background == nil` means "fall through to system vibrancy" (the
/// `system` preset). `primary == systemPrimarySentinel` (0) means
/// "OS control-accent". `backgroundAlpha == nil` means opaque.
public struct ThemeSpec: Sendable, Hashable {
    /// `nil` = vibrancy fall-through (no opaque fill).
    public var background: HexColor?
    /// Primary text ink.
    public var foreground: HexColor
    /// Secondary text / comments / line numbers.
    public var muted: HexColor
    /// Signature accent. `rgb == systemPrimarySentinel` (0) ⇒ OS control-accent.
    public var primary: HexColor
    /// Destructive / error hue.
    public var error: HexColor
    public var font: FontKind

    /// Optional secondary accent. `nil` ⇒ PaletteKit derives a
    /// complementary hue from `primary`.
    public var secondary: HexColor?
    /// Optional override of the derived divider/hairline.
    public var border: HexColor?
    /// Optional override of the derived hover fill.
    public var hover: HexColor?
    /// Optional override of the derived selection fill.
    public var selection: HexColor?
    /// Optional panel-background alpha (`nil` ⇒ opaque). Lets perch's
    /// translucent pill and facet's opaque panel share one spec.
    public var backgroundAlpha: Double?

    /// How `background` + base inks are sourced. Defaults from
    /// `background`: `.vibrancy` when nil, else `.fixed`. Set
    /// `.systemDynamic` for a concrete fill that still wants live OS inks
    /// (perch's system pill).
    public var backgroundMode: BackgroundMode
    /// Optional third text tier (least-emphasis captions). `nil` ⇒
    /// PaletteKit derives `foreground @ 0.55` (or `.tertiaryLabelColor`
    /// when the inks are OS-dynamic).
    public var tertiary: HexColor?

    public init(
        background: HexColor?,
        foreground: HexColor,
        muted: HexColor,
        primary: HexColor,
        font: FontKind,
        error: HexColor = HexColor(defaultErrorHex),
        secondary: HexColor? = nil,
        border: HexColor? = nil,
        hover: HexColor? = nil,
        selection: HexColor? = nil,
        backgroundAlpha: Double? = nil,
        backgroundMode: BackgroundMode? = nil,
        tertiary: HexColor? = nil
    ) {
        self.background = background
        self.foreground = foreground
        self.muted = muted
        self.primary = primary
        self.font = font
        self.error = error
        self.secondary = secondary
        self.border = border
        self.hover = hover
        self.selection = selection
        self.backgroundAlpha = backgroundAlpha
        self.backgroundMode = backgroundMode ?? (background == nil ? .vibrancy : .fixed)
        self.tertiary = tertiary
    }

    /// True when `primary` is the OS-control-accent sentinel.
    public var usesSystemPrimary: Bool { primary.rgb == systemPrimarySentinel }
    /// True when base inks should come from the OS rather than the spec
    /// (`.vibrancy` or `.systemDynamic`). Drives PaletteKit's resolve gate.
    public var usesSystemColors: Bool { backgroundMode != .fixed }
    /// True when `background` is treated as light by the derive recipe.
    /// `nil` background (vibrancy) is treated as dark.
    public var isLight: Bool { (background?.luminance ?? 0) > 0.5 }
}

//
// The Phase V curated catalog: a curated set of user-facing color themes
// + the structural `system` preset. LEAN: a dark preset only stores border /
// hover / selection / tertiary when it DEVIATES from the derive recipe.
// The dark editor presets store NONE of the trio — PaletteKit derives the
// exact values (neutral@0.10 / neutral@0.05 / primary@0.18) from their
// dark background. Light / special presets store the trio explicitly
// (the dark-ink recipe would derive invisible white-alpha on a light bg).
//
// `system` is special: background nil (vibrancy), primary sentinel 0,
// font menu.

extension ThemeSpec {

    // --- Favorites / special ------------------------------------------

    /// terminal — classic phosphor green-on-near-black. Vivid green
    /// primary, warm amber secondary, soft green-tinted foreground.
    /// (Merges the old `hacker` preset; the old Tokyo-Night `terminal`
    /// is retired — Tokyo Night now lives in `tokyo-hack`.)
    public static let terminal = ThemeSpec(
        background: HexColor(0x050805), foreground: HexColor(0x9BFEDA),
        muted: HexColor(0x3E7D5C), primary: HexColor(0x33FF66), font: .mono,
        error: HexColor(0xFF3B3B),
        secondary: HexColor(0xFFB000))

    /// chomp — arcade Pac-Man look (yellow on a black maze, neon-blue walls,
    /// ghost-red error). A CROSS-APP playful theme: facet, perch and wand
    /// accept `theme = chomp` and share this palette. The matching animated
    /// border, `EffectSpec.chomp`, is also halo's `effect = "chomp"`.
    /// A dark theme, so hover derives normally; border (wall-blue) and
    /// selection (yellow) are explicit because the arcade identity needs
    /// those exact hues.
    public static let chomp = ThemeSpec(
        background: HexColor(0x000000), foreground: HexColor(0xFFEA00),
        muted: HexColor(0xB39C1A), primary: HexColor(0xFFEA00), font: .mono,
        error: HexColor(0xFF0000),
        secondary: HexColor(0x2121FF),
        border: HexColor(0x2121FF, 0.55),
        selection: HexColor(0xFFEA00, 0.18))

    /// rainbow — loud max-saturation set. White on near-black violet;
    /// high-contrast neutrals (white@0.14 / 0.07) + selection primary@0.22,
    /// all of which deviate from the recipe ⇒ explicit. Owns the loud
    /// full-spectrum neon slot.
    public static let rainbow = ThemeSpec(
        background: HexColor(0x0D0B14), foreground: HexColor(0xFFFFFF),
        muted: HexColor(0x8C84B0), primary: HexColor(0xFF2D95), font: .rounded,
        secondary: HexColor(0x2BE0FF),
        border: HexColor(0xFFFFFF, 0.14),
        hover: HexColor(0xFFFFFF, 0.07),
        selection: HexColor(0xFF2D95, 0.22))

    // --- Neon-on-black candidates (proposals) -------------------------
    // High-visibility neon primary/secondary on a near-pure-black base,
    // in the terminal/chomp family. Dark presets: only bg/fg/muted/primary/
    // secondary/error stored; the border/hover/selection trio derives.

    /// Aurora Flux — neon emerald-mint + electric violet on void black
    /// (Night Owl / Aura lineage; Tailwind emerald→teal + purple/fuchsia).
    public static let auroraFlux = ThemeSpec(
        background: HexColor(0x03070A), foreground: HexColor(0xCDFBEF),
        muted: HexColor(0x4E6F69), primary: HexColor(0x1EFFB0), font: .mono,
        error: HexColor(0xFF456B),
        secondary: HexColor(0xCE5BFF))

    /// Acidwave — fuchsia magenta + jade emerald (Tailwind 400s), rounded
    /// (SynthWave '84 / Aura).
    public static let acidwave = ThemeSpec(
        background: HexColor(0x06030A), foreground: HexColor(0xE8DDF5),
        muted: HexColor(0x7A6B8F), primary: HexColor(0xE879F9), font: .rounded,
        error: HexColor(0xFB4D6A),
        secondary: HexColor(0x34D399))

    /// Neon Noir — cyberpunk electric cyan + hot magenta on true black
    /// (Cyberpunk 2077 / Bluloco; Tailwind cyan-400).
    public static let neonNoir = ThemeSpec(
        background: HexColor(0x04060A), foreground: HexColor(0xD6FBFF),
        muted: HexColor(0x4A6E7A), primary: HexColor(0x22D3EE), font: .mono,
        error: HexColor(0xFF3355),
        secondary: HexColor(0xFF2EC4))

    /// Outrun — SynthWave violet-magenta + sunset coral, rounded
    /// (SynthWave '84 / Outrun sun-gradient).
    public static let outrun = ThemeSpec(
        background: HexColor(0x040208), foreground: HexColor(0xF2E9FF),
        muted: HexColor(0x7A5C9E), primary: HexColor(0xC724FF), font: .rounded,
        error: HexColor(0xFF3B6B),
        secondary: HexColor(0xFF7847))

    /// Blacklight — UV proton-violet + acid-lime hazard pair on void black
    /// (SynthWave '84 / Andromeda; Tailwind violet + lime-400).
    public static let blacklight = ThemeSpec(
        background: HexColor(0x030206), foreground: HexColor(0xF3E8FF),
        muted: HexColor(0x6B5B95), primary: HexColor(0xBD3FFF), font: .mono,
        error: HexColor(0xFF2D55),
        secondary: HexColor(0xCCFF00))

    // --- Pitch-black cyberpunk quartet (neon-noir lineage) ------------
    // The same high-visibility neon-on-black recipe as neon-noir, but on a
    // PURE #000000 base (no blue/violet hint) for the loudest contrast.
    // Dark presets: bg/fg/muted/primary/secondary/error only; trio derives.

    /// Synthwave — neon-noir's two colours with the lead flipped: HOT
    /// MAGENTA primary + electric-cyan secondary on pitch black (Hotline
    /// Miami / SynthWave '84). Keeps neon-noir's visibility, new identity.
    public static let synthwave = ThemeSpec(
        background: HexColor(0x000000), foreground: HexColor(0xFFE3FA),
        muted: HexColor(0x7E5577), primary: HexColor(0xFF2EC4), font: .mono,
        error: HexColor(0xFF3355),
        secondary: HexColor(0x22D3EE))

    /// Ghostwire — neon-noir's direct successor: electric-cyan primary + hot
    /// magenta secondary, but on pitch black with the cyan pushed brighter
    /// (Ghostwire: Tokyo). neon-noir, blacker and louder.
    public static let ghostwire = ThemeSpec(
        background: HexColor(0x000000), foreground: HexColor(0xD6FBFF),
        muted: HexColor(0x466A78), primary: HexColor(0x00E5FF), font: .mono,
        error: HexColor(0xFF3355),
        secondary: HexColor(0xFF2EC4))

    /// Cyberpunk — the franchise's signature acid-yellow primary + electric
    /// cyan secondary on pitch black (Cyberpunk 2077). The acid (green-
    /// leaning) yellow keeps it distinct from chomp's pure arcade yellow.
    public static let cyberpunk = ThemeSpec(
        background: HexColor(0x000000), foreground: HexColor(0xF3F7E2),
        muted: HexColor(0x6E7A4A), primary: HexColor(0xFCEE0A), font: .mono,
        error: HexColor(0xFF3344),
        secondary: HexColor(0x00E5FF))

    /// Tron — electric-azure primary + neon-orange secondary on pitch black
    /// (Tron / Blade Runner night). The only blue-primary / orange-secondary
    /// pair in the catalog — maximally differentiated from the rest.
    public static let tron = ThemeSpec(
        background: HexColor(0x000000), foreground: HexColor(0xDCEFFF),
        muted: HexColor(0x4F6A82), primary: HexColor(0x12A5FF), font: .mono,
        error: HexColor(0xFF3355),
        secondary: HexColor(0xFF6A1A))

    // --- Contrast-verified neon (WCAG-clean by construction) ----------
    // A trio designed AFTER the catalog contrast sweep (ContrastSweepTests),
    // applying what it taught: every legibility pair clears its WCAG floor
    // with margin and needs NO exception — neon that's loud AND legible.
    // Dark presets: bg/fg/muted/primary/secondary/error only; the
    // border/hover/selection trio derives from the near-black base.

    /// biolume — deep-sea bioluminescence (nature): a glowing aqua-jade
    /// primary + jelly-violet secondary on abyss black. The catalog's
    /// "quiet but neon" aqua slot — distinct from terminal's phosphor green
    /// and aurora-flux's emerald+violet by the blue-green jade lead.
    public static let biolume = ThemeSpec(
        background: HexColor(0x02070A), foreground: HexColor(0xD6FFF4),
        muted: HexColor(0x5E9A90), primary: HexColor(0x00F5D4), font: .rounded,
        error: HexColor(0xFF5E6C),
        secondary: HexColor(0xB06BFF))

    /// midas — neon gold (magic / luxe): a true rich-gold primary, a hue no
    /// other theme LEADS with (cyberpunk acid-yellow, chomp arcade-yellow,
    /// ember orange, arcane gold-as-secondary), against a cool electric teal
    /// on warm pure black.
    public static let midas = ThemeSpec(
        background: HexColor(0x050402), foreground: HexColor(0xFFF4DA),
        muted: HexColor(0x96804E), primary: HexColor(0xFFD23F), font: .mono,
        error: HexColor(0xFF4D5E),
        secondary: HexColor(0x2DE2C8))

    /// spectre — haunted phantom glow (spooky / game): an eerie phantom-green
    /// primary + bruise-violet secondary on ink black. A spooky MOOD the
    /// catalog lacks — distinct from terminal's hacker green and toxic's rave
    /// lime by the pale, cold, ghostly cast.
    public static let spectre = ThemeSpec(
        background: HexColor(0x04060A), foreground: HexColor(0xEAF7EE),
        muted: HexColor(0x61856E), primary: HexColor(0x7CFFB0), font: .mono,
        error: HexColor(0xFF4D6D),
        secondary: HexColor(0x9B5CFF))

    // --- Animated neon family (theme + EffectSpec pairs) --------------
    // The second wave of `chomp`'s "playful animated themes" family (DESIGN
    // §3): each is a pure-#000000 neon theme that ALSO ships a matching
    // `EffectSpec.<name>` so `theme = <name>` animates (still's card glows +
    // cycles; apps cycle the accent via `animatedPalette`). Hues were chosen
    // to fill the catalog's gaps — the cool space (cyan/violet/magenta/green)
    // was crowded, so this family leans WARM (the sparse end) plus one
    // mystical indigo. Dark presets: bg/fg/muted/primary/secondary/error
    // only; the border/hover/selection trio derives from the black base.

    /// voltage — high-voltage electric storm: an arc-cyan core discharging
    /// through violet, white lightning in the flash. Cooler/whiter-flashing
    /// than the saturated catalog cyans (its identity is the white strobe).
    public static let voltage = ThemeSpec(
        background: HexColor(0x000000), foreground: HexColor(0xE6FAFF),
        muted: HexColor(0x3E6E82), primary: HexColor(0x18D7FF), font: .mono,
        error: HexColor(0xFF3355),
        secondary: HexColor(0xB86BFF))

    /// toxic — radioactive hazmat rave: a toxic-lime lead (the only catalog
    /// theme to LEAD with lime) crossed with ultraviolet. Pulses through the
    /// green spectrum.
    public static let toxic = ThemeSpec(
        background: HexColor(0x000000), foreground: HexColor(0xECFFD6),
        muted: HexColor(0x5A7A2E), primary: HexColor(0x9EFF00), font: .mono,
        error: HexColor(0xFF3355),
        secondary: HexColor(0xB14BFF))

    /// ember — molten forge: incandescent orange + gold, the catalog's first
    /// WARM-lead neon. Flickers like forge-fire.
    public static let ember = ThemeSpec(
        background: HexColor(0x000000), foreground: HexColor(0xFFE9D6),
        muted: HexColor(0x8A5A2E), primary: HexColor(0xFF7A1A), font: .mono,
        error: HexColor(0xFF2D55),
        secondary: HexColor(0xFFC400))

    /// solar-veil — sunset afterglow (nature): a ROSE-CORAL primary — a hue
    /// no other theme leads with — bleeding into apricot. Rounded for a soft
    /// dusk feel. Distinct from ember (orange) by the pink-shifted lead.
    public static let solarVeil = ThemeSpec(
        background: HexColor(0x000000), foreground: HexColor(0xFFEDE4),
        muted: HexColor(0xA86B5E), primary: HexColor(0xFF5C7A), font: .rounded,
        error: HexColor(0xFF2D55),
        secondary: HexColor(0xFFB44A))

    /// molten-vein — fresh lava (nature): a hot RED-orange incandescence
    /// (near-red, distinct from ember's amber-orange) veined with sulfur
    /// chartreuse-gold — a red→sulfur heat gradient no warm theme owns.
    public static let moltenVein = ThemeSpec(
        background: HexColor(0x000000), foreground: HexColor(0xFFEDDA),
        muted: HexColor(0x8C4A2E), primary: HexColor(0xFF3D14), font: .mono,
        error: HexColor(0xFF1744),
        secondary: HexColor(0xE5E219))

    /// coin-op — arcade cabinet (retro game): siren-scarlet + electric CRT
    /// blue, a marquee/police-light pairing on pure black, with a white
    /// strobe in the flash. The catalog's first RED-lead theme.
    public static let coinOp = ThemeSpec(
        background: HexColor(0x000000), foreground: HexColor(0xFFF2EC),
        muted: HexColor(0xA14A3E), primary: HexColor(0xFF2A1A), font: .mono,
        error: HexColor(0xFF3D6E),
        secondary: HexColor(0x1565FF))

    /// arcane — mystical spellcraft (magic): a deep indigo-violet plasma
    /// crowned with rune-gold — the bluest/deepest of the violet cluster
    /// (clear of blacklight/outrun's magenta-violets), and violet+gold is a
    /// pairing no catalog theme has. Rounded for a soft ritual glow.
    public static let arcane = ThemeSpec(
        background: HexColor(0x000000), foreground: HexColor(0xF0E9FF),
        muted: HexColor(0x6A5AB0), primary: HexColor(0x7B3FF2), font: .rounded,
        error: HexColor(0xFF4D6D),
        secondary: HexColor(0xFFC83D))

    // --- Muted black-based family (calm, NON-neon) --------------------
    // The counterpoint to the animated neon family: deep near-black bases
    // with DESATURATED, sophisticated accents — static + quiet, no effect.
    // Fills the catalog's "black but calm" gap (everything black-based was
    // loud neon; the editor darks are grey-ish, not black). Dark presets:
    // bg/fg/muted/primary/secondary/error only; the border/hover/selection
    // trio derives from the near-black base.

    /// dusk — muted dusty-rose + sage pastel on a plum-tinted near-black.
    /// Desaturated and elegant (solar-veil's rose, cooled and quieted).
    public static let dusk = ThemeSpec(
        background: HexColor(0x0C0A0E), foreground: HexColor(0xE8E2E6),
        muted: HexColor(0x6E6470), primary: HexColor(0xD69BA8), font: .rounded,
        error: HexColor(0xD98A8A),
        secondary: HexColor(0x9DBF9E))

    /// clay — earthy terracotta + olive on a warm near-black. Organic,
    /// craft, grounded; muted where gruvbox/tron oranges are saturated.
    public static let clay = ThemeSpec(
        background: HexColor(0x0E0A07), foreground: HexColor(0xEDE3D6),
        muted: HexColor(0x7A6655), primary: HexColor(0xC97B5A), font: .system,
        error: HexColor(0xC85A4A),
        secondary: HexColor(0xA8A05E))

    /// gemstone — deep emerald + amethyst on velvet black, garnet error
    /// (lifted in value to clear WCAG AA on the velvet-black base).
    /// Jewel-rich but NOT neon: lower-value, velvet saturation.
    public static let gemstone = ThemeSpec(
        background: HexColor(0x08070C), foreground: HexColor(0xE6E0EC),
        muted: HexColor(0x5E5870), primary: HexColor(0x2FA37C), font: .system,
        error: HexColor(0xD9536E),
        secondary: HexColor(0x9E6BC4))

    /// graphite — monochrome ink: a cool-silver primary + warm-taupe
    /// secondary (a warm/cool grey duo, identity without colour) on ink
    /// black. The catalog's only near-achromatic theme; minimal + modern.
    public static let graphite = ThemeSpec(
        background: HexColor(0x0A0A0B), foreground: HexColor(0xDDE0E3),
        muted: HexColor(0x5A6068), primary: HexColor(0x9FB0C0), font: .mono,
        error: HexColor(0xC77B7B),
        secondary: HexColor(0xC0A98E))

    // --- Reference themes (Tommy-linked) ------------------------------

    /// Cobalt2 (Wes Bos) — deep cobalt-blue, signature bright gold.
    public static let cobalt2 = ThemeSpec(
        background: HexColor(0x193549), foreground: HexColor(0xFFFFFF),
        muted: HexColor(0xAAAAAA), primary: HexColor(0xFFC600), font: .mono,
        error: HexColor(0xFF5C57),
        secondary: HexColor(0x0088FF))

    /// Shades of Purple (ahmadawais) — purple-indigo, golden-yellow accent.
    public static let shadesOfPurple = ThemeSpec(
        background: HexColor(0x2D2B55), foreground: HexColor(0xFFFFFF),
        muted: HexColor(0xA599E9), primary: HexColor(0xFAD000), font: .mono,
        error: HexColor(0xEC3A37),
        secondary: HexColor(0x9EFFFF))

    /// Tokyo Hack (ajshortt) — midnight-indigo, red-orange chrome. The
    /// catalog's Tokyo-Night lineage (old `terminal` retired).
    public static let tokyoHack = ThemeSpec(
        background: HexColor(0x18173E), foreground: HexColor(0xFFFFFF),
        muted: HexColor(0x6470B0), primary: HexColor(0xE84B3C), font: .mono,
        error: HexColor(0xFA6771),
        secondary: HexColor(0xF08DF0))

    // --- Popular ------------------------------------------------------

    /// GitHub Dark — the most-installed theme. Link-blue, success-green.
    public static let githubDark = ThemeSpec(
        background: HexColor(0x0D1117), foreground: HexColor(0xE6EDF3),
        muted: HexColor(0x8B949E), primary: HexColor(0x2F81F7), font: .mono,
        error: HexColor(0xF85149),
        secondary: HexColor(0x3FB950))

    /// Dracula — vivid dark. Signature purple, brand-iconic pink secondary.
    public static let dracula = ThemeSpec(
        background: HexColor(0x282A36), foreground: HexColor(0xF8F8F2),
        muted: HexColor(0x6272A4), primary: HexColor(0xBD93F9), font: .mono,
        error: HexColor(0xFF5555),
        secondary: HexColor(0xFF79C6))

    /// Catppuccin Mocha — soft pastel dark. Mauve primary, pastel-blue
    /// secondary; muted deepened to widen the gap from dracula.
    public static let catppuccinMocha = ThemeSpec(
        background: HexColor(0x1E1E2E), foreground: HexColor(0xCDD6F4),
        muted: HexColor(0x6C7086), primary: HexColor(0xCBA6F7), font: .mono,
        error: HexColor(0xF38BA8),
        secondary: HexColor(0x89B4FA))

    /// Gruvbox — retro warm dark. Orange primary, aqua secondary; gruvbox
    /// bright-red error, lightened to clear WCAG AA on the #282828 base
    /// (gruvbox ships no error hue, so this replaces sill's default red and
    /// stays clearly red against the orange primary).
    public static let gruvbox = ThemeSpec(
        background: HexColor(0x282828), foreground: HexColor(0xEBDBB2),
        muted: HexColor(0x928374), primary: HexColor(0xFE8019), font: .mono,
        error: HexColor(0xFC6452),
        secondary: HexColor(0x8EC07C))

    // --- Light --------------------------------------------------------

    /// GitHub Light — clean daytime white. Link-blue / purple, ink-alpha
    /// neutrals (explicit because the dark recipe derives wrong on light).
    public static let githubLight = ThemeSpec(
        background: HexColor(0xFFFFFF), foreground: HexColor(0x1F2328),
        muted: HexColor(0x6E7781), primary: HexColor(0x0969DA), font: .system,
        error: HexColor(0xCF222E),
        secondary: HexColor(0x8250DF),
        border: HexColor(0x1F2328, 0.10),
        hover: HexColor(0x1F2328, 0.05),
        selection: HexColor(0x0969DA, 0.18))

    // --- Structural ---------------------------------------------------

    /// Native vibrancy + dynamic system colors. background nil (vibrancy),
    /// primary sentinel 0 (OS control-accent), font menu. The trio is
    /// resolved against system colors in PaletteKit (it can't be a hex
    /// here), so it stays nil and PaletteKit special-cases `system`.
    public static let system = ThemeSpec(
        background: nil, foreground: HexColor(0x000000), muted: HexColor(0x000000),
        primary: HexColor(systemPrimarySentinel), font: .menu)
}

/// The catalog as a TYPE: each case is one member, its `rawValue` the
/// user-facing name and `spec` the palette behind it. `canonicalThemeNames`
/// and `paletteFor` both derive from it. Declaration order IS the
/// user-facing catalog order (favorites → reference → popular → light →
/// structural); `allCases` preserves it.
///
/// Why an enum and not the `(name, spec)` tuple table it replaces: that
/// table was `private`, so a member's only public trace was its string
/// inside `canonicalThemeNames: [String]` — an array whose SIGNATURE never
/// changes no matter which names are in it. A cut was therefore invisible
/// to an API diff, and `catppuccin-latte` shipped as a MINOR in v1.36.0 and
/// broke wand at its next pin bump. As cases,
/// members are DECLARATIONS: `swift package diagnose-api-breaking-changes`
/// reports a cut as `EnumElement Theme.x has been removed`, so the version
/// has to tell the truth. Same shape as `LinePet` below — the pattern this
/// file already treats as its best.
public enum Theme: String, Sendable, Hashable, CaseIterable {
    case terminal, chomp, rainbow
    case auroraFlux = "aurora-flux"
    case acidwave
    case neonNoir = "neon-noir"
    case outrun, blacklight
    case synthwave, ghostwire, cyberpunk, tron
    case biolume, midas, spectre
    case voltage, toxic, ember
    case solarVeil = "solar-veil"
    case moltenVein = "molten-vein"
    case coinOp = "coin-op"
    case arcane
    case dusk, clay, gemstone, graphite
    case cobalt2
    case shadesOfPurple = "shades-of-purple"
    case tokyoHack = "tokyo-hack"
    case githubDark = "github-dark"
    case dracula
    case catppuccinMocha = "catppuccin-mocha"
    case gruvbox
    case githubLight = "github-light"
    case system

    /// The palette behind this member. Exhaustive by construction — a new
    /// case does not COMPILE until it has an arm here, so a name and its
    /// spec cannot drift apart (the pre-0.6.0 hand-copy's failure mode,
    /// now enforced by the type checker rather than by a test).
    public var spec: ThemeSpec {
        switch self {
        case .terminal:        return .terminal
        case .chomp:           return .chomp
        case .rainbow:         return .rainbow
        case .auroraFlux:      return .auroraFlux
        case .acidwave:        return .acidwave
        case .neonNoir:        return .neonNoir
        case .outrun:          return .outrun
        case .blacklight:      return .blacklight
        case .synthwave:       return .synthwave
        case .ghostwire:       return .ghostwire
        case .cyberpunk:       return .cyberpunk
        case .tron:            return .tron
        case .biolume:         return .biolume
        case .midas:           return .midas
        case .spectre:         return .spectre
        case .voltage:         return .voltage
        case .toxic:           return .toxic
        case .ember:           return .ember
        case .solarVeil:       return .solarVeil
        case .moltenVein:      return .moltenVein
        case .coinOp:          return .coinOp
        case .arcane:          return .arcane
        case .dusk:            return .dusk
        case .clay:            return .clay
        case .gemstone:        return .gemstone
        case .graphite:        return .graphite
        case .cobalt2:         return .cobalt2
        case .shadesOfPurple:  return .shadesOfPurple
        case .tokyoHack:       return .tokyoHack
        case .githubDark:      return .githubDark
        case .dracula:         return .dracula
        case .catppuccinMocha: return .catppuccinMocha
        case .gruvbox:         return .gruvbox
        case .githubLight:     return .githubLight
        case .system:          return .system
        }
    }
}

/// Canonical theme names accepted by `--theme=`. Single source of truth
/// so a CLI can reject typos. Includes the `random` meta-name.
public let canonicalThemeNames: [String] = Theme.allCases.map(\.rawValue) + ["random"]

/// Map a raw `--theme=…` value to a `ThemeSpec`, or `nil` when the name is
/// not in the catalog. Case-insensitive; `random` picks a concrete
/// non-system theme each call. Pure — no AppKit.
///
/// FAILABLE by design (v2 removed the old `?? .terminal` fallback): every
/// consumer app had hand-written its own loud reject around the total
/// version, because a made-up `terminal` answer masks both a user typo and
/// a retired catalog member. On `nil`, apps choose the policy: clamp
/// (`?? Theme.terminal.spec`), or reject loudly with `suggest(_:)` /
/// `retiredTheme(_:)` for the hint.
///
/// Prefer `Theme.x.spec` when the theme is a compile-time identity rather
/// than user input — the typed member can't rot when the catalog changes.
public func paletteFor(_ raw: String) -> ThemeSpec? {
    let s = raw.lowercased()
    if s == "random" {
        let pool = Theme.allCases.filter { $0 != .system }
        return (pool.randomElement() ?? .terminal).spec
    }
    return Theme(rawValue: s)?.spec
}

//
// The NAME lists for the dynamic-effect catalog live HERE — not in
// `Effects` — because a no-AppKit Core (FacetCore, WandCore) must be able
// to validate config tokens without linking a module that compiles AppKit
// code on macOS. The `EffectSpec` catalog + animators stay in `Effects`
// (which `@_exported import`s Palette, so Effects-only consumers still
// see these names unqualified).

/// Canonical effect names accepted by `[border] effect` (+ `off` /
/// `random`). Single source of truth so a CLI can reject typos.
public let canonicalEffectNames: [String] = [
    "neon", "cyber", "vapor", "kawaii", "rainbow", "chomp",
    // The animated neon family — each is a theme+EffectSpec pair (like
    // chomp), so its name is ALSO a valid standalone `[border] effect`.
    "voltage", "toxic", "ember", "solar-veil", "molten-vein", "coin-op", "arcane",
    // The contrast-verified neon trio — each is also a theme+EffectSpec pair.
    "biolume", "midas", "spectre",
    "random", "off",
]

/// One of the small arcade "pets" that walk a surface's outline — a
/// shared decoration across facet's tree, halo's ring, and wand's cast /
/// tome cards. Multiple pets chase each other around the rim in array
/// order (first leads, the rest trail at a fixed gap). Theme-AGNOSTIC:
/// each pet's colours are baked into its silhouette, so it reads the
/// same under any theme. Pure identity — configs persist / validate
/// against it with no AppKit; the drawing (`drawLinePets`) lives in
/// `Effects` behind `#if canImport(AppKit)`.
public enum LinePet: String, Sendable, Hashable, CaseIterable {
    /// Classic yellow chomping wedge.
    case chomp
    /// Red Blinky-style ghost — dome top, two eyes, scalloped skirt.
    case ghost
}

/// Canonical pet names accepted by a `line-pets` config list. Single
/// source of truth so a consumer can drop + report typos.
public let canonicalLinePetNames: [String] = LinePet.allCases.map(\.rawValue)

// MARK: - Validation (pure, opt-in — shared MECHANISM; policy stays app-side)

/// Canonicalize a raw `--theme=` value: the matched canonical name
/// (case-insensitive, trimmed) or `nil` if unknown. The shared mechanism
/// behind both a silent config-clamp (`canonical(x) ?? "terminal"`) and a
/// loud CLI reject (`canonical(x)` nil ⇒ exit + `suggest`). Replaces each
/// app's hand-kept theme-name list so there is one source of truth.
public func canonical(_ raw: String) -> String? {
    let s = raw.trimmingCharacters(in: .whitespaces).lowercased()
    return canonicalThemeNames.contains(s) ? s : nil
}

// MARK: Retired names (tombstones)

/// A theme name the catalog CUT, kept as a death certificate — not an
/// alias. `tryInstead` is a HINT for an error message, never auto-resolved:
/// a member retired for a quality reason (latte failed the WCAG contrast
/// sweep) has no successor that "means the same thing", so silently
/// handing back a different palette under the asked-for name would be the
/// exact `?? .terminal` mistake this vocabulary exists to end.
public struct RetiredTheme: Sendable, Hashable {
    /// The rawValue string the cut member answered to (e.g. `"catppuccin-latte"`).
    public let name: String
    /// The release that cut it (e.g. `"v1.36.0"`).
    public let retiredIn: String
    /// Why it was cut — surfaced verbatim in a reject message.
    public let reason: String
    /// A plausible alternative to mention, or `nil` when none reads close.
    public let tryInstead: String?

    public init(name: String, retiredIn: String, reason: String, tryInstead: String? = nil) {
        self.name = name
        self.retiredIn = retiredIn
        self.reason = reason
        self.tryInstead = tryInstead
    }
}

/// Every name the catalog has retired, in cut order. Append-only: a member
/// that later RETURNS (dracula, gruvbox, rainbow and system all did) is
/// removed from here — a tombstone must never shadow a live name.
public let retiredThemeNames: [RetiredTheme] = [
    RetiredTheme(name: "catppuccin-latte", retiredIn: "v1.36.0",
                 reason: "failed the WCAG contrast sweep (illegible muted ink on the pale base)",
                 tryInstead: "github-light"),
]

/// The tombstone behind a raw `--theme=` value, or `nil` when the name was
/// never retired (case-insensitive, trimmed — same normalization as
/// `canonical`). Lets a CLI say "retired in v1.36.0 (reason) — try X"
/// instead of the Levenshtein guess `suggest` would fabricate.
public func retiredTheme(_ raw: String) -> RetiredTheme? {
    let s = raw.trimmingCharacters(in: .whitespaces).lowercased()
    return retiredThemeNames.first { $0.name == s }
}

/// Nearest canonical theme name to a typo'd `raw` (Levenshtein), or `nil`
/// when nothing is plausibly close — a did-you-mean hint for a loud CLI
/// reject. Excludes the `random` meta-name. A RETIRED name short-circuits
/// to its tombstone's `tryInstead` (edit distance from a dead name is
/// noise); call `retiredTheme(_:)` first when you want the full story.
public func suggest(_ raw: String) -> String? {
    let s = raw.trimmingCharacters(in: .whitespaces).lowercased()
    guard !s.isEmpty else { return nil }
    if let tomb = retiredTheme(s) { return tomb.tryInstead }
    var best: String?
    var bestDist = Int.max
    for name in canonicalThemeNames where name != "random" {
        let d = levenshtein(s, name)
        if d < bestDist { bestDist = d; best = name }
    }
    // Only hint when it reads like a typo, not a wildly different string.
    guard bestDist <= max(2, s.count / 2) else { return nil }
    return best
}

// MARK: The verdict (the shared decision tree)

/// The classification of one raw theme-name token — the full decision
/// tree behind a config clamp or a CLI reject, as ONE value. Every
/// consumer app had hand-written this same cascade around the individual
/// primitives (wand / perch / facet each kept a canonical → retired →
/// suggest chain of their own; the t-0j0z sweep rewrote it in three
/// repos in one day), so the tree itself is now vocabulary. What to DO
/// with each case stays app policy: clamp, exit(2), log — sill only
/// says what the name IS.
public enum ThemeNameVerdict: Sendable, Hashable {
    /// A live name, normalized (trimmed + lowercased). May be the
    /// `random` meta-name — resolve it with `concreteRandomThemeName`
    /// when the session needs a stable concrete pick.
    case canonical(String)
    /// A name the catalog CUT — the tombstone carries the full story
    /// (`story` is the ready-made reject sentence).
    case retired(RetiredTheme)
    /// Never a catalog name. `suggestion` is the did-you-mean hint
    /// across the catalog AND the caller's `extras`, or `nil` when
    /// nothing reads close (including the empty string).
    case unknown(suggestion: String?)
}

/// Classify a raw `--theme=` / config value through the whole shared
/// decision tree: caller-local extras → live catalog → tombstones →
/// did-you-mean. `extras` are app-local names sill's catalog doesn't
/// know (wand's `neon` / `splatoon` engine themes); they count as
/// canonical and participate in the `unknown` suggestion. Pure;
/// case-insensitive and trimmed like `canonical(_:)`.
public func classifyThemeName(_ raw: String,
                              extras: [String] = []) -> ThemeNameVerdict {
    let s = raw.trimmingCharacters(in: .whitespaces).lowercased()
    if extras.contains(s) { return .canonical(s) }
    if let name = canonical(s) { return .canonical(name) }
    if let tomb = retiredTheme(s) { return .retired(tomb) }
    guard !s.isEmpty else { return .unknown(suggestion: nil) }
    var best: String?
    var bestDist = Int.max
    for name in canonicalThemeNames + extras where name != "random" {
        let d = levenshtein(s, name)
        if d < bestDist { bestDist = d; best = name }
    }
    // Same typo threshold as `suggest(_:)` — hint only when it reads
    // like a slip, not a wildly different string.
    return .unknown(suggestion: bestDist <= max(2, s.count / 2) ? best : nil)
}

extension RetiredTheme {
    /// The canonical reject sentence for this tombstone —
    /// `retired from the sill catalog in v1.36.0 (reason) — try "x"`.
    /// One authored phrasing so app logs can't drift apart (wand and
    /// perch had already each composed their own copy of this string);
    /// apps embed it in their own log/exit framing.
    public var story: String {
        let alt = tryInstead.map { " — try \"\($0)\"" } ?? ""
        return "retired from the sill catalog in \(retiredIn) (\(reason))" + alt
    }
}

/// What to tell the user about a name `classifyThemeName` does not accept: the
/// tombstone's `story`, or the nearest name. nil for a live name, and when
/// nothing reads close. Its shape is the one `ConfigSchema.Field.hint` takes.
public func themeNameHint(_ raw: String, extras: [String] = []) -> String? {
    switch classifyThemeName(raw, extras: extras) {
    case .canonical: return nil
    case .retired(let theme): return theme.story
    case .unknown(let suggestion): return suggestion.map { "did you mean '\($0)'?" }
    }
}

/// Resolve the `random` meta-name to a concrete catalog name, stable for
/// the caller to keep (paletteFor's own `random` roll re-rolls per call,
/// which is why every app resolved the NAME first). Excludes `system` —
/// a vibrancy sentinel, not paint, so a random roll must never land on
/// it — and `random` itself; `extras` join the pool so app-local engine
/// themes can win the draw (wand's roll includes neon / splatoon).
public func concreteRandomThemeName(extras: [String] = []) -> String {
    let pool = canonicalThemeNames.filter { $0 != "random" && $0 != "system" }
        + extras
    return pool.randomElement() ?? "terminal"
}

/// The spec behind a name the CALLER already validated — the loud twin
/// of `paletteFor(_:)` for the "assumed canonical" seam every consumer
/// had hand-guarded (prism's `specFor`, wand's `wandSpec`, perch's
/// `perchThemeSpec` guard): by the time a name reaches a draw call it
/// passed validation, so a miss is a caller bug — trap at the caller's
/// line rather than paint a wrong theme.
public func paletteForCanonical(_ name: String,
                                file: StaticString = #fileID,
                                line: UInt = #line) -> ThemeSpec {
    guard let spec = paletteFor(name) else {
        preconditionFailure(
            "'\(name)' is not a canonical theme name — the caller assumed it pre-validated",
            file: file, line: line)
    }
    return spec
}

/// Classic Levenshtein edit distance (pure). Theme names are short, so the
/// two-row DP is plenty.
func levenshtein(_ lhs: String, _ rhs: String) -> Int {
    let a = Array(lhs), b = Array(rhs)
    if a.isEmpty { return b.count }
    if b.isEmpty { return a.count }
    var prev = Array(0...b.count)
    var cur = [Int](repeating: 0, count: b.count + 1)
    for i in 1...a.count {
        cur[0] = i
        for j in 1...b.count {
            let cost = a[i - 1] == b[j - 1] ? 0 : 1
            cur[j] = min(prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost)
        }
        swap(&prev, &cur)
    }
    return prev[b.count]
}

// MARK: - Contrast (shared value logic, pure)

/// WCAG 2.x relative luminance of an sRGB channel triple (each `0...1`),
/// gamma-decoded. Distinct from `HexColor.luminance` (a cheap Rec.601
/// approximation that drives the light/dark THEME branch); the
/// foreground-contrast choice needs the perceptually-correct curve to
/// pick the legible ink.
public func wcagRelativeLuminance(r: Double, g: Double, b: Double) -> Double {
    func lin(_ c: Double) -> Double {
        c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
    }
    return 0.2126 * lin(r) + 0.7152 * lin(g) + 0.0722 * lin(b)
}

/// WCAG 2.x contrast ratio between two colors, `1...21`:
/// `(maxL + 0.05) / (minL + 0.05)` over their gamma-decoded relative
/// luminance. The pure value half of legibility checking — pairs with
/// `wcagRelativeLuminance` and feeds the catalog contrast sweep
/// (`ContrastSweepTests`) so every preset's text/fill pairs are held to a
/// WCAG floor. ALPHA IS IGNORED: contrast is only meaningful between two
/// OPAQUE surfaces, the catalog's legibility inks are authored opaque, and
/// `backgroundAlpha` is panel-over-desktop translucency (a compositing
/// concern), not part of this static ink-vs-fill relationship — the
/// `.r/.g/.b` accessors already drop alpha, so this holds automatically.
/// Pure / Sendable / no AppKit ⇒ compiles under the CommandLineTools
/// `swift build` gate alongside its siblings.
public func contrastRatio(_ a: HexColor, _ b: HexColor) -> Double {
    let la = wcagRelativeLuminance(r: a.r, g: a.g, b: a.b)
    let lb = wcagRelativeLuminance(r: b.r, g: b.g, b: b.b)
    return (max(la, lb) + 0.05) / (min(la, lb) + 0.05)
}

/// True when BLACK text contrasts a fill of WCAG relative luminance `L`
/// at least as well as white — the actual contrast-ratio crossover
/// (≈ L 0.18), NOT a perceptual-midpoint guess. A binary luminance
/// threshold (the old 0.6 cut) left mid-luminance fills (L≈0.35–0.50)
/// with white text at only ~2:1; this picks the higher-contrast ink.
/// Shared so PaletteKit's NSColor `onPrimary` and the pure
/// `HexColor.bestForeground` can't drift apart.
public func prefersBlackForeground(fillRelLuminance L: Double) -> Bool {
    let contrastBlack = (L + 0.05) / 0.05
    let contrastWhite = 1.05 / (L + 0.05)
    return contrastBlack >= contrastWhite
}

public extension HexColor {
    /// Black or white — whichever best contrasts THIS color used as a
    /// fill, by WCAG contrast ratio. The pure half of `onPrimary`;
    /// PaletteKit reuses the same logic for the resolved-`NSColor`
    /// (incl. OS controlAccent) case so they can't drift.
    var bestForeground: HexColor {
        prefersBlackForeground(fillRelLuminance: wcagRelativeLuminance(r: r, g: g, b: b))
            ? HexColor(0x000000) : HexColor(0xFFFFFF)
    }
}

// MARK: - Compositing + hue (pure)

/// Flatten a translucent ink onto an opaque base — straight source-over alpha
/// compositing per sRGB channel, returning an OPAQUE colour.
///
/// This is the missing half of `contrastRatio`, which ignores alpha by design
/// (see its doc): every DERIVED role in this kit carries alpha — `border` is
/// neutral@0.10, `hover` neutral@0.05, `selection` primary@0.18, `tertiary`
/// foreground@0.55, and every `ink(_:of:)` / `surface(_:)` tier is an alpha
/// wash. None of them can be contrast-checked without first being flattened
/// against what they actually sit on, which is why they have never been swept
/// and why legibility defects in that set stayed invisible.
///
/// Compositing in gamma-encoded sRGB (not linear light) is deliberate: it
/// matches what CoreGraphics/AppKit actually paint when a translucent layer is
/// drawn over an opaque one, so the value here equals the pixel on screen.
/// Blending in linear light would be more physically correct and would NOT
/// match the widget, which is the only thing this needs to predict.
///
/// `base`'s own alpha is ignored — a base is a surface, and a surface is
/// opaque. Flatten it first if it isn't.
///
/// The result is QUANTIZED to 8 bits per channel, because `HexColor` is an
/// 8-bit type and because that is the value that reaches the framebuffer. It
/// therefore differs slightly from the float-precision `PaletteKit`
/// `flatten(_:over:)` mirror: dracula's `selection` over its background scores
/// 2.1763 against `muted` here and 2.1796 there. Both are right; when a sweep
/// asserts a WCAG floor, prefer THIS one — a threshold should be judged on the
/// pixel a user actually sees, not on an intermediate that is rounded away.
public func composite(_ ink: HexColor, over base: HexColor) -> HexColor {
    let a = min(max(ink.alpha, 0), 1)
    func mix(_ i: Double, _ b: Double) -> UInt32 {
        UInt32((i * a + b * (1 - a)) * 255 + 0.5)
    }
    let r = mix(ink.r, base.r), g = mix(ink.g, base.g), b = mix(ink.b, base.b)
    return HexColor((r << 16) | (g << 8) | b)
}

/// HSV hue angle in `0..<360`, or `0` for any greyscale colour (where hue is
/// undefined rather than zero — callers wanting to distinguish the two should
/// test saturation themselves).
public func hueAngle(_ c: HexColor) -> Double {
    let mx = max(c.r, c.g, c.b), mn = min(c.r, c.g, c.b)
    let d = mx - mn
    guard d > 0 else { return 0 }
    let h: Double
    if mx == c.r {
        h = 60 * (((c.g - c.b) / d).truncatingRemainder(dividingBy: 6))
    } else if mx == c.g {
        h = 60 * (((c.b - c.r) / d) + 2)
    } else {
        h = 60 * (((c.r - c.g) / d) + 4)
    }
    return h < 0 ? h + 360 : h
}

/// The shorter way round the colour wheel between two hues, `0...180`.
///
/// Exists because contrast CANNOT express hue collision, and the two failure
/// modes are independent. `solar-veil`'s primary (#FF5C7A) and error (#FF2D55)
/// sit 0.39° apart — indistinguishable as a signal pair — yet score 1.23 on
/// contrast, which a WCAG-based check would read as "these are similar" for the
/// wrong reason while happily passing genuinely distinct pairs that happen to
/// differ in luminance. A separation gate needs this axis, not that one.
public func hueDistance(_ a: HexColor, _ b: HexColor) -> Double {
    let d = abs(hueAngle(a) - hueAngle(b))
    return min(d, 360 - d)
}

// MARK: - Color-token parsing (pure, opt-in)

/// Parse a config-edge color token into a `HexColor`, or `nil` if it
/// isn't a recognized literal. Accepts a small named-color set plus
/// `#rgb` / `#rrggbb` / `#rrggbbaa` (the leading `#` optional). Opt-in:
/// an app wanting a stricter grammar keeps its own parser. The names are fixed
/// sRGB values (`red` = `#FF0000`); an app whose names mean the macOS system
/// colors uses PaletteKit's `NSColor.parseToken(_:)`, which hands every other
/// token to this function.
/// Semantic tokens like `primary` / `system` are NOT handled here — they are
/// app-level sentinels, not literal colors.
public func parseColorToken(_ raw: String) -> HexColor? {
    let s = raw.trimmingCharacters(in: .whitespaces).lowercased()
    guard !s.isEmpty else { return nil }

    let named: [String: UInt32] = [
        "black": 0x000000, "white": 0xFFFFFF, "red": 0xFF0000,
        "green": 0x00FF00, "blue": 0x0000FF, "yellow": 0xFFFF00,
        "orange": 0xFFA500, "purple": 0x800080, "pink": 0xFFC0CB,
        "cyan": 0x00FFFF, "magenta": 0xFF00FF,
        "gray": 0x808080, "grey": 0x808080,
    ]
    if let rgb = named[s] { return HexColor(rgb) }

    var hex = s
    if hex.hasPrefix("#") { hex.removeFirst() }
    guard !hex.isEmpty, hex.allSatisfy({ $0.isHexDigit }) else { return nil }

    switch hex.count {
    case 3:   // #rgb → #rrggbb
        let c = Array(hex)
        guard let v = UInt32(String([c[0], c[0], c[1], c[1], c[2], c[2]]), radix: 16)
        else { return nil }
        return HexColor(v)
    case 6:
        guard let v = UInt32(hex, radix: 16) else { return nil }
        return HexColor(v)
    case 8:   // #rrggbbaa
        guard let v = UInt32(hex, radix: 16) else { return nil }
        return HexColor((v >> 8) & 0xFF_FFFF, Double(v & 0xFF) / 255)
    default:
        return nil
    }
}

// MARK: - Pill alpha suggestion (pure, opt-in)

/// A suggested translucent-pill background alpha for a theme of the given
/// `background` luminance — darker themes get a more opaque pill. Opt-in:
/// perch MAY call this instead of hand-maintaining its per-preset table;
/// it is NOT applied by the derive recipe (a nil `backgroundAlpha` still
/// means opaque).
public func suggestedPillAlpha(luminance: Double) -> Double {
    let a = 0.92 - luminance * 0.55      // dark ≈ 0.92 … light ≈ 0.37
    return min(0.92, max(0.30, a))
}

// MARK: - EffectIntensity (pure, shared)

/// How strongly a dynamic effect renders — a magnitude multiplier the
/// consuming app applies to spatial dimensions (scale / distance /
/// vibration amplitude) and particle birth-rate, NOT to duration. The
/// four-tier vocabulary (`subtle` 0.6× … `wild` 2.5×) was hand-copied
/// identically in wand (`Intensity`) and perch (`EffectIntensity`); the
/// rule-of-three trigger (halo is the third effects consumer) earned the
/// promotion to one shared enum.
///
/// Lives in `Palette` — not `Effects` — because it is a pure `Sendable`
/// `Double` knob with no AppKit, so a `Palette`-only consumer (perch)
/// can adopt it without linking `Effects`. (The `Double` multiplier
/// keeps the module CoreGraphics-free; callers wanting `CGFloat` wrap at
/// the use site.)
public enum EffectIntensity: String, Sendable, Hashable, CaseIterable {
    case subtle
    case normal
    case bold
    case wild

    /// Magnitude scale applied to an effect's spatial dimensions and
    /// particle counts. `1.0` = the authored baseline.
    public var multiplier: Double {
        switch self {
        case .subtle: return 0.6
        case .normal: return 1.0
        case .bold:   return 1.6
        case .wild:   return 2.5
        }
    }

    /// Parse a config token (case-insensitive, trimmed) into an
    /// `EffectIntensity`, or `nil` if unrecognized so the caller can
    /// clamp + log per its own policy.
    public static func parse(_ raw: String) -> EffectIntensity? {
        EffectIntensity(rawValue: raw.trimmingCharacters(in: .whitespaces).lowercased())
    }
}

/// The weight tier a `TypeRole` paints at — a pure mirror of the three
/// `NSFont.Weight`s sill actually uses. PaletteKit maps it to the AppKit
/// weight at the resolve boundary, so this enum stays AppKit-free (a
/// `Palette`-only consumer never links AppKit).
public enum TypeWeight: Sendable, Hashable, CaseIterable {
    case regular, medium, semibold
}

/// A resolved type token: a point size + a weight. `pt` is a `Double` so
/// the table carries no CoreGraphics type — callers wanting `CGFloat` wrap
/// at the use site (same discipline as `EffectIntensity`).
public struct TypeToken: Sendable, Hashable {
    public let pt: Double
    public let weight: TypeWeight
    public init(_ pt: Double, _ weight: TypeWeight) {
        self.pt = pt
        self.weight = weight
    }
}

/// sill's FIXED internal type scale — the ONE place the widget kit's text
/// sizes + weights live, replacing the per-widget hardcoded `Metrics`
/// literals (and the ten copy-pasted `themedFont` helpers).
///
/// Grounded in MUI's type scale (`createTypography.js`: body1 16px/400 ·
/// body2 14px/400 · subtitle2 14px/500 · caption 12px/400 · button
/// 14px/500) mapped **by role, not by pixel** onto macOS-native point
/// sizes (`NSFont.systemFontSize` 13 · `smallSystemFontSize` 11 ·
/// `labelFontSize` 10). MUI's portable lesson — lift small supporting
/// text with WEIGHT (the 500 of subtitle2/button), not by stacking
/// size + muted colour + regular weight — is why `secondaryBody` is 11pt
/// *medium* rather than a larger regular.
///
/// FIXED, not themable: this is layout, not theme. Only `FontKind` (the
/// typeface family) is themed (DESIGN.md GQ#9); these sizes never come
/// from a `ThemeSpec`/config. PaletteKit's `uiFont(_:)` resolves a role
/// against the live `FontKind`, so `.mono`/`.rounded`/`.menu` honour the
/// theme while the size + weight stay constant. Colour is the widget's
/// concern (the token is size + weight only).
public enum TypeRole: Sendable, Hashable, CaseIterable {
    /// Primary body text — list row title, text-field input, chip label.
    /// MUI body1 · macOS body (13pt).
    case body
    /// Secondary / supporting body — list 2nd line, text-field helper &
    /// error. 11pt **medium**: the readability fix. MUI emphasises small
    /// supporting text by weight (subtitle2 14px/500), not size; 11pt is
    /// macOS `smallSystemFontSize`, so growing it would crowd the 13pt
    /// title — medium restores legibility with zero metrics risk.
    case secondaryBody
    /// Quiet caption — divider label, 2-line-header subtitle. MUI caption
    /// (12px) · macOS caption1 (11pt).
    case caption
    /// Single-line section header. MUI overline (emphasised) · macOS
    /// grouped-table header.
    case sectionHeader
    /// 2-line section-header title. MUI subtitle2 (14px/500).
    case sectionTitle
    /// List badge label. 10pt medium = `labelFontSize` floor; the old 9pt
    /// compact badge dipped below every native + MUI floor.
    case badge
    /// Keyboard shortcut / keycap. `labelFontSize` (10pt), medium.
    case shortcut
    /// Tooltip text. Kept distinct from `secondaryBody` (same metrics
    /// today, different concern) so the two can diverge independently.
    case tooltip

    /// The FIXED size + weight this role paints at.
    public var token: TypeToken {
        switch self {
        case .body:          return TypeToken(13, .regular)
        case .secondaryBody: return TypeToken(11, .medium)
        case .caption:       return TypeToken(11, .regular)
        case .sectionHeader: return TypeToken(11, .semibold)
        case .sectionTitle:  return TypeToken(13, .medium)
        case .badge:         return TypeToken(10, .medium)
        case .shortcut:      return TypeToken(10, .medium)
        case .tooltip:       return TypeToken(11, .medium)
        }
    }
}

/// One named step of a dimensional token ramp (a `name` + its `pt` value).
/// The iterable form of the `Space`/`Radius` `static let` namespaces — for
/// the prism specimen and the drift tests, where a `[ScaleStep]` is more
/// ergonomic (key-path `id:` / `\.pt`) than a labelled tuple. `Double` keeps
/// it CoreGraphics-free like the scales it describes.
public struct ScaleStep: Sendable, Hashable {
    public let name: String
    public let pt: Double
    public init(_ name: String, _ pt: Double) {
        self.name = name
        self.pt = pt
    }
}

/// sill's FIXED spacing ramp — the shared vocabulary for inter-element
/// gaps, content padding, and popup anchor offsets, replacing the scattered
/// literals (the recurring `gap: 8` / `padX: 12` / popup `gap: 4`) that the
/// widget kit copy-pasted file by file.
///
/// A 2·4·6·8·12·16 ramp grounded in MUI's 8pt spacing base (`spacing(1)` = 8,
/// `spacing(2)` = 16, with the 4/6/12 half-steps) and Tailwind's 4pt grid.
/// Values are `Double` so the table stays CoreGraphics-free — callers wrap
/// to `CGFloat` at the use site (same discipline as `TypeToken.pt`). A
/// caseless namespace of `static let`s, matching `ThemedTransition.Duration`,
/// the sibling dimensional ramp this kit also tokenises.
///
/// FIXED, not themable: this is layout, not theme — these never come from a
/// `ThemeSpec`/config (same rule as `TypeRole`). Control-size-dependent
/// layout (per-variant `hpad` bands, control heights, per-density insets)
/// stays in each widget's `Metrics`; `Space` is the size-invariant design
/// constants only.
public enum Space {
    /// 2pt — hairline-adjacent breathing (badge inter-line gap, 1px-border pad).
    public static let xxs: Double = 2
    /// 4pt — the tight gap: popup anchor offsets, helper-line gap, small vpad.
    public static let xs: Double = 4
    /// 6pt — the dense gap (compact-density image↔text, label height pad).
    public static let sm: Double = 6
    /// 8pt — THE default gap: icon↔label, toolbar item spacing, bubble padding.
    public static let md: Double = 8
    /// 12pt — content padding: text-field side pad, list row leading inset.
    public static let lg: Double = 12
    /// 16pt — section spacing: divider middle margin, tree indent step.
    public static let xl: Double = 16

    /// The ramp as ordered steps — for the prism showcase + drift tests.
    public static let scale: [ScaleStep] =
        [ScaleStep("xxs", xxs), ScaleStep("xs", xs), ScaleStep("sm", sm),
         ScaleStep("md", md), ScaleStep("lg", lg), ScaleStep("xl", xl)]
}

/// sill's FIXED corner-radius ramp — the shared vocabulary for rounded
/// rects, replacing the scattered `radius: 4` / `cornerRadius: 8` literals
/// across the widget kit.
///
/// A 2·4·6·8·12 ramp grounded in MUI's `theme.shape.borderRadius` (4, the
/// base — already called out verbatim in `ThemedSkeleton`/`ThemedButton`)
/// and Tailwind's radius scale (`sm` 2 · base 4 · `md` 6 · `lg` 8 · `xl` 12).
/// `Double` keeps the table CoreGraphics-free; callers wrap to `CGFloat`.
///
/// FIXED, not themable (same rule as `TypeRole`). Size-DERIVED rounding —
/// the pill (`height/2`) and circle (`min(w,h)/2`) of chips, FABs, the
/// scroller knob, the count badges — is NOT a token: it tracks the control's
/// own size, so it stays computed at the draw site.
public enum Radius {
    /// 2pt — the crispest tile: the checkbox box (Tailwind `rounded-sm`).
    public static let xs: Double = 2
    /// 4pt — the base control radius: button, tooltip bubble, list focus
    /// ring + shortcut lozenge, skeleton (MUI `theme.shape.borderRadius`).
    public static let sm: Double = 4
    /// 6pt — the surface radius: menu popup, list selection pill + drag
    /// ghost (Tailwind `rounded-md`).
    public static let md: Double = 6
    /// 8pt — the large surface: text field, toolbar backdrop, combo-box
    /// dropdown (Tailwind `rounded-lg`).
    public static let lg: Double = 8
    /// 12pt — the decorative ring / surface rim (e.g. facet's tree panel; an
    /// `AnimatedBorderView` mask) (Tailwind `rounded-xl`).
    public static let xl: Double = 12

    /// The ramp as ordered steps — for the prism showcase + drift tests.
    public static let scale: [ScaleStep] =
        [ScaleStep("xs", xs), ScaleStep("sm", sm), ScaleStep("md", md),
         ScaleStep("lg", lg), ScaleStep("xl", xl)]
}

/// A resolved elevation token: the three knobs of a black drop shadow —
/// `opacity` (0…1), `blur` radius, and `dy` vertical offset (POSITIVE =
/// downward). All `Double` so the table carries no CoreGraphics/AppKit type;
/// PaletteKit's `ResolvedPalette.shadow(_:)` wraps to `Float`/`CGFloat` and
/// applies the y-up sign flip at the resolve boundary (same split as
/// `TypeToken` → `uiFont`).
public struct ElevationToken: Sendable, Hashable {
    /// Black-shadow alpha, 0…1.
    public let opacity: Double
    /// Shadow blur radius, in points.
    public let blur: Double
    /// Vertical offset, in points, POSITIVE = downward. Widgets drawing in a
    /// y-up (`isFlipped == false`) layer negate it; `ResolvedPalette.shadow`
    /// bakes that negation in so widgets stop hand-writing the minus.
    public let dy: Double
    public init(opacity: Double, blur: Double, dy: Double) {
        self.opacity = opacity
        self.blur = blur
        self.dy = dy
    }
}

/// sill's FIXED elevation scale — the shared depth ladder for drop shadows,
/// the ONE place the kit's `(opacity, blur, dy)` tuples live (today each of
/// `ThemedButton`/`ThemedFAB`/`ThemedButtonGroup`/`ThemedToolBar` re-derives
/// its own inline `Elevation` struct + magic numbers).
///
/// Grounded in Material/MUI elevation measured in **dp** — the case names
/// are the dp tiers the widget comments already reference. The numbers are
/// the kit's real authored values regularised onto a monotonic ladder:
/// higher dp ⇒ more opacity + blur + offset. A contained button maps 1:1 —
/// `dp2` rest → `dp4` hover → `dp6` focus → `dp8` press (and a button-group
/// rests at `dp2`); a FAB floats higher, ≈`dp8` at rest → `dp12` pressed.
/// The FAB's resting opacity (0.30) is the lone authored value slightly off
/// the ladder; #14a snaps it when it migrates the widgets onto the resolver.
///
/// FIXED, not themable (same rule as `TypeRole`). Shadow COLOUR is not part
/// of the token — it is `NSColor.black` in every widget today (the resolver
/// supplies it); only depth varies here. Native window-shadowed popups
/// (menu/tooltip/combo dropdown) are NOT on this ladder — their silhouette
/// is the OS panel shadow, which has no tunable opacity/blur/dy.
public enum Elevation: Sendable, Hashable, CaseIterable {
    /// Flat on the surface — no shadow (a hairline separates a flat bar).
    case flat
    /// dp2 — a contained control at rest (button / button-group).
    case dp2
    /// dp4 — a control under the pointer (button hover).
    case dp4
    /// dp6 — a focused control.
    case dp6
    /// dp8 — a pressed control.
    case dp8
    /// dp12 — a pressed FAB / the highest transient lift.
    case dp12

    /// The FIXED `(opacity, blur, dy)` this depth paints at.
    public var token: ElevationToken {
        switch self {
        case .flat: return ElevationToken(opacity: 0,    blur: 0,  dy: 0)
        case .dp2:  return ElevationToken(opacity: 0.20, blur: 3,  dy: 1)
        case .dp4:  return ElevationToken(opacity: 0.24, blur: 5,  dy: 2)
        case .dp6:  return ElevationToken(opacity: 0.26, blur: 6,  dy: 2)
        case .dp8:  return ElevationToken(opacity: 0.28, blur: 8,  dy: 3)
        case .dp12: return ElevationToken(opacity: 0.34, blur: 12, dy: 7)
        }
    }
}

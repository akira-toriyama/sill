# ThemeKit vendored icons — a CURATED SUBSET (not the whole catalog)

These folders hold only the icons sill **actually uses so far**, vendored
as-needed. They are a tiny slice of two much larger open sets — **don't assume
"this is all there is."** When you need a glyph that isn't here, it almost
certainly exists upstream: fetch it with one `curl`, then run
`scripts/icon-assets.sh`.

> At dev time you don't even have to remember this: `phosphorImage(…)` /
> `simpleIconImage(…)` print a one-line "not vendored — add it" hint (DEBUG)
> the first time you ask for a name that isn't in these folders.

## The full catalogs

| set | what | full size | vendored here | license | browse / source |
|---|---|---|---|---|---|
| **Phosphor** | UI glyphs | **1,512 icons × 6 weights = 9,072** | see `Phosphor/` | MIT | <https://phosphoricons.com> · <https://github.com/phosphor-icons/core> |
| **Simple Icons** | brand / app logos | **3,445** | see `SimpleIcons/` | CC0 | <https://simpleicons.org> · <https://github.com/simple-icons/simple-icons> |

(We vendor as-used on purpose: the full sets are ~12.5k files / ~6 MB and would
bloat git and every binary that embeds them. Adding one is trivial.)

## The files are embedded in Swift source

ThemeKit has no SwiftPM resource bundle. `scripts/icon-assets.sh` writes every
`*.svg` and every `LICENSE*` in these folders into a table in
`Sources/ThemeKit/IconAssets.generated.swift`, one string per file, and the
loaders read that table. The files here are the source of truth: **after you
add, change or remove one, run `scripts/icon-assets.sh` from the repo root and
commit the table with the file.** CI runs `scripts/icon-assets.sh --check` (job
`appkit-floor`) and fails when the table differs from the files. The head of
`Icons.swift` records why ThemeKit uses no bundle.

## Add a Phosphor glyph

1. Find the exact slug on <https://phosphoricons.com> (e.g. `bookmark-simple`).
2. Fetch the weight(s) you need into `Phosphor/<weight>/`. **`regular` has NO
   suffix; every other weight is suffixed** (`-bold`, `-fill`, `-duotone`,
   `-light`, `-thin`), matching upstream's `assets/<weight>/` layout:

   ```sh
   cd Sources/ThemeKit/Resources/Phosphor
   B=https://raw.githubusercontent.com/phosphor-icons/core/main/assets
   curl -fsSL "$B/regular/bookmark-simple.svg"        -o regular/bookmark-simple.svg
   curl -fsSL "$B/bold/bookmark-simple-bold.svg"      -o bold/bookmark-simple-bold.svg
   ```
3. Embed it: `scripts/icon-assets.sh` (from the repo root).
4. Use it: `phosphorImage("bookmark-simple", pt: 20)` /
   `phosphorImage("bookmark-simple", pt: 20, weight: .bold)`. No loader
   change — the loader looks the name up in the table. (viewBox-256
   `fill="currentColor"` masks; they tint to the role colour automatically.)

## Add a Simple Icons logo

1. Find the slug on <https://simpleicons.org> (the file name, e.g. `slack`).
2. `curl -fsSL https://raw.githubusercontent.com/simple-icons/simple-icons/master/icons/slack.svg -o SimpleIcons/slack.svg`
3. Embed it: `scripts/icon-assets.sh` (from the repo root).
4. Use it: `simpleIconImage("slack", pt: 18)`. (Single-path monochrome →
   tinted to the role colour; for a full-colour app icon build an `NSImage`
   from the real `.app` and pass it as `leadingImage` / `ButtonItem.image`.)

## Custom glyphs (house-authored, not upstream)

A few glyphs in `Phosphor/regular/` are **original**, drawn in Phosphor's
convention (viewBox-256, `fill="currentColor"`, ~40 px margin) so they tint and
sit alongside the vendored set — but they have **no upstream source** and are
**not** covered by Phosphor's MIT notice (they're house work, freely usable):

- `bsp`, `master-left`, `master-right`, `master-top`, `master-bottom`,
  `master-center` — facet's tiling-layout badges. `master-center` in
  particular has no clean equivalent in any permissive set, so the whole
  5-glyph master family + `bsp` were drawn together for visual coherence.

When adding more custom glyphs, keep them filename-distinct from real Phosphor
slugs (upstream has no `bsp` / `master-*`) so a later `curl` never collides.

## License hygiene

`Phosphor/LICENSE` (MIT) and `SimpleIcons/LICENSE.md` (CC0) are embedded with
the icons, so a binary that carries the icons carries both texts. MIT requires
the notice be kept — leave the LICENSE files in place when you add icons. No
attribution UI is required for either set.

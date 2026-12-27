# ConfigSchema — one declaration of a config file

`ConfigSchema` is the pure module (Foundation and `Toml`) through which the apps
read `config.toml`. An app declares the file once, as a `ConfigSchema.Spec<Root>`,
and that one value fills the app's config struct, reports what is wrong with the
file, and emits the JSON Schema the editor uses. A `ConfigFile` puts the spec to
work on the file on disk.

What each type and builder promises is written once, in the comments of
[`Sources/ConfigSchema/`](../Sources/ConfigSchema): `ConfigSchema.swift` for the
types, `FieldBuilders.swift` for the keys, `Decode.swift` for rows and maps,
`ConfigFile.swift` for the file. This page is the guide: how to declare a file and
load it, who reports what, and how to move an app from the v11 API.

## Declaring a file

```swift
import ConfigSchema
import Toml

struct Config {
    struct Trail { var width = 3.0; var color = "neon" }
    struct Exclude { var app: String?; var maxWidth: Int? }
    enum Kind: String, CaseIterable { case workspace, isolate }
    struct Desktop { var kind = Kind.workspace; var match = "" }

    var trail = Trail()
    var excludes: [Exclude] = []
    var desktops: [Int: Desktop] = [:]
    var aliases: [String: String] = [:]
}

let exclude = ConfigSchema.Table<Config.Exclude>(
    rules: [.anyOfRequired(["app", "max-width"])],
    fields: [.string("app", \.app), .int("max-width", \.maxWidth, min: 1)])

let desktop = ConfigSchema.Table<Config.Desktop>(fields: [
    .enumeration("type", \.kind, default: .workspace).required(),
    .string("match", \.match, default: ""),
])

let spec = ConfigSchema.Spec<Config>(title: "demo config", sections: [
    // [overlay.trail]
    .init("overlay.trail", doc: "The trail.", fields: [
        .number("width", \.trail.width, min: 0.5, max: 30, default: 3),
        .string("color", \.trail.color, domain: ["neon", "mono"], default: "neon"),
    ]),
    // [[exclude]]
    .rows("exclude", \.excludes, seed: Config.Exclude(), row: exclude),
    // [desktop.1], [desktop.2], …
    .tables("desktop", \.desktops, seed: Config.Desktop(),
            keyPattern: "^0*[1-9][0-9]*$", table: desktop) { row, entry in
        if row.kind == .isolate && row.match.isEmpty {
            entry.report("an isolate desktop needs `match`")
            return nil
        }
        return Int(entry.name).map { ($0, row) }
    },
    // [alias] with any names in it
    .map("alias", \.aliases, entry: .string("<name>", \.self)),
])

let file = ConfigFile("~/.config/demo/config.toml", seed: Config(), spec: spec)
```

- A key path reaches any depth of the model (`\.trail.width`), so the config struct
  keeps the shape the app wants and no flat copy sits between it and the file
  (`DecodeTests.testKeysLandInANestedModel`).
- `Config()` holds the values the app starts from. A builder's `default:` is what
  the editor shows; an app test compares the two.
- A row type is a `Table` of its own. It nests: `sections:` of a `Table` takes the
  same `rows`, `tables` and `map`, with headers relative to that row.
- Two headers can fill one list. Each `finish` closes over what makes them differ,
  such as wand's cursor and focused rules (`AppConfigTests.testWand`).

| In the file | Declared with |
|---|---|
| `[header]`, and the keys above the first header (`""`) | `Section.init` |
| `[[header]]` | `.rows` |
| `[header.<name>]`, beside the keys and tables `[header]` declares | `.tables` |
| `[header]` with a plain value under any name | `.map` |
| a key, a table or rows that the app refuses, with a message | `.rejected` |
| a key or rows that the app reads itself | `.schemaOnly`, `.rows` without a property |

`AppConfigTests` declares the shapes of perch, wand, facet and chord, one spec each.

## Loading the file

`file.load()` reads the file once. It answers with a `ConfigLoad`:

| `status` | The file | `root` | `isValid` |
|---|---|---|---|
| `.missing` | does not exist | the seed | true |
| `.unreadable` | cannot be read, or is not UTF-8 | nil | false |
| `.malformed` | is not TOML | nil | false |
| `.read` | was decoded | the config | false when something is reported that is not a note |

`ConfigFileTests` has a test for each row. A file that defines a name twice is not
TOML either, but it is `.read`: the app runs on it, and the name is reported
([Who reports what](#who-reports-what)).

An app uses the answer in three places:

```swift
let load = file.load()
for line in load.messages { log.line("config: \(line)") }

config = load.root ?? file.seed              // at start
if let root = load.root { config = root }    // after the file changed

// `config --validate`
let lines = load.messages.map { "demo: \($0)" }
guard load.isValid else { return .fail(1, lines.joined(separator: "\n")) }
```

A refused file exits 1, as a violation does. Exit 2 is the usage error of
[CLIKit](clikit.md#exit-codes).

- `messages` gives each report its line and column in the file, as in
  `ring.width (config.toml:2:9): must be ≤ 30 (got 99), so 30 is used`. An app that
  has error kinds of its own reads `errors`, and takes the place from `span`.
- `tree` is the parsed file with the place of every key. An app that reads some
  rows itself reads them there, and does not parse the file again.
- `load(text:)` answers the same for text that is not on disk, such as a test's.
- `installSchema()` writes `config.schema.json` beside the file, where the
  directive `#:schema ./config.schema.json` finds it.

## What `finish` is for

`finish` receives a decoded row and answers what the config stores. Use it for what
one table's declaration cannot say: a rule about a value (`isolate` needs a
`match`), a conversion of the whole row, a name the app reserves. Answering nil
drops the entry. `entry.report` tells the user why, and points at one key with
`at:`. `entry[key]` reads the raw value of a key.

A rule that compares two rows, such as unique names, runs in the app after the
decode. Put it in `constraints:` so that a reader of the schema learns about it.

## Who reports what

| | reports |
|---|---|
| `validate` | everything the declaration can judge: unknown and rejected names, missing keys, broken rules, wrong types, values out of range or outside a domain |
| `decode` | a value that a `parse:` or an `apply` refused, what `finish` reported, and an entry whose name means the same as another's (`[desktop.01]` beside `[desktop.1]`) |
| `ConfigFile` | a name the file defines twice, which the tree no longer shows |

`ConfigFile` shows all three, in the order of the file. The first two do not overlap,
and one mistake is one line (`ConfigFileTests.testEveryMistakeIsReportedOnceAndPlaced`).
An app that also logs from a `parse:` says it twice. Three properties hold between
`validate` and `decode`:

- A value reported as a wrong type is not used, and a name that `decode` accepts is
  not reported. `" Neon "` reads as `neon` in both. The editor is stricter: JSON
  Schema cannot ignore case, so it marks that spelling
  (`FieldBuildersTests.testAnApplyNeverSeesAValueOfAnotherType`,
  `ValidatorTests.testNamesMatchAsDecodeMatchesThem`).
- A table that lacks a required key, or breaks a rule, is reported by `validate` and
  skipped by `decode`. A row or a named table is dropped, and the keys of a
  `[header]` keep their seeds (`DecodeTests.testARowThatCannotBeWholeIsDropped`,
  `testAHeaderThatCannotBeWholeKeepsTheSeeds`). A key whose value cannot be used does
  not count as present: `[[exclude]]` with only `app = 3` is dropped
  (`testAValueThatCannotBeUsedDoesNotSatisfyARule`).
  A list does count, like `[]`, when every element in it was dropped
  (`FieldBuildersTests.testListsDropOnlyTheBadElement`).
- An unknown top-level table, or a key above the first header, is reported by
  `validate` and marked by the editor
  (`ValidatorTests.testUnknownTopLevelNamesAreReported`).

A report of a wrong type or range ends with what `decode` did about it
(`FieldBuildersTests.testTheReportSaysWhatIsUsed`):

| In the file | Report |
|---|---|
| a number past `min` or `max` | `must be ≥ 0 (got -5), so 0 is used` |
| a value of another type, or a number not over `above` | `expected number, so the default is used` |
| the same, where there is no default: a `required()` key, an Optional property, one element of a list, a value of a `.map` | `expected string, so it is ignored` |
| the same in a `.schemaOnly` key, which the app reads itself | `expected string` |

A `Field` whose `apply` the app wrote gets the bare `must be ≥ 0 (got -5)` for a
number out of range, because `validate` cannot tell whether that `apply` clamps.
These reports are about one key. When `decode` skips the whole table, none of its
values is used, and the missing key or the broken rule has a report of its own.

Two more mistakes have a report of their own:

- **A name with dots, written without quotes.** TOML reads
  `[behavior.com.google.Chrome]` as three tables inside `behavior`. Where `.tables`
  declares the names, the report says how to write this one: `` unknown table 'Chrome'.
  Quote a name that has dots: `[behavior."com.google.Chrome"]` ``
  (`ValidatorTests.testANameWithDotsNeedsQuotes`).
- **A name defined twice**: a key set twice in one table, a `[header]` written twice,
  or `theme = "x"` in `[overlay]` beside `[overlay.theme.y]`. The report is at the later
  place: `defined again, which TOML does not allow: this replaces the one on line 2`.
  A second `[header]` replaces nothing, and its report says `this adds to the one on
  line 2` (`ConfigFileTests.testANameDefinedTwiceIsReportedAndTheFileIsUsed`). The
  rules are those of `Toml.Annotated.typedTree()`
  (`RedefinitionsTests.testItFindsWhatTheStrictReaderRefuses`), except that a name
  defined twice inside one `{ … }` is not reported.

A refused value is reported as `'bluish' is not accepted`, or with the list of its
`domain:`. `Field.hint` puts something more useful in place of the list: what to
write, or the name the user probably meant. For a key that holds a theme name,
Palette has the text, retired themes included:

```swift
.string("theme", \.theme, domain: canonicalThemeNames, default: "nord")
    .hint { themeNameHint($0) }     // 'drakula' is not accepted: did you mean 'dracula'?
```

## Moving an app from v11

`SchemaDescriptor` and its types are gone, not deprecated, and `decode` reads the
nested tree. Move each app in one pull request.

1. Declare a `ConfigFile`, and delete the app's own load, validate and schema
   writer. A file with a line that is not TOML is refused as a whole, where
   `parseFlat` (gone in swift-toml-edit 4) skipped the line.
2. Point the key paths at the real model and delete the flat struct in between.
3. Move each hand-written row loop into `.rows` or `.tables`: the keys become
   builders, "drop the row without X" becomes `.required()` or a rule, and the rest
   of the loop body becomes `finish`.
4. Regenerate the committed schema and read its diff.
5. Say in the app's release notes what a user sees change: a file that is not TOML
   is refused as a whole, unknown top-level tables and keys are reported, and a value
   of the wrong type that the app used to accept is ignored.

| v11 | v13 |
|---|---|
| the app's `load`, `validate`, `warnSchemaViolations`, `schemaPath`, `installSchema` | `ConfigFile` |
| a builder that logs a clamp, an unknown name or a refusal | the builder without the log; `ConfigLoad.messages` has the line |
| `decode(Toml.parseFlat(text).tables, into:)` | `decode(try Toml.parse(text), into:)`, which returns `[ValidationError]` |
| `Section(h, kind: .arrayOfTables, fields:)` | `.rows(h, …, row:)` |
| `Section(h, kind: .dynamicTable, dynamicValue: DynamicValue(keyPattern:shape:))` | `.tables(h, …, keyPattern:, table:)` |
| `Section(h, kind: .openStringMap(valueDoc:))`, `DynamicValue(leaf:)` | `.map(h, …, entry:)`; the entry's `doc:` is the value's |
| `.dynamicTable` without a `dynamicValue` (any key allowed) | removed: every open map says what its entries are |
| header `behavior."<bundle-id>"` | `.tables("behavior", …)` |
| `Field(…, apply: { root, value in … })` | the closure answers whether it used the value |
| `Field.kind`, `domain`, `min`, `max`, `doc`; `Section.kind`, `doc` | not readable; a test reads `jsonSchema()`. `key`, `def`, `header` and a plain section's `fields` stay |
| `SchemaDescriptor(title:comment:sections:)`, `SchemaSection` | `Spec`, `Section` |
| `ObjectShape`, `NestedTable`, `NestedObject` | `Table`, and `.rows` or `Section.init` in its `sections:` |
| `ObjectShape.required` | `.required()` on the field, `required:` on the section |
| `SchemaField(…, rejected: true)` | `.rejected(key, reason)` |
| other `SchemaField(…)` | `.schemaOnly`, or the builder that also decodes it |
| `SchemaField` shapes `.intMap`, `.stringMap` | `.map` in the row's `sections:` |
| `ExclusionRule` | `ConfigSchema.CrossFieldRule` |
| `SchemaDescriptor.EmitOptions` | removed: slashes are not escaped, the text ends in a newline, and constraints are under `x-constraints` |
| `ValidationError.path: [String]` | `[Toml.PathSegment]`; `pathString` is the same text |
| `.unknownKey` for a rejected key, `.emptyArrayOfTables` | `.rejectedKey`, `.empty` |

Per app:

- **chord** — its whole `SchemaDescriptor` declaration can be said in `Spec`. On
  2026-12-22 that declaration, run through a scratch adapter, emitted the schema
  chord commits, apart from the changes in the `EmitOptions` row.
- **perch** — the three tables with free names (`overlay.themes`, `behavior`,
  `search.synonyms`) decode through `.tables` and `.map`. A test that looks a
  default up through `Section.fields` keeps working for plain sections.
- **wand** — `[[cast.cursor.rule]]`, `[[cast.focused.rule]]` and
  `[[tome.cursor.item]]` decode through `.rows`.
- **facet** — `[[exclude]]`, `[[rule]]` and `[desktop.N]` with its `section` rows
  decode through `.rows` and `.tables`. `ConfigSchemaDriftTests` reads a row's
  fields through `Section.fields`, which is empty for rows.
- **halo** — no rows. `color-cycle-ms = 2500.5` is reported and ignored; v11
  reported it and used it. `color = "not a color"` is reported; v11 ignored it
  without a word.

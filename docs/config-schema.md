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
load it, and who reports what.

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

# sill — エージェントと貢献者への手引き

swift のアプリ family（**facet · wand · perch · halo · glance**。chord は headless）が共有する、テーマと UI の
土台。1 つの repo に多くの module があり、版は 1 つ — swift-collections と同じ構成。設計の全体、決定、各アプリが
今使っているもの: [docs/DESIGN.md](docs/DESIGN.md)。アプリの画面を sill に移すときの規則（機能を減らさない）と手順:
[docs/app-migration.md](docs/app-migration.md)。

## ビルドとテスト（最初に読む）

```sh
swift build              # コンパイルの確認
swift test               # テストの suite 全体
scripts/appkit-floor.sh  # AppKit の床 3 個のポリシー — 数秒
scripts/api-guard.sh     # 公開しているものの削除は major と判定されなければならない — 約 2 分
```

**`swift build` と `swift test` は、commit のたびに、その前に実行する。** `swift build` はテストの target をコンパイル
**しない**ので、build が緑でも、テストがコンパイルできるかどうかは何も分からない。CI
（`.github/workflows/build.yml`）も同じテストを実行する。

どの toolchain で動くか、CI の CommandLineTools だけの build を手元で再現するコマンド、`swift test` が
`no such module 'XCTest'` で落ちたときの直し方は、hub の
[docs/swift-toolchain.md](https://github.com/akira-toriyama/.github/blob/main/docs/swift-toolchain.md) にある。

**`swift test` が捕まえるのはロジックで、SwiftUI の描画ではない** — XCTest は純粋な層とロジックの層を動かすが、
widget が実際に描かれることは証明しない（例: #17f の GFM の表。parser のテストは通ったのに、本体の行は空白で
描画され、prism でしか見つからなかった）。だから、今も次のようにする:

- **UI の振る舞いは `prism` で、実際に動かして証明する** — 緑のテストだけを根拠に、widget が動くと主張しない。
- prism を撮る手順（tiling WM の下では、ウィンドウが Space を移る）: `PRISM_CONFIG=…toml` を付けて
  `.build/debug/prism` を起動し、window id を取り、`screencapture -l<winid> -o out.png` を実行する。
  `osascript` でのアクティブ化は**しない**（Space が移り、撮影が不安定になる）。hover / pressed / popup /
  アニメーションの状態には、widget の `preview…` の上書きを使い、静止画のスクリーンショットを決定的にする。
- **見た目を変えないはずの変更は、前と後の絵を画素で比べる** — test の中で `TestSupport` の `comparePicture("名前", 絵)` を
  呼び、`main` の worktree で `RENDER_OUT=<dir> swift test --filter <test>`、branch で
  `RENDER_BASE=<dir> swift test --filter <test>` を実行する。絵の作り方と、動く絵の時刻の止め方は、関数の doc コメントに
  ある。`TestSupport` は product なので、アプリも test の target から使える。アプリ本体の target の依存には**入れない**。
- **時間とともに起きることの test は、実時間で待たない** — 混んだ Mac では、0.3 秒の待ちが run loop の 1 周で終わる。
  `TestSupport` の `reaches`（条件が成り立つまで待つ）、`runMainLoop(for:)`（run loop の周回で数える）と、
  `ThemeKitUITests` の `FrameClock`（描かれた frame で数える）で待つ。負荷を足さずに確かめるには、動いている
  `xctest` に SIGSTOP と SIGCONT を交互に送る（例: 50 ms 動かして 400 ms 止める）。

## モジュール（飾りの無い名詞で、`Sill` の prefix は付けない。`Sources/<Name>/`）

| モジュール | 中身 | 層 |
|---|---|---|
| `Palette` | `ThemeSpec` · preset · `HexColor`/`FontKind` — 純粋、Sendable | 純粋（どの `*Core` からも使える） |
| `PaletteKit` | `resolve(ThemeSpec) → ResolvedPalette` · `pal` · `ink`/`onPrimary` · フォント | AppKit / `@MainActor` |
| `Effects` | `EffectSpec` · アニメーションするテーマ · 粒子 · 退場と登場の動き（`resolveExit` / `resolveEntrance`。語彙は `Palette` の `ExitEffect` / `EntranceEffect`、数値はアプリが渡す） | AppKit（animator） |
| `ColorBridge` | `NSColor(_: HexColor)` だけ。`PaletteKit` と `Effects` の両方が再 export するので、どちらを import しても、両方を import しても使える。product は無い | AppKit |
| `ConfigSchema` | 1 つの `Spec<Root>` が、config.toml を decode し、誤りを報告し、その JSON Schema も出力する。行（`[[x]]`）と、名前をユーザーが決める表（`[x.<name>]`）も同じ宣言で書く。キーは型付きの builder（`FieldBuilders.swift`）で書く: 範囲外は丸め、使えない値は無視する。`ConfigFile` が、ファイルを 1 回だけ読んで parse し、報告に行と桁を付け、エディタ用の schema を横に書き出す。log は出さず、報告を返す（[docs/config-schema.md](docs/config-schema.md)） | 純粋 |
| `CLIKit` | daemon の CLI が共有する 1 つの文法: `Grammar` の表 → `resolve` · `dispatch` · `help` · `finish`、`Outcome`、`DoctorReport`。動作が 1 つの tool（glance）は、domain の無い表を書く（[docs/clikit.md](docs/clikit.md)） | 純粋 |
| `LogKit` | `Log(app:)` — family の `/tmp/<app>.log` + `<APP>_DEBUG` の 2 段階の logger。追記用の handle は 1 プロセスに 1 つ | 純粋 |
| `FileWatch` | `FileWatcher(path:debounce:trace:onChange:)` — family の設定ファイルの watcher: atomic な保存をまたいでパスを追い、無いファイルやディレクトリを待つ。trailing debounce、`@MainActor` | 純粋 |
| `DaemonKit` | `DaemonLink(app:controlName:)` — daemon と、それ自身の CLI とのつながり: `flock` した `/tmp/<app>.lock` による生存の確認（`claim` / `probe`）、DNC のコマンドの経路（`post` / `observe`）、status ファイル、client の動詞の exit 3 の `Outcome`、入れたアプリを利用者の identity で署名し直す `daemon --resign`（`resign`）（[docs/daemon-link.md](docs/daemon-link.md)） | 純粋（Foundation、macOS。CLIKit に依存） |
| `ListCore` | 状態を持つ list の widget の裏にある、Foundation だけの純粋なロジック（行 · 選択 · 折りたたみ · DnD の幾何）。List/ComboBox/Menu がこれを包む | 純粋 |
| `GridCore` | `ThemedGridView` の裏にある、Foundation だけの純粋な grid の計算（適応する列数）（#17e） | 純粋 |
| `Motion` | easing の曲線 — 純粋な `Easing` の `f(t)→value`。アプリがフレームごとに標本を取る | 純粋 |
| `Glob` | `globMatch(_:pattern:)` — `*` / `?` の照合。全体に一致し、大文字小文字を区別しない。`!` の除外や空のリストの意味は、アプリが決める | 純粋 |
| `EditDistance` | 編集距離の `levenshtein` だけ。`CLIKit`（flag と domain）と `Palette`（テーマの名前）が、「もしかして」の候補を選ぶのに使う。`package` なので、アプリからは呼べない。product は無い | 純粋 |
| `ScreenCoords` | `appKitPoint(fromCG:primaryHeight:)` · `appKitRect` · `cgPoint(fromAppKit:primaryHeight:)` · `cgRect` — CG（y が下向き）と AppKit（y が上向き）の画面座標の変換。主画面の高さは呼ぶ側が渡す | 純粋（Foundation だけ） |
| `Gesture` | `L U R D` の 4 方向の stroke の認識（wand が使う） | 純粋 |
| `PixelArt` | 純粋なドット絵の格子 `PixelSprite` と、pet の Pac-Man の顔の幾何（`pacManCells` · 口の動きのデータ） | 純粋 |
| `ThemeKit` | 共有のテーマ付き **AppKit widget**（`ThemedTextField`、…） — SwiftUI の bridge が包む、AppKit の*描画*層 | AppKit / `@MainActor` |
| `ThemeKitUI` | 公開の **SwiftUI** widget（`ThemedTextFieldView`、…） — **既定**の UI 層。AppKit は床 3 個だけ（IME の編集コア + 窓の殻 + 選択可能なリッチテキスト/markdown。**AppKit 使用可ポリシー** を見る） | SwiftUI / `@MainActor` |
| `MarkdownKitUI` | 選択可能な **markdown/リッチテキスト** の描画コア（`NSLayoutManager` の inline-code のピル） — SwiftUI の front が残す AppKit の床 3（#17f） | SwiftUI / `@MainActor` |
| `prism` (exe) | 見た目を確かめる bench — カタログのすべてのテーマと、本物の widget を描画する | AppKit + SwiftUI |

**純粋 / AppKit の分離を強制するのは依存グラフで、flag ではない。**
`Palette` はプラットフォーム固有のものを何も import しない。`Palette` だけを link する利用側は、AppKit を一切 link
しない。AppKit の widget の module（`PaletteKit`、`Effects`、`ColorBridge`、`ThemeKit`）を、純粋な `*Core` の依存に**決して**しては
ならない。アプリがそれらを使うのは、自分の *View* 層からだけにする。module の名前は、その主な公開型の名前と変える
（module は `ThemeKit`、型は `ThemedTextField` — `Module.Module` の衝突を避ける）。公開の SwiftUI の front は
**`ThemeKitUI`** である（SwiftUI ネイティブの widget。残っている `NSViewRepresentable` は、床 1 の field の host —
`ThemedTextFieldView` と採用の継ぎ目 `FieldHostProxy` — と、床 2 の `PopupAnchorProxy`・`BackdropMaterial` だけ）。アプリは
*それ*を自分の View 層から使う。変わらない方針: AppKit を、どうしても要る床 3 個に閉じ込める（IME の field editor の
コア + nonactivating panel の窓の殻 + 選択可能なリッチテキスト/markdown の描画コア）。これは
**widget 層では 2026-08-02 に完了した**。その状態はラチェットが保っている（**AppKit 使用可ポリシー** を見る）。

## テーマの契約

widget にテーマを当てるには、`ResolvedPalette` を**代入**して描き直す:

```swift
public var palette: ResolvedPalette { didSet { applyTheme() } }
```

resolve は AppKit の側で行う（`NSColor` が Sendable ではないので、`@MainActor`）。正規の role の field だけを使う。
role の名前を作っては**ならない**:
`background · foreground · muted · tertiary · primary · secondary · border · hover · selection · error`
（+ `backgroundAlpha`）。アクセントの慣習: focus / active を示すものは `primary` にする。`backgroundMode` は、この
中に**入らない**。これは `ThemeSpec` の field、つまり `resolve` への**入力**で、`ResolvedPalette` に対応するものは無い
（`ResolvedPalette` が持つほかの 3 つの stored field は、`font`、`vibrancyMaterial`、`forceDarkAqua`）。spec と
resolved は、ここで最も混同しやすい対である。残りの用語は [docs/glossary.md](docs/glossary.md) にある。

`ThemeKit` は AppKit の widget kit である（PaletteKit がテーマを resolve し、ThemeKit がそれで描く）。
**`ThemeKitUI`** がそれを包み、公開の **SwiftUI** の front、つまり widget の既定の front になる。AppKit を残すのは、
避けられない床 3 個だけ — IME の field editor、nonactivating の panel/popup の殻、選択可能なリッチテキスト/markdown の
描画コア（**AppKit 使用可ポリシー** を見る）。
view の状態は、SwiftUI の `@State` ではなく `@ViewState` で宣言する。macOS 27 の SDK の `@State` は、Xcode の無い Mac
では build できない（理由は `Sources/ThemeKitUI/ViewState.swift`、検査は `scripts/view-state.sh`）。
widget が sill に入るのは、そうしなければ 2 つ以上のアプリが手で描くことになるとき（rule of three）。どの widget も、
`prism` の showcase を**必ず**足す。showcase は 2 つの view からなる。1 つは `ThemeKitUI` の中の SwiftUI の view
`Themed<Widget>View` で（2026-08-02 から SwiftUI ネイティブ。AppKit は登録済みの床を通してだけ）、prism が import する。
もう 1 つは、palette を `p` で受け取る view `Mock<Widget>` である（`ShowcaseBench` に準拠させて、キャプション付きの
セルの共有の枠を使い、その tab に `KitFamily` の case を与える）。こうすると、すべてのテーマで実際に動く形で現れる（prism はアプリの View を
決して import しない → ずれが生じない）。`ThemeCard` は**廃止済み**である。mock は「`ThemeCard` に配線されている」と
述べる以前のメモは、その削除より前のもの。

## AppKit 使用可ポリシー（確定 2026-06-23・更新 2026-06-30〔床2個→床3個〕 — sill widget kit）

ウィジェット層は **SwiftUI が既定**（`ThemeKitUI` が本物の SwiftUI 部品ライブラリ）。**AppKit は原則禁止** — 許可されるのは SwiftUI で本質的に不可能な次の **3点だけ**で、それ以外で AppKit が要ると感じたら「SwiftUI では不可能」として必ず**相談**する（勝手に AppKit を広げない）。許可される3点:

1. **IME（日本語入力）の根幹** — `NSTextField` の field editor（変換中=marked text の検知＋変換確定前の Enter/Esc/↑↓ の出し分け）。AppKit は**編集コアだけ**・枠/ラベル/アイコン/配色/エラーは SwiftUI。
2. **「前面/フォーカスを奪わず浮く窓」＋「親窓からはみ出す popup」** — `.nonactivatingPanel`。AppKit は**窓の殻だけ**・中身は `NSHostingView` 経由で全て SwiftUI。窓の後ろをぼかす背景（`NSVisualEffectView`）は殻の一部で、`ThemedBackdropView` を通してだけ使う。
3. **選択可能なリッチテキスト描画（markdown 等）** — 連続選択/コピー ＋ inline-code の角丸ピル（`NSLayoutManager.fillBackgroundRectArray`）＋ `NSTextTable` の本物の表/コードブロック/blockquote 罫線。SwiftUI の `Text`/`textRenderer` は `.textSelection` と**排他**で両立不可（2026-06-30 prism で実証）。AppKit は **NSTextView 描画コアだけ**・配色/フォント/位置/データは sill role、窓殻は #17i WindowShell。

それ以外はすべて SwiftUI:

- ドット絵 = `Image(…).interpolation(.none)`（`NSViewRepresentable` blitter にしない）
- 粒子グロー = SwiftUI `Canvas` の `.addFilter(.shadow)`（`NSShadow`/`NSViewRepresentable` にしない・fidelity 問題なら**要相談**）
- blur = SwiftUI `Material`（`.ultraThinMaterial` 等）。`Material` に無い AppKit の material（`.menu`・`.hudWindow` 等）は、palette の `vibrancyMaterial` に入れて `ThemedBackdropView`（床2）に描かせる。`NSVisualEffectView` をほかの場所に作るのは**要相談**
- GFM 表 = 単体表示なら SwiftUI `LazyVGrid`。ただし**選択可能な markdown 本文内の表**は floor #3 の `NSTextTable`（連続選択のため本文ごと NSTextView・2026-06-30 更新。旧「薄 NSTextView backend は不可」を上書き）

この3点を超えて AppKit を足したくなったら必ず**要相談**。帰結: `ThemeKitUI` に残る AppKit は**床3個**（IME 編集コア＋窓の殻＋選択可能リッチテキスト描画）だけ。設計の全文＝[`docs/ROADMAP.md`](docs/ROADMAP.md) #16.5/#17。

**このポリシーは機械強制されている** — `scripts/appkit-floor.sh`（CI: `build.yml` の
`appkit-floor` job）。allow-list を**集合として等価比較**するので双方向のラチェット:
未登録の AppKit 構造が増えても落ち、コードが消えた stale entry が残っていても落ちる
（＝移行 PR は自分の行を消すことになり、リストは縮む一方）。**床外しは 2026-08-02 に
完了** — allow-list は床の 4 行だけ（床1 `ThemedTextFieldView`＋同ファイルの
`FieldHostProxy` 採用継ぎ目・床2 plumbing `PopupAnchorProxy`・床2 の背景
`BackdropMaterial`・床3 `MarkdownTextView`）。**green の意味を誤読しないこと** —— 「負債が増えなかった」の
意味は変わらず、ここから DEBT が 1 でも数えられたらそれ自体が退行。

## アイコン（SVG、v1.8.0 から）

アイコンはすべて SVG で、**SwiftDraw** が描画する（ThemeKit だけの依存で、`< 0.25.0` に固定する — 0.25 以降は、Xcode
にしか無い `#Preview` の plugin を必要とし、CLT の build を壊す）。読み込みには、`phosphorImage(name:pt:weight:)`
（Phosphor、MIT — 普段使う glyph）か、`simpleIconImage(name:pt:)`（Simple Icons、CC0 — ブランド / アプリのロゴ）を
使う。どちらも template の `NSImage` を返し、widget がそれに色を付ける。どの widget の `*Symbol: String?` の field も、
今は **Phosphor の slug**（例: `"caret-down"`）を取り、内部の resolver が `phosphorImage` で読み込む。SF Symbols は
コードベースから**なくなった**（SF→Phosphor の一掃、ROADMAP #2 は完了している）。resolve 済みの画像は、
`ThemedButton/FAB.leadingImage` か `ThemedToolBar.ButtonItem.image` に渡す（対応する `*Symbol` に優先する。template ⇒
色を付ける、多色 ⇒ そのまま）。**`Sources/ThemeKit/Resources/` に vendor したものは、選んだ一部で、カタログの全体では
ない** — 要る glyph がそこに無ければ、[`Resources/README.md`](Sources/ThemeKit/Resources/README.md) に従って足す:
`curl` を 1 回、それから `scripts/icon-assets.sh`。DEBUG では、無い名前を引くと、その README のパスも表示される。

**ThemeKit は resource bundle を持たない。** `scripts/icon-assets.sh` は、`Resources/` の下のファイルを、
`Sources/ThemeKit/IconAssets.generated.swift` の中の表に文字列として埋め込む。`phosphorImage` と `simpleIconImage` は、
その表を読む。`scripts/icon-assets.sh --check`（CI の job `appkit-floor`）は、表がファイルと違うと失敗する。アプリが
link する target に `resources:` を足さない: bundle が起こした crash は、`Icons.swift` の冒頭に記録してある。

## 慣習

- commit: 規約の正本は `.github` の
  [CONTRIBUTING.md](https://github.com/akira-toriyama/.github/blob/main/CONTRIBUTING.md)（`commit-lint` が強制する）。
  例: `:sparkles:(themekit)^ …`。squash-merge する。pull request の番号 `(#N)` は、merge のときに GitHub が末尾に付ける。
- ライブラリへの**追加**の変更 ⇒ **minor の版上げ + 対応する git tag**。アプリの family に合わせて `v` を付ける
  （facet は `v6.0.0` を出している、…）。SwiftPM は任意の `v` を取り除くので、`.upToNextMinor` の pin は変わらずに
  解決する。（tag `0.17.0`…`0.32.0` はこれより前のもので、`v` なしのまま残す。`v` が付くのは `v0.33.0` から。公開した
  tag を書き換えない。）
- **その版は自分で計算せず、tag も手で切らない。**
  `.github/workflows/release.yml` が、main への push のたびに `glyph release` を実行する。版が最も高い `v*` tag からの、
  squash に強い 1 回の walk が、次の版とノートの**両方**を導き、1 つの rolling の **DRAFT** release を作成・更新する。
  その draft を公開すると、tag ができる。だから release を切ることは、glyph の判定を review することで、計算することでは
  ない。判定は、`glyph release --dry-run`（手元では `GH_TOKEN` が要る）か、`dry_run: true` を付けた workflow の dispatch
  で、いつでも先に見られる。公開の手順の正本は、hub の
  [docs/app-release.md](https://github.com/akira-toriyama/.github/blob/main/docs/app-release.md)。
  sill は意図して tag をまとめる: 6 つの利用側が一斉に上げる日（flag day）に値するまとまりだと誰かが決めるまで、
  draft には変更が溜まっていく。
  **main にある修正は、release されていない** — この区別のせいで、`#138` は 8 日間届かず、wand#182 は止まった
  ままになった（t-vq7x）。
- **公開の名前を 1 つでも削除・改名する commit の sigil は `!`（major）。** 版を決めるのは sigil だけ（`glyph.toml`）。
  対象: 型、関数、`.library` の product、`Theme` の case **または** その rawValue、effect / pet の名前、vendor した
  アイコンの slug。gemoji は版に効かない: `:boom:` でも、sigil が `^` なら minor になる。`!` より低い sigil は、破壊的変更を
  見えないまま出荷する。`catppuccin-latte` が v1.36.0 でカタログから消え、wand を次の pin の更新で壊したのは、まさに
  これだった。
- 削除は、目ではなく**機械**で検査する — 関門は **`scripts/api-guard.sh`** で、CI ですべての pull request に対して
  動く（`build.yml`、job `api-guard`）。Swift の API の表面**と** `.library` の product の集合を merge-base と比べ、
  宣言された level を `glyph` から読み、削除が major 未満の判定で出荷されるときに限って失敗する。削除を push する前に、
  手元で実行する。
  基準は tag ではなく **merge-base** である: sill は tag をまとめるので、tag を基準にすると、ほかの pull request の
  削除まで引き継いでしまう。死角: 差分の道具が見るのは case の**識別子**で、rawValue の**文字列**ではない。rawValue の
  改名は、問題なしと報告される（測定済み）。その経路を守るのは `VocabularyTests` だけ。
  本当に破壊的でないものは、理由を書いて `.api/breakage-allowlist.txt` に入れる。
- **利用側が `.upToNextMinor` で pin していても** major が大事な理由: その pin は、新しい minor も新しい major も
  同じように除外するので、bump の level は自動の保護を何ももたらさない。安全の仕組みは pin のほうである。major の役目は、
  人間が手で pin を上げるときに読む合図になること、それだけ。だから、判定を誤った削除は高くつく: 誰かが見ている、
  まさにその瞬間に、見えない。
- TOML は CI で taplo の lint にかける。

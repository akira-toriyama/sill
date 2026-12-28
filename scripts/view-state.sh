#!/usr/bin/env bash
#
# view-state — a view declares its state with `@ViewState`, never `@State`.
#
# WHY
# ---
# In the macOS 27 SDK, SwiftUI's `@State` is a macro whose plugin comes with
# Xcode only. The Homebrew formulae of the apps build sill from source and do
# not ask for Xcode, so on a Mac with CommandLineTools 27 alone one `@State` in
# ThemeKitUI fails the install of every app that links it (measured 2026-12-28
# with perch v6.0.1). `Sources/ThemeKitUI/ViewState.swift` has the alias and
# what it changes.
#
# No build shows the mistake. Xcode has the plugin, and the CommandLineTools
# build in CI runs on macos-26, whose SDK has no such macro. This gate can go
# once a pull request is built with CommandLineTools 27.
#
# THE RULE (no allow-list): outside comments and string literals, no file under
# Sources/ says `@State` or `@SwiftUI.State`. prism is included, because
# `swift build` compiles it too.
#
# BLIND SPOT: another Xcode-only macro. The CommandLineTools build in CI fails
# on `@Entry` and `#Preview`, and `State` is the only macro for app code that
# the 27.3 SDK's SwiftUI adds to the 26.5 one (measured 2026-12-29).
#
# Usage: scripts/view-state.sh [--list]
# Exit:  0 = no `@State` · 1 = found one · 2 = the gate could not run.

set -euo pipefail
cd "$(dirname "$0")/.."

python3 - "${1:-}" <<'PY'
import pathlib, re, sys

BANNED = re.compile(r'@(?:SwiftUI(?:Core)?\s*\.\s*)?State\b')
ALIAS  = re.compile(r'@(?:ThemeKitUI\s*\.\s*)?ViewState\b')

def blank(m):
    """The match with everything but its line breaks removed, so that a line
    number in the stripped source is the line number in the file."""
    return "\n" * m.group(0).count("\n")

def code_only(src):
    # Literals go first, so that a `//` inside a string is not read as a comment.
    src = re.sub(r'"""(?:.|\n)*?"""', blank, src)
    src = re.sub(r'"(?:\\.|[^"\\\n])*"', blank, src)
    src = re.sub(r'/\*(?:.|\n)*?\*/', blank, src)
    return re.sub(r'//[^\n]*', '', src)

files, uses, bad = 0, [], []
for path in sorted(pathlib.Path("Sources").rglob("*.swift")):
    files += 1
    for n, line in enumerate(code_only(path.read_text(encoding="utf-8")).split("\n"), 1):
        uses += [f"{path}:{n}"] * len(ALIAS.findall(line))
        bad  += [f"{path}:{n}"] * len(BANNED.findall(line))

if sys.argv[1] == "--list":
    print("\n".join(uses))
    sys.exit(0)

# A scan that finds no `@ViewState` either is reading the wrong tree, or its
# patterns stopped matching. Its "no @State" would mean nothing.
if not uses:
    print(f"view-state: no @ViewState in {files} file(s) under Sources/ — the scan is broken.", file=sys.stderr)
    sys.exit(2)

if bad:
    print("view-state: `@State` does not build without Xcode on the macOS 27 SDK:", file=sys.stderr)
    for where in bad:
        print(f"  + {where}", file=sys.stderr)
    print("""
  Write `@ViewState` instead, with `import ThemeKitUI` outside that module.
  Sources/ThemeKitUI/ViewState.swift says why.""", file=sys.stderr)
    sys.exit(1)

print(f"view-state: ok — {len(uses)} @ViewState and no @State in {files} file(s).")
PY

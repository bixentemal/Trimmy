# Trimmy OCR ✂️🔍 — Paste once, run once. Now from screenshots too.

[![macOS 15+](https://img.shields.io/badge/macOS-15%2B-0d0c0a?style=flat-square)](https://www.apple.com/macos/)
[![License](https://img.shields.io/github/license/bixentemal/Trimmy?style=flat-square)](LICENSE)
[![Upstream](https://img.shields.io/badge/fork%20of-steipete%2FTrimmy-blue?style=flat-square)](https://github.com/steipete/Trimmy)

> **This is a fork of [steipete/Trimmy](https://github.com/steipete/Trimmy)** that adds one feature:
> **Paste Text from Image**. Everything else is upstream's work, unchanged. The app is named
> **Trimmy OCR** and uses its own bundle identifier, so it installs and runs alongside the official
> Trimmy without touching its settings or permissions.

Trimmy is a macOS menu-bar app that turns copied multi-line shell snippets into one pasteable command. It watches the clipboard and uses command cues plus configurable sensitivity to avoid rewriting ordinary prose and code.

This fork adds a second source of text: **any image on your clipboard**. Copy a screenshot of a
command, a code block in a video call, or a page of a book, and paste it as text.

![Trimmy menu showing Paste Trimmed and Paste Original to Ghostty](trimmy.png)

```sh
printf '%s\n' \
  'Trimmy' \
  'is ready'
# clipboard → printf '%s\n' 'Trimmy' 'is ready'
```

Trimmy rewrites the copy once; your next paste is a single command.

## Install

This fork is **not signed with an Apple Developer ID and not notarized**, because it is built without
a paid signing identity. macOS therefore quarantines the download and refuses to open it until you
clear that flag yourself. Install it only if you are comfortable with that.

1. Download `TrimmyOCR-<version>.zip` from [the latest release](https://github.com/bixentemal/Trimmy/releases/latest).
2. Unzip it and move `TrimmyOCR.app` to `/Applications`.
3. Remove the quarantine flag, otherwise macOS reports the app as damaged:

```sh
xattr -dr com.apple.quarantine /Applications/TrimmyOCR.app
```

4. Open it. The scissors icon appears in the menu bar.
5. Grant **Accessibility** permission when prompted (System Settings → Privacy & Security →
   Accessibility). Every paste action needs it; automatic clipboard trimming works without it.

Upgrading to a later build resets that grant, because an unsigned app is identified by its code
hash and each build has a new one. If pasting stops working after an update, run
`tccutil reset Accessibility com.bixentemal.trimmy-ocr` and grant the permission again.

Prefer the official, signed, notarized app without OCR? Install upstream instead:
`brew install --cask steipete/tap/trimmy`. Both can be installed at the same time.

Auto-updates are disabled in this fork — it has no key to sign an update feed with. Check the
releases page for new builds.

## Quick start

1. Open Trimmy. The scissors icon appears in the menu bar.
2. Copy the three-line `printf` command above.
3. Paste into a terminal. Trimmy has changed the clipboard to one line, so the shell runs it once and prints:

```text
Trimmy
is ready
```

The default sensitivity is Low in general apps and Normal in terminals. Use **Paste Original** from the menu whenever you need the untouched copy.

![Terminal example showing a wrapped command flattened into one line](term-example.png)

## Read text from images

When the clipboard holds an image, the menu shows **Paste Text from Image**. It recognizes the text
on device, pastes it into the frontmost app, and puts the image back on the clipboard — so the copy
you made is still there afterwards.

```text
┌─────────────────────────┐
│ Deploy checklist        │     Deploy checklist
│                         │
│ • Run the test suite    │  →  • Run the test suite
│ • Tag the release       │     • Tag the release
│     - use vMAJOR.MINOR  │         - use vMAJOR.MINOR
└─────────────────────────┘
```

Recognition uses Apple's Vision framework — the same engine behind Live Text. Nothing leaves your
Mac, there is no API key, and it works offline.

**Layout is reconstructed, not just characters.** Vision returns each line's text and where it sits,
but strips indentation and blank space. This fork rebuilds both from the recognized geometry:

- Lines are ordered top to bottom, and fragments sharing a visual line are merged left to right.
- Horizontal offsets become leading spaces, measured against the actual character width of the
  recognized text, so indentation survives at any font size or screen resolution.
- Vertical gaps wider than the usual line pitch become blank lines, restoring paragraph breaks.
- Near-equal indents snap to a shared level, so recognition jitter cannot stagger a list.

The action is off the critical path: nothing runs until you invoke it, so copying a screenshot never
triggers background work.

Turn the menu entry off in **Settings → General → Menu actions**. Assign a global shortcut in
**Settings → Shortcuts** (default ⌘⌥O, disabled until you enable it).

## Choose when Trimmy acts

Trimmy uses separate sensitivity settings for general apps and terminals. It recognizes Terminal, iTerm, Ghostty, Warp, kitty, WezTerm, Hyper, Alacritty, and cmux, and you can exclude specific apps or browser sites from automatic trimming.

| Level | Behavior |
| --- | --- |
| **None** | Disables automatic trimming in general apps. |
| **Low** | Requires strong cues such as pipes, redirects, or `\` continuations. |
| **Normal** | Handles typical multi-line commands with flags. This is the terminal default. |
| **High** | Flattens most command-shaped text. **Paste Trimmed** always uses this level. |

Prompt gutters such as `$` and `#` are removed when they prefix a command, while Markdown headings remain intact. Automatic trimming skips large clipboard blobs as a safety valve.

## Paste actions and permissions

**Paste Trimmed** and **Paste Original** can be assigned global shortcuts. Their menu previews name the target app and show what trimming removed before sending a paste keystroke.

These paste actions need macOS Accessibility permission. Trimmy prompts for it when necessary and links to **System Settings → Privacy & Security → Accessibility**. Automatic clipboard rewriting still works without simulated paste access.

## Other cleanup actions

The menu can reflow hard-wrapped Markdown while preserving headings, lists, blank lines, and fenced code. A separate action removes URL query parameters while retaining configured identity parameters such as YouTube video IDs, GitHub tabs, and Figma node IDs.

Box-drawing gutters such as `│` and `┃` can also be removed from copied terminal output without stripping real shell pipes.

![Markdown reformatting example](markdown-trimmed.jpg)

## Headless CLI

`TrimmyCLI` uses the same trimming engine without the menu-bar app. Run it from the source checkout:

```sh
printf '%s\n' 'echo hello \' '  world' | swift run TrimmyCLI --trim --force
```

The result is `echo hello world`. The packaged app can install `trimmy` from **Settings → Advanced**, and Linux binaries are attached to [GitHub Releases](https://github.com/steipete/Trimmy/releases/latest).

See the [CLI reference](docs/cli.md) for file input, JSON output, all options, and exit codes.

## How it works

- A roughly 150 ms timer watches for pasteboard ownership changes, followed by an 80 ms grace period for promised clipboard data.
- Clipboard writes carry a `com.steipete.trimmy` marker so Trimmy does not process its own output.
- Clipboard content stays local. Trimmy has no telemetry or account system; its network use is Sparkle's update check.

The [technical specification](docs/spec.md) covers the detection heuristics, settings, and pasteboard behavior in more detail.

## Development

Trimmy requires Swift 6.2 and macOS 15 or later, and `xcode-select` must point at Xcode rather than
the Command Line Tools (the SwiftUI previews macro plugin lives in Xcode).

```sh
swift build
swift test
pnpm check
./Scripts/package_app.sh release   # produces TrimmyOCR.app
```

Packaging signs ad-hoc by default in this fork, so it works without a Developer ID. Set
`APP_IDENTITY` to sign with your own certificate instead.

### Accessibility permission after a rebuild

An ad-hoc signature has no stable identity: macOS pins the Accessibility grant to the binary's
code hash, and every rebuild produces a new one. The old grant then silently stops applying — the
checkbox still looks enabled in System Settings, but the app reports "Accessibility needed to
paste" and every paste action no-ops.

Unchecking and re-checking the box does not help; it keeps the stale hash. Clear the entry instead,
then re-grant:

```sh
tccutil reset Accessibility com.bixentemal.trimmy-ocr
```

Relaunch the app and click **Grant Accessibility** in its menu. Signing with a real Developer ID
(`APP_IDENTITY`) avoids this entirely, since the grant then follows the certificate rather than the
hash.

## Related

- [steipete/Trimmy](https://github.com/steipete/Trimmy) is the upstream project this forks. All
  credit for Trimmy itself goes there; this fork only adds image text recognition.
- [trimmy.app](https://trimmy.app) is the project website.
- [Alfred Trimmy](https://github.com/jimmystridh/alfred-trimmy) is a community Alfred workflow.
- [CodexBar](https://codexbar.app) keeps Codex token windows visible in the menu bar.
- [MCPorter](https://mcporter.dev) is a TypeScript toolkit and CLI for Model Context Protocol servers.
- [Oracle](https://github.com/steipete/oracle) is a multi-model prompt bundler and CLI.

## License

[MIT](LICENSE) — built by [Peter Steinberger](https://github.com/steipete) in Vienna, with help from a small pair of scissors. Image text recognition added in this fork by [bixentemal](https://github.com/bixentemal).

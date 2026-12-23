# Spindle

English | [한국어](README.ko.md)

Spindle is an open source (MIT) menu bar app for macOS that saves quick Markdown notes to Obsidian without leaving what you are doing.

![Spindle popup](docs/popup.png)

- Lives only in the menu bar. No Dock icon, and it does not appear in Cmd-Tab.
- Click the pin icon or press Ctrl+Option+N (you can change this key in Settings) to open a popup below it and type Markdown.
- Cmd+Return saves the note and closes the popup. Shift+Cmd+Return appends to the most recent note.
- Esc or a click outside closes the popup. The draft is kept, also after a restart.
- Cmd+1 to Cmd+9 pick a favorite folder, Cmd+O opens the folder search, and Cmd+, opens Settings.
- Works while Obsidian is closed.
- Interface in English, Korean, Japanese, Simplified Chinese and Spanish.
- No network access and no analytics.

## Requirements

- macOS 14 Sonoma or later, Apple silicon or Intel
- Obsidian, or a folder you add by hand. Spindle finds vaults from Obsidian's own settings file and reads the folder directly, so Obsidian does not need to be running.

## Install

### Homebrew (recommended)

```sh
brew install --cask Seo650/tap/spindle
```

Spindle then opens without a warning. It is free, signed with its own certificate and not notarized by Apple (that needs a paid Apple account), so the cask removes the quarantine flag that macOS puts on downloads. You can read [the cask](https://github.com/Seo650/homebrew-tap/blob/main/Casks/spindle.rb) before installing. Use the full name as shown: Homebrew asks you to trust third-party taps otherwise.

### Manual download

1. Download the latest `Spindle-x.y.z.zip` from [Releases](https://github.com/Seo650/Spindle/releases/latest), unzip it and move `Spindle.app` to `Applications`.
2. macOS blocks apps that are not notarized. Run this once in Terminal before the first launch:

```sh
xattr -dr com.apple.quarantine /Applications/Spindle.app
```

<a id="open-anyway"></a>

<details>
<summary>Without Terminal: Open Anyway</summary>

1. Open Spindle. macOS says it cannot verify the app. Click Done.
2. Open System Settings > Privacy & Security and scroll to Security.
3. Click Open Anyway, then enter your password. The button stays for about an hour after a blocked launch; if it is gone, open Spindle again.

Control-click > Open no longer works on macOS 15 and later.

</details>

### Build it yourself

Apps built on your own Mac are never quarantined. See [Build from source](#build-from-source).

## First launch

If your vault is in iCloud Drive, macOS may ask for access to iCloud Drive the first time Spindle opens the folder. Allow it so Spindle can save notes there.

### Choose a folder

Spindle reads Obsidian's settings file and lists the vaults it finds. Pick the folder where notes should go. You can also add a folder by hand in Settings. After that the popup shows a short guide; just start typing to replace it.

Spindle adds itself to your login items on the first launch, so that it is there after a restart. You can turn this off in Settings.

## How to use

| Shortcut | Action |
| --- | --- |
| Ctrl+Option+N | Open the popup below the menu bar icon. You can change this key in Settings. |
| Cmd+Return | Save a new note and close. |
| Shift+Cmd+Return | Append to the most recent note. |
| Cmd+1 to Cmd+9 | Pick a favorite folder. |
| Cmd+O | Open the folder search. |
| Cmd+, | Open Settings. |
| Esc | Close the popup. The draft is kept. |

Clicking outside the popup also closes it, and the draft is kept, also after a restart.

- New note and Append mode: Append lists the last 5 notes saved with Spindle. Pick one to add text to it.
- A folder you pick in the popup applies to that note only. Click Make Default to keep it for later notes.
- Type a name that does not exist in the folder search to create that folder. `Class/Homework` creates both.
- The button at the top right opens Obsidian: the vault, or the chosen note in Append mode.
- The first line becomes the file name. If a file with that name already exists, Spindle never overwrites it and adds a number to the name.
- Spindle adds a `date` property to the note. You can turn this off in Settings.
- Appended text goes at the end of the file under a heading such as `### 2026-12-23 Added` (Korean interface: `### 2026-12-23 내용추가`). There is one heading per day.

## Where notes go

Spindle saves notes as `.md` files in the folder you choose inside your vault. If you type this in New note mode:

```text
Reading list

- The Design of Everyday Things
- Thinking, Fast and Slow
```

Spindle saves `Reading list.md` in that folder:

```markdown
---
date: 2026-12-23
---

Reading list

- The Design of Everyday Things
- Thinking, Fast and Slow
```

When you append the next day, 2026-12-24, Spindle adds this at the end of the file. If the note's `date` or its last dated heading is today, only the text is added.

```markdown
### 2026-12-24 Added
- Dune
```

## Privacy

Spindle does not connect to the network and has no analytics or usage tracking. To list folders, it reads the folder names in the vaults it finds. It writes notes only to the folder you choose, and reads a note only when you append to it. Beyond that it uses only Obsidian's settings file and its own settings and draft. macOS may ask for access to iCloud Drive, Documents, Desktop, Downloads, or an external or network volume when your vault is there; Spindle uses that access only to list folders and save your notes.

## What Spindle does not do

Spindle is only for quick notes. It has no images or attachments, no voice input, no note list, no search inside notes, no auto update, and no AI features. The folder search (Cmd+O) only picks a folder.

Spindle is not affiliated with Obsidian. The Obsidian name and logo are trademarks of Obsidian; the logo is used only on the button that opens Obsidian and is not covered by this project's MIT license.

## Build from source

```sh
swift test
scripts/build-app.sh
```

`scripts/build-app.sh` creates `build/Spindle.app`. Use `--universal` to build for Apple silicon and Intel, `--debug` for a debug build, and `--version X.Y.Z` to set the bundle version. Run `scripts/build-app.sh --help` for all options. `scripts/test.sh` runs the tests.

The script signs with the "Spindle Release" certificate when it exists in the keychain and with an ad-hoc signature otherwise. Set `SPINDLE_SIGN_IDENTITY` to use another identity. `scripts/make-identity.sh` creates "Spindle Release" and keeps an encrypted backup in `~/.spindle-signing`.

To prepare a release:

```sh
scripts/release.sh 0.1.0
```

It runs the tests, builds a universal app with `--require-identity`, writes `dist/Spindle-0.1.0.zip`, prints its SHA-256, and fills the version and sha256 into `packaging/homebrew/spindle.rb`. It does not publish anything; it prints the commands to run by hand.

## Uninstall

Quit Spindle first. Then run:

```sh
brew uninstall --cask spindle
```

Or move `Spindle.app` from `Applications` to the Trash. To remove the settings and draft too, use `brew uninstall --zap --cask spindle`. Notes in your vault are not removed.

## License

MIT. See [LICENSE](LICENSE).

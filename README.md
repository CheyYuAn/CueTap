<h1 align="center">CueTap</h1>

<p align="center">
  Live coding without typos: press any keys, and your prepared code appears.
</p>

<p align="center">
  <a href="LICENSE"><img alt="license MIT" src="https://img.shields.io/badge/license-MIT-blue"></a>
  <img alt="version 0.5.1" src="https://img.shields.io/badge/version-0.5.1-brightgreen">
  <img alt="macOS 26.3+" src="https://img.shields.io/badge/macOS-26.3%2B-lightgrey">
  <img alt="no network" src="https://img.shields.io/badge/network-none-informational">
  <a href="https://github.com/CheyYuAn/CueTap/stargazers"><img alt="stars" src="https://img.shields.io/github/stars/CheyYuAn/CueTap?cacheSeconds=600"></a>
  <a href="https://github.com/CheyYuAn/CueTap/network/members"><img alt="forks" src="https://img.shields.io/github/forks/CheyYuAn/CueTap?cacheSeconds=600"></a>
</p>

<p align="center">
  <a href="#install">Install</a> &bull;
  <a href="#permissions">Permissions</a> &bull;
  <a href="#usage">Usage</a> &bull;
  <a href="#configurations">Configurations</a> &bull;
  <a href="#commands">Commands</a> &bull;
  <a href="#with-an-ai-agent">AI agent</a>
</p>

<p align="center">
  <img src="assets/menu.webp" height="300" alt="The CueTap menu bar item, showing demo state, the advance shortcut, and the configuration list expanding in place">
  <img src="assets/typing.webp" height="300" alt="Three prepared snippets appearing in an editor while the presenter types freely, each one landing where the cursor was placed">
</p>

CueTap is for live demos, talks and screen recordings. You give it the code or text you want on screen. On stage you press the shortcut and type anything at all, and the prepared text comes out key by key, in the order a person would write it.

- **No rehearsal recording required.** Give CueTap your finished code or text, and it generates the typing steps for your chosen environment. You don't need to type everything once to record a demo.
- **Code that takes shape like it does in real life.** CueTap can type both brackets, move the cursor back inside to fill them, or create an empty tag before adding its attributes. These are the kinds of steps people take when writing code, making the demo feel more like real coding. CueTap generates them from your finished code—without a recording, a capability many similar tools don't offer.
- **Present across apps.** Use CueTap in editors, terminals, browser fields and other apps. A single demo can move between files, windows and applications.
- **Stay out of the way.** CueTap is a macOS command line tool with a menu bar icon: no main window, no Dock icon and no network access.

You can ask your AI agent to read this README and set up CueTap for you, or follow the instructions below yourself. CueTap's CLI lets your agent manage configurations and control the tool: send it your code and tell it what you need, and it can prepare the demo and help turn features on or off. See [With an AI agent](#with-an-ai-agent) for the included agent skill.

## Install

```sh
brew install CheyYuAn/cuetap/cuetap
```

Or grab the archive from [Releases](https://github.com/CheyYuAn/CueTap/releases), then:

```sh
xattr -d com.apple.quarantine cuetap
sudo mv cuetap html-demo.json /usr/local/bin/
```

The `xattr` line clears the quarantine flag macOS puts on browser downloads. Homebrew downloads never carry it.

From source, with Xcode 27 or later:

```sh
git clone https://github.com/CheyYuAn/CueTap.git
cd CueTap && Skills/cuetap/scripts/build-local.sh "$PWD"
```

## Permissions

CueTap intercepts and emits keyboard events, so macOS requires two grants in System Settings under Privacy & Security:

- Input Monitoring
- Accessibility

Run `cuetap start` and click the icon in the menu bar. What is still missing is listed at the top, numbered; click each row and allow it. CueTap notices and carries on by itself, without another command.

The grants belong to whatever launched CueTap. Started from Terminal, that is Terminal. With Launch at Login, behind the gear in the menu, macOS starts `cuetap` on its own and the grants go to `cuetap` itself.

While a demo runs, CueTap holds the input source its script needs, ABC/U.S. for English and the system's Pinyin - Simplified for Chinese, and restores your own when it stops. Pinyin has to be enabled only for demos that type Chinese.

Releases after 0.5.1 are signed with the same certificate every time, so the grants survive upgrades from then on. The first upgrade to one of them needs both grants once more, because earlier versions were signed differently each time. `cuetap doctor` tells what is missing.

## Usage

```sh
cuetap start
```

The icon appears in the menu bar and the bundled example loads. The menu shows the shortcuts and the configurations, and a dashed arrow points at what to do next; Arrow Hints, behind the gear, turns it off. It speaks English, Simplified Chinese and Traditional Chinese and follows your system. Open `tests/test.html` in an editor, put the cursor where the text belongs, press Command-Shift-R, and type anything.

One configuration can hold several segments, for text that belongs in different places. At the end of a segment CueTap keeps swallowing keystrokes while you navigate with the mouse, across files and applications. Command-click where the next segment starts and typing resumes there. After the last segment the keyboard stays locked for three seconds, absorbing keys pressed a beat too late, then the demo stops itself.

`cuetap stop` ends a demo, `cuetap quit` shuts the process down.

If macOS cuts CueTap off from the keyboard, the demo ends, the icon stays, and the menu says what happened and offers a restart.

## Configurations

A configuration lists the actions to emit, as literal text or a named key with an optional repeat count. The named keys are `left`, `right`, `enter`, `tab` and `backspace`. Chinese adds an input switch and pinyin words, described below.

```json
{
  "version": 2,
  "name": "My Demo",
  "segments": [
    {
      "name": "Segment 1",
      "actions": [
        { "type": "text", "value": "<div></div>" },
        { "type": "key", "key": "left", "count": 7 },
        { "type": "text", "value": " class=\"body\"" }
      ]
    }
  ]
}
```

Drop a file into `~/Library/Application Support/CueTap/configurations/` and it appears in the menu, or import one from anywhere with `cuetap load FILE`. Imported files are copied, never modified.

You do not have to write actions by hand. Put the text you want to type in a file and compile it for your editor:

```sh
cuetap compile --profile vscode-c --output demo.json main.c
```

The compiler types every pair as both halves and a step back inside, writes tags as an empty element and fills the attributes in afterwards, leaves indentation to the editor and presses Tab or Backspace only where the editor's own rules would land somewhere else, and steps over closing braces and tags the editor has already placed. It replays the result through a model of the editor before writing anything, and reports the VS Code settings that would break the demo. Profiles are `vscode-<language id>` for every language VS Code defines, from `vscode-c` and `vscode-python` to `vscode-vue` and `vscode-typescriptreact`; their rules are built into the executable, so compiling works without VS Code installed, and an installed VS Code adds the languages its extensions define. `plain` is for anything typed outside a code editor, a terminal, a browser field or a notes app, where indentation has to be typed and nothing closes a bracket for you. Another editor takes `--rules FILE` with a file shaped like VS Code's language-configuration.json. After the demo, `cuetap diff main.c typed.c` reports the first character that differs.

### Chinese

Chinese is typed the way a person types it: one press per pinyin letter, with the system's composition and candidate window, then one press that commits the word. Changing between Chinese and English is a step of its own, one press of any key or of the real Chinese/English key. `compile` splits the text into words, inserts the switches and lists the reading it chose for each word. No automatic reading is always right, so check that list and correct a word with `--pinyin`:

```sh
cuetap compile --profile vscode-python --pinyin 一行=yihang --output demo.json main.py
```

The text committed is always exactly your text, whatever the candidate window suggests.

To try it, download `html-demo-chinese.json` from [Releases](https://github.com/CheyYuAn/CueTap/releases), run `cuetap load html-demo-chinese.json` with CueTap running, and play it in an `.html` file.

### What it does not do

CueTap emits exactly what the configuration says. It does not read your document, predict the cursor or fix indentation. It types the 95 printable ASCII characters, Chinese through pinyin, full-width Chinese punctuation, Enter, Tab, Backspace and the left and right arrow keys. Other scripts and emoji are out of scope.

Indentation stays your editor's job and configurations count on it, so leave auto-indent on and spend a `backspace` action where a line moves back out one level. Turn off whatever types on your behalf: tag completion, bracket and quote completion, and Enter accepting a suggestion all insert characters the configuration is already sending. [editor-setup.md](Skills/cuetap/references/editor-setup.md) lists the settings. Test a new configuration in the editor you will present with.

Full format: [configuration.md](Skills/cuetap/references/configuration.md).

## Commands

`cuetap --help` lists everything, and every command takes `--json`.

Process control is `start`, `stop`, `quit`, `status`. Configurations are `config list|use|rename|export|remove`, plus `load` and `reload`. Building them is `compile`, `profiles` lists the languages it accepts, and checking a demo's output is `diff`. Shortcuts are `hotkey` and `advance`. Diagnostics are `doctor` and `validate`. Configurations and shortcuts change only while no demo is running.

## With an AI agent

[`Skills/cuetap/`](Skills/cuetap) is an Agent Skill in the Claude Code layout. Copy that folder from this repository to `~/.claude/skills/cuetap` (or your agent's skills directory), then hand the agent whatever you plan to type and it compiles, imports and selects the configuration for you. Starting the demo stays with you, at the keyboard, in front of the audience.

## Privacy

No network connections, and keystrokes are never logged. `~/Library/Logs/CueTap/runtime.log` records process events only.

## License

MIT. The bundled editor rule files are Microsoft's and the Vue team's, under their own MIT licenses, and the gear icon is from [Phosphor Icons](https://phosphoricons.com), also MIT; see [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

# Napkin Notes

**The idea and the name come from [Napkin Notes](https://github.com/gsdv/napkin-notes), the Mac app by [Gabriele Scotto di Vettimo](https://gsdv.me).** This is a separate version for Omarchy, written from scratch. On a Mac? Get his: it is the original, it is open source, and its paper is a joy to drag around.

Floating Markdown scratch notes for the Omarchy shell. Move the mouse into the bottom corner, type, and take the note with you. It never sends anything: Enter is always a new line.

![Napkin: a half-written message gets sent, then the same message is drafted on a napkin first](preview.gif)

More about it: [itai.is/projects/napkin](https://itai.is/projects/napkin)

## Using it

- **Open:** rest the mouse on the paper in the bottom corner of any monitor. The note pops up ready to type.
- **Focus:** the keyboard goes to the note while the mouse is on it, and back to your window when it leaves.
- **Floating:** a loose note sits above your windows on every workspace and moves to the monitor you are on.
- **More notes:** the plus button opens another napkin beside this one. Click a napkin to bring it to the front.
- **Color:** the round button opens white, yellow, pink, blue and green. New notes start in the last color you picked.
- **Pin:** click the 📌 at the top left to push it in and stick the napkin to the workspace you are on. It turns into a borderless window there, so it slides away and back with the workspace. It no longer follows you, moves when dragged or changes size, stays when empty, and comes back after a restart. Click the 📌 again to pull it out.
- **Close:** an empty note goes away when the mouse leaves. Esc tucks a written one back into the corner with its text; the corner brings back the last one tucked.
- **Move and resize:** drag the top strip to move it, any edge or corner to resize it. Double-click an edge to let it grow with the text again.
- **Buttons:** last 7 days, copy as Markdown, new note, throw away, paper color, tuck away.

## Formatting

Select text and the format buttons appear at the top left: bold, italic, strikethrough, code, link, heading, bullets and numbers. Or type Markdown and it turns into formatting as you go:

| Type | Get |
|---|---|
| `**bold**`, `_italic_`, `~~strike~~`, `` `code` `` | the style |
| `- ` or `* ` | a bullet |
| `1. ` | a numbered item |
| `# `, `## `, `### ` | a heading |
| `[text](https://example.com)` | a link; Ctrl+click opens it |

Enter continues a list, and Enter on an empty item ends it. Shortcuts: Ctrl+B, Ctrl+I, Ctrl+E (code), Ctrl+K (link), Ctrl+Shift+X (strikethrough), Ctrl+Shift+8 (bullets), Ctrl+Shift+7 (numbers).

The copy button copies Markdown. Ctrl+C copies the selection with its formatting, for apps that take rich text. Pasted text is read as Markdown. Lists have one level.

## Settings

Use the bottom right corner instead:

```bash
omarchy-shell agentitai.napkin corner right
```

To open it with a key, add a binding to `~/.config/hypr/bindings.lua`:

```lua
o.bind("ALT + SHIFT + N", "Napkin", "omarchy-shell agentitai.napkin toggle")
```

## Install

Needs Omarchy 4.5 or newer and the Noto Color Emoji font, which ships with Omarchy. `wl-copy`, which ships with Omarchy, does the copying.

```bash
omarchy plugin add https://github.com/Itaihand/omarchy-napkin --enable
```

## What it stores

Notes on screen live in memory, and only pinned ones are back after a restart. Every note, including thrown away ones, is also kept for 7 days (pinned ones for as long as they are pinned) in `~/.local/state/agentitai-napkin/history.json` so a crash loses nothing. The file is plain text in a folder only your user can read. Delete a single note for good from the history list. If that folder is a link, or belongs to someone else, nothing is written and notes stay in memory only. A damaged or oversized history file is kept beside it as `history.recovered.*`.

The plugin has no network access. It adds a few runtime Hyprland rules for its own surfaces and windows: no slide-in animation, and no border, shadow, rounding or title bar on pinned napkins. It changes no configuration files.

## Development

The paper is drawn by two shaders. After editing one, rebuild it:

```bash
qsb --glsl "100 es,120,150" --hlsl 50 --msl 12 -o shaders/paper.frag.qsb shaders/paper.frag
```

Tests: `node test/model.test.js`, `node test/markdown.test.js` and `sh test/history.test.sh`.

## Remove

```bash
omarchy plugin remove agentitai.napkin
rm -r ~/.local/state/agentitai-napkin
```

## Credits

Gabriele Scotto di Vettimo ([gsdv.me](https://gsdv.me), [@gabsdv](https://x.com/gabsdv)) thought of drafting on a paper napkin, away from the send button, and made [Napkin Notes](https://github.com/gsdv/napkin-notes) for the Mac. The corner it comes out of, the folded paper, the way it follows your hand and the crumple when you throw it away are all his ideas; [this demo](https://x.com/gabsdv/status/2137677495331962946) is where this version started.

This plugin contains none of his code. It is not made or endorsed by him, so please report its bugs here.

## License

MIT

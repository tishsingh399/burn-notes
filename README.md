<p align="center"><img src="assets/banner.jpg" alt="Burn notes: sticky notes for your desktop that burn away when you're done" width="100%"></p>

# Burn notes

**Write it. Do it. Watch it burn.**

Sticky notes that live on your Mac desktop. Each task is a note. When it's done, it goes up in flames, with sparks, smoke and a glowing edge, and lands in a gallery in case you want it back.

- **Always in view.** Notes stay above your app windows. Turn off **Above windows** in Settings › General to tuck them onto the wallpaper instead, and press ⌃⌥S to bring them forward.
- **In your notch.** A small ember and your note count sit beside the camera. Hover to open a tray of mini notes, type one and watch it drop onto the desktop, or pull a fresh sticky off the pad and put it wherever you let go.
- **Yours to style.** Eight papers, washi tape in six colours, stickers, a pen to doodle with, any size, see-through if you like.
- **A little alive.** Whip your cursor past a note and it flutters on its tape, then settles.
- **Nothing is really lost.** Burned notes keep in a gallery until you delete them for good.

## Mac app

A native SwiftUI menu bar app. Every note is its own little window, kept above your other windows so it stays in view.

### Build and run

Needs only the Xcode Command Line Tools (`xcode-select --install`), not full Xcode.

```bash
./build.sh
open "build/Burn Notes.app"
```

`build.sh` compiles `Sources/`, packages `build/Burn Notes.app`, signs it for this Mac, and runs a self-test. To keep it, drag the app into `/Applications`, then turn on **Open at login** in Settings › General so your notes come back after a restart.

### Use it

- The flame in the menu bar: **Show notes**, **New note**, **Burned notes**, **Settings…**, **Arrange notes**, Quit.
- Shortcuts that work from any app: **⌃⌥N** new note, **⌃⌥S** show notes, **⌃⌥B** burned notes.
- **Settings** has three tabs: **Burned** (the gallery, with search and *Bring it back*), **General** (default look, layouts, shortcuts, playful mode, the notch island, open at login) and **About**.
- Click a note to type. Drag it anywhere; it remembers where you left it.
- Hover a note for its controls: **Done** burns it, the calendar sets a due time, the bell picks a reminder.
- Reminders are scheduled with macOS, so they fire even when the app is closed.
- Notes are saved in `~/Library/Application Support/BurnNotes/notes.json`.
- With Reduce Motion on, a burned note fades out instead.


## What you can do

- **Notes live on the desktop.** Drag one by its paper to move it. Drag the corner to resize it.
- **Style each note.** Hover a note and click the palette to pick:
  - the paper colour
  - clear or washi tape (stripes, dots, grid or plain, in six tints)
  - a size, and how see-through it is
  - stickers: drag them, or right-click to resize, tilt or remove
  - **Draw on it** with a pen in five colours
- **Settings** (menu bar flame › Settings…, ⌘,) is also the dashboard. It shows:
  - counts for notes on the desk, overdue and burned
  - the default look for new notes, with a live preview
  - layouts: grid, stack or scatter
  - a "playful" switch, which makes notes tilt and bounce on hover
  - the notch island switch
- **Notch island.** On a Mac with a notch, a small ember and the note count sit either side of the camera.
  - Hover it and it opens: your notes show as mini stickies you can burn right there.
  - Type a new note and press Return, and it drops out of the notch onto the desktop.
  - Reminders slide out of the notch.
  - On a Mac without a notch, it floats at the top centre.
- **Burned notes** are kept in a gallery (⌘B), where you can restore them or delete them for good.

The notch island borrows ideas from [PixelPerch](https://github.com/Rover1218/PixelPerch) (MIT).

## Web version

`index.html` is the original single-file version. Double-click it to open it in a browser. Its reminders only fire while the tab is open.

## Claude

**Claude → your desktop.** `mcp/burn_notes_mcp.py` is a small MCP server (Python standard library only) with three tools: `list_notes`, `add_note` (with an optional due time) and `burn_note`. Ask Claude "put a note on my desktop to call the vet at 5" or "what's on my burn notes?", or have it burn a note when it finishes the work. Add it to Claude Code with:

```bash
claude mcp add --scope user burn-notes -- /usr/bin/python3 -I "$PWD/mcp/burn_notes_mcp.py"
```

**Your desktop → Claude.** Hover a note and press the sparkle to open a new Claude chat with that note as the prompt.

Under the hood both go through `burnnotes://` links, which anything (Shortcuts, Raycast, a script) can use too:

- `burnnotes://new?text=Buy%20milk&due=2026-12-12T09:00:00-08:00`
- `burnnotes://burn?id=<note id>`
- `burnnotes://show`

## Artwork

The app icon, logo and banner are drawn in code from the app's own views (`Sources/Brand.swift`, `Sources/Art.swift`). To redraw them:

```bash
./make-art.sh
```

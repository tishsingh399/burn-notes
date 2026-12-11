# Burn notes

Sticky notes that live on your Mac desktop. Each task is a note. Mark it done and it burns away.

## Mac app

A native SwiftUI menu bar app. Every note is its own little window on the desktop, sitting under your app windows like a real sticky on the wallpaper.

### Build and run

Needs only the Xcode Command Line Tools (`xcode-select --install`), not full Xcode.

```bash
./build.sh
open "build/Burn Notes.app"
```

`build.sh` compiles `Sources/`, packages `build/Burn Notes.app`, signs it for this Mac, and runs a self-test. To keep it, drag the app into `/Applications`, then add it under System Settings › General › Login Items so your notes come back after a restart.

### Use it

- The flame in the menu bar: **New note** (⌘N), **Keep notes above other windows**, Quit.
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

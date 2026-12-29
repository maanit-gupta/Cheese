# The Cheese guide

Everything Cheese does, tool by tool. The [README](../README.md) has the short version.

- [Capture](#capture) · [Copy](#copy) · [Share](#share) ([drop hub](#drop-anything-on-the-menu-bar-icon)) · [Control: windows and apps](#control-windows-and-apps) · [Draw on screen](#draw-on-screen) · [Convert](#convert-offline-pdf-document-and-image-tools) · [Caffeinate](#caffeinate)
- [The menu bar menu](#the-menu-bar-menu) · [Welcome and permissions](#welcome-and-permissions) · [Keyboard shortcuts](#keyboard-shortcuts) · [Settings](#settings) · [Troubleshooting](#troubleshooting) · [Uninstall](#uninstall)

## Capture

### Screenshots
- **Region** <kbd>⌃</kbd><kbd>⌥</kbd><kbd>4</kbd>, **full screen** <kbd>⌃</kbd><kbd>⌥</kbd><kbd>3</kbd> and **window** <kbd>⌃</kbd><kbd>⌥</kbd><kbd>5</kbd> (with its shadow).
- Copied straight to the clipboard at full Retina resolution, so nothing clutters your desktop. Prefer files? **Capture ▸ After Capture** (or **Settings → General → Screenshots**) switches every capture to **Save to Folder**, or **Copy and Save** for both. The folder is set just below it (Desktop by default). This covers region, window, full-screen and scrolling captures and draw-mode snapshots.
- **Also add to Photos** (Settings → General → Screenshots, or **Capture ▸ After Capture ▸ Add to Photos**): on top of copying or saving, captures go into a **Cheese** album in Photos, as lossless PNGs filed under Photos' **Screenshots**. Tick which kinds go: region, window and full screen; scrolling captures; draw-mode snapshots (OCR is text, so it never does). Cheese asks for Photos access when you turn it on. If access is refused or later taken away, captures are still copied or saved, the setting stays on, and the toast says **couldn't add to Photos** with **Open Settings**. **To see captures on your iPhone, turn on iCloud Photos on this Mac and your phone.** Delete the album and Cheese makes a new one. Right-click an image in Clipboard History or on the Shelf and choose **Add to Photos** to send just that one, whether or not the switch is on.
- **Hold <kbd>⇧</kbd> as you finish** to open the annotation editor: arrows, boxes, text, highlighter, blur, crop, and undo/redo. Save as PNG or copy.

### Scrolling capture
- <kbd>⌃</kbd><kbd>⌥</kbd><kbd>S</kbd>, then select the scrollable area. A bar appears under it: **scroll the page yourself**, at any speed, and every new part is stitched on. A small thumbnail shows the image growing, with its height in pixels.
- Scrolling back up is fine: Cheese ignores it until the page passes the furthest point again. Scroll so fast that the page jumps past what Cheese last saw, and the bar says *Lost the page — scroll back up a little*; scroll back and it carries on.
- Switch on **Auto-scroll** (remembered for next time) and Cheese scrolls for you; at the end of the page it waits for you instead of stopping.
- Sticky headers and footers are detected and kept once, not repeated.
- Click **Done**, press <kbd>↩</kbd> or <kbd>⌃</kbd><kbd>⌥</kbd><kbd>S</kbd> again to finish; **Cancel** or <kbd>Esc</kbd> throws it away. Images stop at 30,000 pixels tall. The result is copied and/or saved as set under **After Capture**, then a preview opens where you can also copy, save, annotate or OCR it.

### Screen recording
- <kbd>⌃</kbd><kbd>⌥</kbd><kbd>R</kbd> records a region you drag, <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⇧</kbd><kbd>R</kbd> the display under the pointer (also **Capture ▸ Record Region / Record Full Screen**).
- First, a bar under the area sets up the recording: **Microphone** (its ⌄ picks the device), **System Audio**, **Camera**, **Cursor highlight**, and **MP4** or **GIF** (GIFs have no sound). Click **Record** or press <kbd>↩</kbd>; <kbd>Esc</kbd> cancels. The bar remembers your choices. macOS asks for the camera and microphone the first time you switch them on.
- The **webcam** appears as a mirrored circle in the bottom-right corner of the area. It starts **Small**; drag it anywhere inside (Cheese remembers where) and right-click it for **Small**, **Medium** or **Large**.
- The **cursor highlight** is a soft circle around the pointer that ripples each time you click.
- After a **3-2-1** countdown, recording runs at 30 frames a second. A thin red outline marks the area, a small floating bar shows the time with **Pause / Resume**, **Restart**, **Discard** and **Stop**, and the timer (`● 0:42`) sits next to the menu bar icon: click it to stop, or press the shortcut again. Ink from **Draw on Screen** is recorded; the bar, the outline, toasts and menus never are.
- The recording is saved to your screenshot folder as `Cheese Recording 2026-11-08 at 14.05.09.mp4` (with your voice and system audio on separate mono tracks, so a video editor can mute either) or `.gif`, and a preview opens.
- **Full quality or Space Saver?** Cheese writes two versions of an MP4 while recording, and the preview shows both with their real sizes. **Full quality** is the full Retina size; **Space Saver** is at most 1920 px on its long edge, which makes small text slightly softer. The one you don't pick goes to the Trash. Close the preview, quit or start another recording without picking, and Full quality stays. You aren't asked when Space Saver wouldn't be smaller. If the Mac can't keep up with both, or the disk runs low, Cheese drops Space Saver, keeps recording Full quality and says so in the preview.
- After that, play it, **Trim** it, **Copy** it (paste the file into Slack, Mail or Finder), **Show in Finder**, **Export as GIF** or **Delete** it. **Shrink** saves a smaller copy beside a Full quality recording (it needs the Files tools switched on).
- **HEVC doesn't play everywhere.** MP4 recordings use HEVC (H.265) to stay small. Recent Macs, iPhones and most new devices play it; some older phones, PCs, browsers and video editors don't.
- **Settings → Recording** sets the GIF frame rate (10, 15 or 24 fps; default 15) and largest width (640, 960, 1280 px or full size; default 960), and the webcam size.
- Quitting Cheese while recording saves the recording first. If macOS stops the recording, Cheese saves what there is. If the screenshot folder can't be written to, the recording goes to Downloads, and a GIF that can't be made is saved as an MP4.

### Copy text from anything (OCR)
- <kbd>⌃</kbd><kbd>⌥</kbd><kbd>T</kbd>, then drag over any part of the screen: videos, images, locked PDFs or slides.
- Recognises **English and Hindi**. You choose whether to keep line breaks or join them into paragraphs.
- **QR codes and barcodes** are read too. Links get an *Open* button.

## Copy

### Clipboard history
- Remembers text, rich text (pastes back with formatting), images and files.
- <kbd>⌃</kbd><kbd>⌥</kbd><kbd>V</kbd> opens the history under the menu bar icon. Start typing to fuzzy-search.
- Search also matches **text inside copied images**, which Cheese reads in the background.
- <kbd>↩</kbd> pastes into the app you were using, <kbd>⌥</kbd><kbd>↩</kbd> pastes as plain text, and <kbd>⌘</kbd><kbd>1</kbd>…<kbd>9</kbd> pastes instantly.
- Pin favourites with <kbd>⌘</kbd><kbd>P</kbd>. Pinned items never expire. Keeps your last 200 items (adjustable).
- **Drag any item out** of the history (a row, or the image or file in the preview) and drop it into Messages, Slack, Discord, a browser chat, Mail or Finder. The history fades while you're over another window so you can see where it lands, and closes after the drop. Images go as both a PNG file and image data, so web chats and native apps both take them.
- **Edit text in place**: click the ✏️ in the bottom-right corner of a text preview, or press <kbd>⌘</kbd><kbd>E</kbd>. <kbd>⌘</kbd><kbd>↩</kbd> saves and pastes, <kbd>Esc</kbd> saves and goes back to the list, and the drag handle saves and drags the edited text straight into a chat. The edit replaces the item (and the clipboard) instead of adding a copy; edited rich text becomes plain text.
- Skips anything a password manager marks as concealed or transient.

### Paste several items at once
- **Select a run** with <kbd>⇧</kbd><kbd>↑</kbd> / <kbd>⇧</kbd><kbd>↓</kbd> (moving back toward where you started shrinks it) or <kbd>⇧</kbd>-click. **Pick items one by one** with <kbd>⌘</kbd>-click. <kbd>⌘</kbd><kbd>A</kbd> selects everything your search shows. The footer then reads *3 selected* with the keys below.
- <kbd>↩</kbd> **pastes them all with one <kbd>⌘</kbd><kbd>V</kbd>**, in the order you picked them. All-text selections become one text, separated by blank lines. Screenshots, images and files go on the clipboard together (each image as both a PNG file and image data), so a batch of screenshots drops into Slack, Discord, Finder, Notes or a browser chat in one go.
- <kbd>⌥</kbd><kbd>↩</kbd> pastes them **one by one**, a moment apart, for apps that only take one image per paste.
- <kbd>⌘</kbd><kbd>C</kbd> puts the whole batch on the clipboard without pasting.
- Right-click any selected item for **Paste Selected Items**, **Paste One by One**, **Copy Selected Items**, **Pin or Unpin Selected** and **Delete Selected**.
- A plain <kbd>↑</kbd> / <kbd>↓</kbd> or click goes back to a single selection.

### Terminal Trace
- <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⇧</kbd><kbd>T</kbd> (or **Tools ▸ Terminal Trace ▸ Choose…**) opens a list of what you can copy from your terminal or AI coding session, newest first, with a preview. Press it again, or <kbd>Esc</kbd>, to close it.
- <kbd>↑</kbd> <kbd>↓</kbd> move, <kbd>↩</kbd> copies the selected item and closes, <kbd>⌘</kbd><kbd>1</kbd>…<kbd>9</kbd> copy that row directly. Type to search, or filter by **All**, **Commands**, **Code**, **Errors** and **Replies**.
- You get the **exact text**: no Markdown around it, no box characters, no line breaks added by the window's width. Cheese only copies; it never pastes or runs anything.
- **AI sessions.** For **Claude Code**, **Codex** and the **Antigravity CLI**, the list comes from the session files those tools keep on your Mac: the commands the agent ran or suggested, code blocks from its replies, failed results, and the replies themselves. Code the agent wrote straight into files isn't listed. Cheese opens these files **only when you open the list**, never changes them, and looks at the last 4 MB of a long session. The formats aren't documented by their makers, so an update to one of those tools can break this until Cheese catches up.
- **Which session?** In macOS Terminal, the one running in the front tab. In an editor's terminal, the newest one used in the last 15 minutes. With no terminal open, the newest of all. Otherwise the list starts on **This terminal**. The menu at the top switches between the 15 newest sessions and This terminal. Two sessions of the same tool in the same folder can't be told apart, so the newest is used.
- **This terminal** reads the terminal's own text and offers the **last command**, the **last response**, its **errors** and **everything**. An AI tool's input box and the footer under it are left out of the last response. Wrapped lines are joined in Terminal and iTerm2, which tell their width; elsewhere they stay as shown.
- It reads the terminal you were just in, or, if you weren't in one, the first open one of: Terminal, iTerm2, Ghostty, Warp, Alacritty, kitty, WezTerm, Hyper, VS Code (and Insiders), Cursor, Windsurf, Antigravity, Zed.
- **Tools ▸ Terminal Trace ▸ Last Response / Everything** skip the list and copy straight away, as a Markdown block for a chat, an issue or an AI assistant: a `### Terminal Trace (App — time)` heading and the text in a code block. *Last Response* is the last command and what it printed. Longer than 120 lines, it keeps the newest (and says how many were left out); when it's long, lines that look like errors (`error:`, `Traceback`, `FAILED`, `npm ERR!`, `fatal:`, `panic:`, exit codes…) are repeated in an **Errors** block. *Everything* is the whole terminal, uncut. Both are also in the command palette.
- Terminal and iTerm2 are read over AppleScript, so macOS asks once to let Cheese control them (**Automation**). Other terminals are read through **Accessibility**. Editors based on VS Code may need a line in their settings first; Cheese shows it with a **Copy Line** button, and never edits the settings itself.
- What you copy also lands in your clipboard history. **Commands and output can contain keys or tokens**, and Cheese doesn't hide them.

### Show clipboard as QR
- Pick **Show Clipboard as QR** from the menu or the command palette. A QR code appears in the middle of the screen, under a pill showing what's being shared.
- Short text and links go straight into the code. Anything bigger (long text, images, rich text, files, folders) is served from a **local Wi-Fi link**: the panel shows the link with **Copy Link**, a live countdown, and **Stop**. Links expire after 10 minutes. Your phone must be on the same Wi-Fi.
- Scanning the link opens the same clean page as Cheese Share (see below): the file with **Download File**, a picture with its preview, several files or a folder as **Download All (.zip)**, or long text with **Copy Text**. When the link stops, the page says so.
- The first time Cheese shares over Wi-Fi, **the macOS firewall may ask** whether Cheese can accept incoming connections (only if the firewall is on). Allow it, or the phone can't reach the link.

## Share

### Shelf
- <kbd>⌃</kbd><kbd>⌥</kbd><kbd>F</kbd> shows a floating shelf near the pointer. Drag it anywhere; it remembers the spot.
- Drop files, folders, images, text and links on it to park them while you find where they go. Or drop them on the menu bar icon and pick **Add to Shelf** in the drop hub.
- Rather not drag? Click **+** (or **Upload Files…** on an empty shelf, or press <kbd>⌘</kbd><kbd>O</kbd>) to pick files and folders, or press <kbd>⌘</kbd><kbd>V</kbd> to add what's on the clipboard.
- Files stay where they are: the shelf keeps a reference that survives renames and moves. Dropped images and text are kept in `~/Library/Application Support/Cheese/Shelf/`.
- Drag an item (or the stack handle, for everything) somewhere and it leaves the shelf. Dragging follows Finder's rules: same disk moves, another disk copies, <kbd>⌥</kbd> forces a copy. The shelf hides once it's empty.
- The toolbar has **Send…** (Cheese Share), **Files** tools for the shelf's files, **Zip** (to Downloads), **Copy Paths**, **Quick Look** (or <kbd>Space</kbd>) and **Clear**. Missing originals show greyed out.
- The shelf survives restarts. There's one shelf.

### Drop anything on the menu bar icon
- Drag files, a picture from a browser, a link or a text selection onto the 🧀. The icon lights up, and a small **drop hub** opens under it when you let go.
- At the top, a pill says what you dropped (`Report.pdf · 1.8 MB`, `4 items dropped`). Below it are two big buttons: **Share Link / QR** puts it in Cheese Share and shows the link, and **Add to Shelf** parks it on the shelf.
- For files, the **Files** tools that fit them follow, under **PDF**, **CONVERT** and **IMAGES**. Click one to open its options with the files already in.
- With Cheese Share switched off, Share Link / QR uses Show Clipboard as QR's 10-minute links instead.

### Cheese Share
- **Share…** in the menu (or the palette, the drop hub's **Share Link / QR**, the shelf's **Send…**, **Cheese Share** in any app's Share menu, or the URL `cheese://share` from Shortcuts or a script) opens the Share panel.
- **Ready to Share:** the strip at the top holds what you're sharing, like `2 items · 4.2 MB`. Drop files anywhere on the panel, click **+** to choose some, or click **Share Clipboard**. **Clear** empties it.
- **The link and QR code:** scan it with a phone, or **Copy Link** and paste it into any browser on the same Wi-Fi. No app needed. The page shows who it's connected to and what you're sharing: files with **Download File** or **Download All (.zip)**, picture previews, and text or links with **Copy Text** and **Open Link ↗**. From the same page the phone can **send photos, files and text back** with a live progress bar; received text lands on the Mac's clipboard. It follows the phone's light or dark mode, and when the link stops it says *Expired — Reopen Share on your Mac*. **Stop** ends the link at once.
- **LocalSend:** devices running the free [LocalSend](https://localsend.org) app (Android, iPhone, Windows, Linux, Mac) on the same network show up under **Nearby devices**. Click one to send what's ready, drop files straight on it, or use its **…** menu for **Send Files…** and **Send Clipboard**. A thin bar shows progress. They can send to Cheese too: you're asked first, with **Always Accept from This Device** for your own devices (manage them in **Settings → Share**).
- Received files go to **Downloads** (configurable) and a notification offers **Show in Finder**. They're also listed in a green **Received** strip in the panel (`IMG_2041.HEIC · 2.4 MB`, or `3 files · 8 MB`): **Show** reveals them in Finder, and **⋯** opens any one of them or clears the list. The list stays after sharing stops. Received text and links land on the clipboard, and in clipboard history.
- **Nothing listens until you open the Share panel.** Cheese Share stops 10 minutes after you close it; **Share** shows next to the menu bar icon meanwhile (click it to reopen the panel). Turning the Share module off stops it at once.
- LocalSend transfers are **encrypted** with a certificate Cheese makes for your Mac and keeps in the Keychain (its fingerprint is in **Settings → Share**). The browser page uses plain HTTP, because phone browsers refuse self-signed certificates, so use it on networks you trust. Its address holds a random 128-bit token, and it stops working when Share stops. Details: [LOCALSEND.md](LOCALSEND.md).
- The first time, macOS asks to let Cheese find devices on your **Local Network**. If you said no, turn Cheese on in **System Settings → Privacy & Security → Local Network**. If the macOS firewall is on, allow incoming connections for Cheese too.

## Control: windows and apps

### Window snapping
- <kbd>⌃</kbd><kbd>⌥</kbd><kbd>←</kbd> / <kbd>→</kbd> snaps to the left or right half, <kbd>↑</kbd> maximizes and <kbd>↓</kbd> snaps to the bottom half.
- Press <kbd>→</kbd> again on the right half to jump to the next display, Windows-style.
- <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌫</kbd> puts the window back where it was.
- **Drag to snap:** drag a window by its title bar to the left or right edge of the screen for a half, the top edge to maximize, the bottom edge for the bottom half, or a corner for a quarter. A see-through preview shows where it'll go and follows you between zones; let go to snap. An edge that continues onto another display isn't a snap edge, so windows still move between displays. Selecting text, dragging sliders or drawing never snaps anything. **Settings → Windows** turns it off.

### Fill to Screen (Stage Manager aware)
- <kbd>⌃</kbd><kbd>⌥</kbd><kbd>M</kbd> resizes **every window of every open app** to fill its display **edge to edge**. Windows are resized, never put into native full screen, so they stay on your desktop and in Stage Manager: click any tile and its window comes up filling the screen, with no gap down the side where the strip sits (the strip tucks away and comes back when you move to that edge).
- The menu bar and the Dock are respected, measured fresh each time, so hiding, resizing or moving the Dock never leaves a gap or slides windows under it.
- <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⇧</kbd><kbd>M</kbd> does the same for just the window you're in (<kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌫</kbd> puts it back).
- **Restore All Windows** (in **Windows ▸** and the palette) puts every window back where it was before the fill, even if you filled twice.
- Rather keep Stage Manager's strip in view? **Settings → Windows → Leave room for Stage Manager** reserves space for it while the strip is showing (196 pt on the left, or the right when the Dock is on the left; adjustable from 140 to 260 pt). With Stage Manager off, or its strip set to hide, windows always fill the whole visible screen.
- Panels, dialogs, minimized windows and windows already in full screen are left alone, and so are apps on other Spaces.

### App hotkeys
- **Settings → App Hotkeys** gives any app a <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd> + letter shortcut that opens it, or brings it to the front if it's running.
- Add an app and Cheese **suggests a free, memorable key** (Figma → <kbd>F</kbd>, Microsoft Word → <kbd>W</kbd>), skipping keys that Cheese, macOS or popular utilities already use. Accept it, ask for another, or record your own.

### Auto-Kill
- <kbd>⌃</kbd><kbd>⌥</kbd><kbd>Q</kbd> opens a list of every open app with one big **Kill All** button on top: click it or press <kbd>↩</kbd> and they all quit, as if you'd pressed <kbd>⌘</kbd><kbd>Q</kbd> in each. Apps with unsaved work still ask before quitting.
- Click the **lock** next to an app to protect it: Kill All leaves it open, today and every time after. Cheese and Finder are always left alone. **Keep [app]** leaves the app you were in open too, and **×** quits a single app.
- Hold <kbd>⌥</kbd> and the button turns red: **Force Kill All** gives apps 3 seconds to quit, then force-quits the rest. Unsaved changes in those are lost.
- <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⇧</kbd><kbd>Q</kbd> sweeps straight away, without the list (shields still apply). The palette also has **Kill Background Apps (Keep Frontmost)** and **Force Kill All Open Apps**.
- **Settings → Auto-Kill** lists the protected apps, and can make every sweep force-quit apps still open after 3 seconds.

### Hush: no notifications while you share
- Hush lives in **Tools ▸ Hush** in the Cheese menu.
- **Automatically while sharing** (on by default): notifications stay off the screen whenever it's shared: Zoom, Microsoft Teams, Webex, Slack, Discord or FaceTime sharing your screen, Google Meet or any site sharing from Chrome, Edge, Brave, Arc, Firefox and friends, a mirrored display or AirPlay, someone viewing your Mac through Screen Sharing, and Cheese's own screen recordings. Notifications come back **30 seconds after sharing ends**, so a quick stop and restart doesn't let one through. Spotting meeting apps needs **Screen Recording**.
- **By hand:** For 30 Minutes, 1 Hour, 2 Hours, Until… (a time) or Indefinitely, with the time left next to the menu bar icon (`Hush 42m`, `Hush ∞`). **Turn Off** brings notifications back, and also sits out the share that's on. You can give "Hush: Indefinitely" a shortcut in **Settings → Shortcuts**; pressed again, it turns Hush off.
- **Setting it up (once).** macOS doesn't let apps switch Focus themselves, so Hush runs two shortcuts you make in the Shortcuts app:
  1. **Cheese Hush On**: a **Set Focus** action set to *Turn Do Not Disturb On*. Optionally put **Get Current Focus** before it and **Stop and Output** (Current Focus) after it, so a Focus you'd already turned on is left on afterwards.
  2. **Cheese Hush Off**: **Set Focus** set to *Turn Do Not Disturb Off*.

  **Settings → Hush** has these steps with **Open Shortcuts** and **Test**. If Do Not Disturb shares across your devices, your iPhone is hushed too.
- Quitting Cheese, or switching Hush off, turns Focus back off; if Cheese ever crashes while hushed, it turns Focus off the next time it starts. Hush never shows a toast while it's hushing for a share, since it would be on the shared screen.
- **If a shortcut is missing or fails**, Cheese waits until you've stopped sharing for 30 seconds and then says so, with **Set Up…**: *Hush couldn't hold back notifications* (at most once each time Cheese runs), or *Couldn't turn notifications back on*, in which case Do Not Disturb is still on. Cheese keeps trying to turn it off, also after a restart; you can turn it off yourself in Control Center.

### Sweep: clean the screen
- **Tools ▸ Mode ▸ Sweep** (or "Sweep" in the command palette) locks the keyboard and trackpad so you can wipe the screen and keys.
- A capsule at the top of the screen counts down 3, 2, 1, then shows the time left. Until then every key press, click, movement, scroll and swipe is ignored, including brightness, volume and Mission Control keys. The display stays on.
- It lasts 30 seconds; **Settings → Sweep** offers 15, 30, 60, 90 or 120 seconds. A chime plays when the keyboard and trackpad work again.
- To stop early, **hold <kbd>Esc</kbd> for three seconds** (a quick brush of the key doesn't count). The power button and Touch ID can't be locked by any app. If Cheese were to quit, input would come back at once.
- Needs **Accessibility**.

### Command palette
- <kbd>⌃</kbd><kbd>⌥</kbd><kbd>↩</kbd> opens a Spotlight-style search over every Cheese action: captures, snapping, QR, Caffeinate, Files tools, history and each Settings tab. It opens while you're drawing too: it sits above the canvas, and when it closes you're straight back to drawing. (Draw mode's own tools stay out of it.)
- Each row shows the action's shortcut, so you learn them as you go. Recently used actions come first.

## Draw on screen
- **Tap** <kbd>⌃</kbd><kbd>⌥</kbd><kbd>D</kbd> to put a transparent canvas over every display, including full-screen apps. **Hold** it for quick ink: draw while it's held, and when you let go the ink stays and your clicks go back to the apps underneath. Handy for circling something during a call.
- Ink is smooth and keeps up with fast strokes: it thins as you speed up, thickens with pressure on a Force Touch trackpad or tablet, and tapers at the ends. The cursor becomes the brush.
- **Magic pen:** draw a rough rectangle, circle, triangle, line or arrow and **hold still for a moment** before letting go. It snaps into a clean shape. Handwriting stays as you wrote it.
- **Scratch out** ink with a quick zig-zag over it.
- Everything works with the mouse alone, or with one letter per tool:

| Do this | To |
|---|---|
| Hold the **right button** (or two-finger click) | Open the radial menu: magic pen, highlighter, eraser, text, stamps, sticky note, zoom and laser, with colors around the edge. Release over one, or just **flick** toward it |
| Hold <kbd>⇧</kbd> while drawing | Draw a straight line (snaps to 15°) |
| Hold <kbd>⌘</kbd> while drawing | Erase whatever you touch |
| Hold <kbd>⌥</kbd> while drawing | Highlight |
| Scroll | Change the brush size |
| <kbd>⇧</kbd> + scroll | Change the color |
| Pinch (trackpad) | Zoom lens around the cursor |
| Double-click empty space | Type text there |
| <kbd>⌘</kbd><kbd>Z</kbd> / <kbd>⌘</kbd><kbd>⇧</kbd><kbd>Z</kbd> | Undo / redo |
| <kbd>P</kbd> <kbd>H</kbd> <kbd>E</kbd> | Magic pen, highlighter, eraser |
| <kbd>I</kbd> <kbd>A</kbd> <kbd>R</kbd> <kbd>O</kbd> <kbd>T</kbd> | Line, arrow, rectangle, ellipse, text |
| <kbd>V</kbd> / <kbd>M</kbd> | Select and move / click through to the apps underneath |
| <kbd>N</kbd> <kbd>L</kbd> <kbd>S</kbd> <kbd>Z</kbd> <kbd>B</kbd> | Sticky note, laser, spotlight, zoom, board |
| <kbd>1</kbd>–<kbd>9</kbd>, <kbd>[</kbd> <kbd>]</kbd> | Color, thinner / thicker |
| <kbd>Esc</kbd> | Step back: close a popover, finish a text box, deselect, then hide the canvas. Drawings come back next time, until you **Clear All** or quit |

- **Stamps:** ✓, ✗, ⭐, ❓ and numbered steps (①②③…, counting up with each click).
- **Disappearing ink** (under ⋯ on the tool rail): strokes fade 3 seconds after you lift the pen, which is great while presenting. **Neon** (in the color and stroke popover, with the pen) gives ink a glow.
- Presenting? **Laser pointer**, **spotlight** and **zoom** (scroll to resize or magnify), plus a whiteboard or blackboard behind your drawings.
- The tool rail stays on the left edge, where you can drag it by its grip. Every tool works on the first click, and each button shows its letter. The colored dot opens **color and stroke**; **⋯** holds sticky notes, stamps, laser, spotlight, zoom, boards, disappearing ink and snapshot. **✓** is Done.
- **Pass-through** (<kbd>M</kbd>) lets you click and type in the apps underneath while drawings stay visible. Click any tool on the rail, or press <kbd>⌃</kbd><kbd>⌥</kbd><kbd>D</kbd>, to draw again.
- **Snapshot** (<kbd>⌘</kbd><kbd>⇧</kbd><kbd>S</kbd>) copies the screen with your drawings; Shift-click it to annotate instead.
- Would you rather keep letters for the apps underneath? Turn off **Settings → General → Single-letter tool keys**.

## Convert: offline PDF, document and image tools
Like iLovePDF, but **entirely offline**: no file leaves your Mac and nothing touches the network. Results are saved **next to the original** (`Report.pdf` → `Report (compressed).pdf`) and nothing is ever overwritten.

Three ways in, all listing only the tools that fit your files:
- **Right-click in Finder → Cheese ▸**. Turn it on once in **Settings → Files → Open Extension Settings…** (it lists Cheese among the Finder extensions in System Settings → General → Login Items & Extensions).
- **Drop files on the menu bar icon.** The drop hub lists the matching tools under PDF, Convert and Images.
- **The command palette:** type "Files:". If Finder is in front, Cheese uses its selection (macOS asks once to let Cheese read it); otherwise it asks you to choose files.

Pick a tool and a small panel shows the files (drag to reorder where order matters), the options, and **Run**. Options are remembered per tool. While jobs run, progress shows next to the icon (`3/10`, or `42%` for a single video) and the menu gets a **Cancel** item; a notification with **Show in Finder** arrives when they're done.

| | Tools |
|---|---|
| **Merge** | **Merge Files** (see below) |
| **PDF** | Split by ranges (`1-3, 5, 8-`), every N pages or each page · **Page editor** to reorder, rotate, delete and extract pages · **Compress to a target size** · Watermark (text or image) · Page numbers |
| **To PDF** | Images (fit, A4 or Letter; HEIC included) · Word · Excel / CSV · PowerPoint · HTML, Markdown and text |
| **From PDF** | Images (PNG or JPEG at 72/150/300 DPI) · Word (.docx) · Excel (.xlsx) |
| **Images** | Convert format (PNG, JPEG, HEIC, TIFF, GIF, BMP, and WebP where macOS can write it) · Resize · Compress (strips location data by default) · Remove background |
| **Text** | Markdown or HTML → Word |
| **Video** | Shrink Video (see below) |

**Merge Files** takes **any mix** of PDFs, images (PNG, JPEG, HEIC, TIFF, WebP, GIF…), Word, Excel, PowerPoint, HTML, Markdown and text, two or more, and makes **one PDF** (the default) or **one Word document**. Select them in Finder and choose **Cheese ▸ Merge Files**, drop them on the menu bar icon, or pick **Files ▸ Merge Files**. The panel lists them with a thumbnail, type and page count: drag to reorder, **+** or drop to add more, × to remove, or **Sort** by name or date modified. The result is `Merged (4 files).pdf` (or `.docx`) next to the first file.
- **PDF:** PDF and Office pages keep their sizes. An image goes on a page the size of the one before it (A4 or Letter if it comes first), turned landscape when the image is wide, inside a half-inch margin, centered and never enlarged. Options: a **bookmark per file** (on), **page numbers**, and a **divider page** with the file's name before each file.
- **Word:** PDFs come in as editable text (as in PDF → Word), images as pictures, each Excel sheet as a heading and a table, PowerPoint slides as pictures, and Word documents as real content: their text, lists, tables and pictures, with the first file's headers, footers and page setup. Dividers are a page break and a heading with the file's name; page numbers go in the footer.
- If a file can't be read, the merge stops and says which one and why ("Couldn't read Budget.pdf: the file is password-protected").

**Shrink Video** makes a smaller copy of an **MP4 or MOV**, such as an old screen recording: `Name (compressed).mp4` next to the original, which stays as it is. There's nothing to set. The copy is HEVC at the Space Saver settings: at most 1920 px on its long edge and 30 frames a second (never enlarged or sped up), with each sound track in mono, so it suits speech better than music. Rotation, colors and HDR are kept; subtitles, the capture date and the location aren't. If the copy wouldn't be smaller, it's thrown away and Cheese says so. Copy-protected videos can't be shrunk. **HEVC doesn't play on every device**, so keep the original if you'll send it to older ones.

Watermarks and page numbers keep your PDF's text selectable. Compression only re-renders image-heavy pages; text pages stay sharp.

**Known limits.** Office rendering is built in and approximate:
- **Word:** page breaks may land differently from Word on long documents; complex floating layouts, SmartArt and charts can be simplified.
- **Excel:** values only, as plain tables, with no cell colors, fonts or charts. Each sheet starts on a new page.
- **PowerPoint:** the roughest of the three. Animations, some shapes, SmartArt and embedded media aren't rendered.
- **PDF → Word / Excel:** layout is approximate. PDF → Word handles two-column papers, keeps ligatures (fi, fl, ff) and hyphenated words whole, keeps superscripts and subscripts, turns ruled rows into tables, and leaves out running heads and page numbers. **Display equations and line drawings come over as pictures, so they aren't editable**; inline math stays text. Text drawn in a font with no text mapping is read with on-device OCR, and so are scans. Pages with more than two columns may need cleanup, complex or merged-cell tables won't be perfect, and text inside images isn't converted unless the whole page is a scan.
- **Merge Files:** with page numbers on, links inside merged PDFs aren't kept (bookmarks are). In Word output, later files' footnotes, comments, charts and SmartArt are left out, and a style with the same name as one in the first file takes the first file's look.

If **Microsoft Office or LibreOffice** is installed, **Settings → Files** offers to use it for Office → PDF instead (off by default). macOS asks once per app to let Cheese control it, and the app may open while it works. If it fails, Cheese falls back to its built-in renderer and says so.

## Caffeinate
- **Caffeinate ▸ For 30 Minutes / For 1 Hour / For 2 Hours / Until… / Indefinitely** keeps your Mac and display from going to sleep. Pick another length while it's on to change it; **Turn Off** ends it early. The active length is checked in the menu.
- **Keep Awake With Lid Closed** (on by default) makes the same session survive closing a MacBook's lid, on battery too. Untick it and closing the lid sleeps the Mac as usual, while Caffeinate still stops idle sleep with the lid open.
- The time left shows next to the menu bar icon: `1h 12m`, `42m`, `∞`, or `Lid 42m` / `Lid ∞` while a closed lid is covered.
- **When the time runs out with the lid shut, the Mac goes to sleep** (unless it's closed on an external display, where it would stay awake anyway).
- **On battery, Caffeinate stops at 10 %** so a closed laptop doesn't run flat; change it (or turn it off) in **Settings → Caffeinate**. It won't start below that either.
- A closed MacBook still gets warm while awake; don't leave it running in a bag.

### The lid-closed helper (one password, once)
Keeping a Mac awake with the lid closed needs administrator rights (`pmset -a disablesleep 1`). The first session that needs it asks for your password **once** to install a small helper: a shell script that launchd runs as root, in `/Library/PrivilegedHelperTools` with its job in `/Library/LaunchDaemons`. macOS shows **Background Items Added** and lists it under **System Settings → General → Login Items & Extensions** for Cheese. After that, no session asks again.

The helper only switches lid-close sleep off while Cheese asks, and always switches it back on: when you turn Caffeinate off, when the time runs out or the battery hits the floor, when Cheese quits or crashes, and at startup if the Mac restarted mid-session. It does nothing while idle; launchd only starts it when Cheese changes its request. **Settings → Caffeinate** shows its status, and **Remove…** uninstalls it.

## Updates
Cheese keeps itself up to date from its GitHub releases. It checks when it starts and every 12 hours (the request carries nothing about you or your Mac); a new version shows a short note with **Update…**, and the menu's **Check for Updates…** becomes **Update Available (2.5)…**. **Update & Relaunch** downloads it, checks its SHA-256 and that it's signed by the same developer, replaces Cheese where it is and reopens it; **Skip This Version** stops the reminders until the next one. The next launch confirms **Updated to Cheese 2.5**. Turn the automatic check off, see your version or **Check Now** in **Settings → General → Updates**. Cheese has to be somewhere your account can change (Applications on an admin account, or `~/Applications`); otherwise it says so and offers the download page. Details are in [INSTALL.md](INSTALL.md#updating).

## Turning tools off
Don't need a tool? Switch it off in **Settings → General → Modules** (or in the welcome screen's tool picker). A module that's off has no shortcuts, runs nothing in the background and disappears from the menu and the palette.

## The menu bar menu

Click the 🧀 in the menu bar for every tool, so shortcuts are optional:

```
 Clipboard History                ⌃⌥V
 Capture                            ▸   Region · Window · Screen · OCR · Scrolling
                                        Record Region ⌃⌥R · Record Full Screen ⌃⌥⇧R · Stop Recording (while recording)
                                        After Capture ▸ Copy to Clipboard · Save to Folder · Copy and Save · Add to Photos
 Draw on Screen                   ⌃⌥D
 Files                              ▸   every Files tool
 Share…
 Shelf                            ⌃⌥F
 Windows                            ▸   Fill All to Screen ⌃⌥M · Fill Current Window ⌃⌥⇧M · Restore All Windows
                                        Left Half · Right Half · Maximize · Bottom Half · Restore Previous Size
 Tools                              ▸   Auto-Kill Apps… · Kill All Open Apps Now · Show Clipboard as QR
                                        Terminal Trace ▸ (Choose… ⌃⌥⇧T · Last Response · Everything)
                                        Hush ▸ (status · Hush Automatically While Sharing · For 30 Minutes · For 1 Hour · For 2 Hours · Until… · Indefinitely · Hush Settings…)
                                        Mode ▸ Sweep
 Caffeinate                         ▸   For 30 Minutes · For 1 Hour · For 2 Hours · Until… · Indefinitely
                                        Keep Awake With Lid Closed ✓ · Turn Off
 ───────────────────────────────────
 Clear History                          (hold ⌥ for Clear All…)
 ───────────────────────────────────
 Cheese 2.5
 Check for Updates…                     (Update Available (2.6)… once there is one)
 Edit Menu…
 Settings…                         ⌘,
 Quit Cheese                       ⌘Q
```

Tools you've turned off disappear, and a submenu left with one item becomes a plain item (except **Mode**, which stays a submenu). The shortcuts shown are your current ones. A recording's timer (`● 0:42`, click it to stop), Caffeinate's countdown (`42m`, or `Lid 42m` with the lid covered), a manual Hush (`Hush 42m`), Files progress (`3/10`, or `42%` for a video) and **Share** (while Cheese Share is listening) show next to the icon, separated by `·`.

### Customizing the menu

**Settings → Menu** (or **Edit Menu…** near the bottom of the menu) arranges the menu your way:
- **Drag** an item up or down to move it, at the top level or inside its submenu (Capture, Files, Windows, Tools, Caffeinate…). In **Files**, the PDF, Convert and Images sections move as a whole, and tools move within their section. Items stay in their own menu. Prefer the keyboard? Select a row and press <kbd>⌥</kbd><kbd>⌘</kbd><kbd>↑</kbd> / <kbd>⌥</kbd><kbd>⌘</kbd><kbd>↓</kbd>, or use **Move Up** and **Move Down**; VoiceOver reads each row and announces moves.
- **Untick** an item to hide it, or a whole submenu. **Hidden items keep their keyboard shortcuts** and stay in the command palette. To switch a feature off completely, use **General → Modules**; a tool that's off is greyed out here with **Module off**.
- **Presets:** **Full** (everything, in Cheese's order) and **Minimal** (Clipboard History, Capture, Share and Shelf). Changing anything makes it **Custom**. **Reset to Default** goes back to Full.
- **Always at the bottom:** Clear History (with Clear All… under <kbd>⌥</kbd>), Check for Updates and Edit Menu… can be hidden; the version, Settings… and Quit always show.
- Changes apply at once; **Show Menu** opens the menu to check. Items added in a later update appear in their usual place, marked **New** the next time you open this tab.
- This arranges the menu bar menu only; the command palette, Finder's Cheese ▸ menu and the drop hub stay as they are.

**Tools ▸ Hush** shows what it's doing now, **Hush Automatically While Sharing**, For 30 Minutes · For 1 Hour · For 2 Hours · Until… · Indefinitely, **Turn Off** (while hushed) and **Hush Settings…**.

## Welcome and permissions

The first time Cheese runs it shows a short welcome: what Cheese is, a **tool picker** (switch off anything you won't use), and then **only the permissions the tools you kept need**, each with a **Grant** button and live status. Everything is skippable, and **Settings → General → Show Welcome…** brings it back.

| Permission | Needed for |
|---|---|
| **Screen Recording** | Screenshots, OCR, scrolling capture, screen recordings, draw-mode snapshots and zoom, Hush spotting meeting apps |
| **Accessibility** | Pasting from history, window snapping (keys and dragging) and Fill to Screen, auto-scrolling, Terminal Trace in terminals other than Terminal and iTerm2, Sweep |
| **Camera** · **Microphone** (optional) | The webcam and your voice in screen recordings, asked the first time you switch them on |
| **Notifications** | Finished Files jobs, files received by Cheese Share |
| **Local Network** | Cheese Share finding LocalSend devices |
| **Finder extension** | The Cheese ▸ submenu in Finder |

Files tools also ask once for **Automation → Finder**, only when you run one from the palette with Finder in front. Terminal Trace asks once for **Automation → Terminal** (or **iTerm2**) the first time it reads one. **Caffeinate** asks for your administrator password once, the first time a session covers a closed lid.

## Keyboard shortcuts

| Action | Default |
|---|---|
| Open clipboard history | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>V</kbd> |
| Capture region | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>4</kbd> |
| Capture full screen | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>3</kbd> |
| Capture window | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>5</kbd> |
| Copy text from region (OCR) | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>T</kbd> |
| Terminal Trace: choose a command, error or reply to copy | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⇧</kbd><kbd>T</kbd> |
| Scrolling capture | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>S</kbd> |
| Record a region (again to stop) | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>R</kbd> |
| Record the full screen (again to stop) | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⇧</kbd><kbd>R</kbd> |
| Snap left / right half | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>←</kbd> / <kbd>→</kbd> |
| Maximize | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>↑</kbd> |
| Snap bottom half | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>↓</kbd> |
| Restore window | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌫</kbd> |
| Fill all windows to the screen | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>M</kbd> |
| Fill the current window to the screen | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⇧</kbd><kbd>M</kbd> |
| Draw on screen (tap to toggle, hold for quick ink) | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>D</kbd> |
| Command palette | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>↩</kbd> |
| Show / hide the shelf | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>F</kbd> |
| Auto-Kill: open the app list | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>Q</kbd> |
| Auto-Kill: quit all open apps now | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⇧</kbd><kbd>Q</kbd> |
| Cheese Share | none (assign one in Settings) |
| Hush: indefinitely (again to turn off) | none (assign one in Settings) |
| Your app hotkeys | <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd> + a letter or digit |

Show Clipboard as QR, Caffeinate, Cheese Share, Hush and Sweep have no shortcut by default; use the menu or the command palette.

### Changing shortcuts

Go to **Settings → Shortcuts** (or run "Settings: Shortcuts" from the command palette).

- **Click** a shortcut, then **press the new keys**.
- Click **ⓧ** to turn a shortcut off.
- **Restore Defaults** puts everything back.

Cheese warns you if a combination is already taken by macOS or the menu. The menu bar menu always shows your current bindings.

### Inside the clipboard history

| Key | Action |
|---|---|
| Type | Filter (fuzzy search) |
| <kbd>↑</kbd> / <kbd>↓</kbd> | Move selection |
| <kbd>⇧</kbd><kbd>↑</kbd> / <kbd>⇧</kbd><kbd>↓</kbd>, <kbd>⇧</kbd>-click | Select a run of items |
| <kbd>⌘</kbd>-click | Add an item to the selection, or take it out |
| <kbd>⌘</kbd><kbd>A</kbd> | Select every visible item |
| <kbd>↩</kbd> | Paste into the previous app (several selected: all at once, one <kbd>⌘</kbd><kbd>V</kbd>) |
| <kbd>⌥</kbd><kbd>↩</kbd> | Paste as plain text (several selected: one by one) |
| <kbd>⌘</kbd><kbd>C</kbd> | Several selected: copy them without pasting |
| <kbd>⌘</kbd><kbd>1</kbd> … <kbd>⌘</kbd><kbd>9</kbd> | Paste the Nth item |
| <kbd>⌘</kbd><kbd>P</kbd> | Pin / unpin |
| <kbd>⌘</kbd><kbd>⌫</kbd> | Delete item |
| <kbd>⌘</kbd><kbd>E</kbd> | Edit the selected text in place (again to finish) |
| <kbd>⌘</kbd><kbd>↩</kbd> | While editing: save and paste |
| <kbd>Esc</kbd> | While editing: save and go back to the list. Otherwise: close |
| Drag | Drop an item into any app |

## Settings

| Tab | What's there |
|---|---|
| **General** | Launch at login, after a capture (copy, save or both), screenshot save folder (default: Desktop), **Also add to Photos** and which captures go, single-letter draw keys, updates (check automatically, on by default; version and Check Now), tool on/off switches, Show Welcome… |
| **Menu** | Arrange the menu bar menu: drag to reorder, untick to hide, Full / Minimal / Custom, Reset to Default, Show Menu |
| **Shortcuts** | Rebind every global shortcut |
| **Clipboard** | History size (default 200 unpinned items), copy clean links automatically (off by default) |
| **OCR** | Languages (English, Hindi) and line-break handling |
| **Recording** | GIF frame rate (default 15 fps) and largest width (default 960 px), webcam size |
| **Windows** | Drag-to-edge snapping (on by default); Fill to Screen: fill the whole visible screen (default), or leave room for Stage Manager's strip (and how much) |
| **App Hotkeys** | Apps with their own <kbd>⌃</kbd><kbd>⌥</kbd><kbd>⌘</kbd> shortcut, with key suggestions |
| **Files** | Finder extension status, and Microsoft Office / LibreOffice for Office → PDF (when installed) |
| **Share** | This Mac's name, where received files go, the largest transfer accepted (default 10 GB), trusted devices |
| **Auto-Kill** | Protected apps, and force-quitting apps still open 3 s after a sweep (off by default) |
| **Caffeinate** | Keep awake with the lid closed (on by default), the battery level to stop at (default 10 %), the lid-closed helper's status with Install / Remove, and the session that's running |
| **Hush** | The two shortcuts' setup with Open Shortcuts and Test, hushing automatically while sharing (on by default), and what Hush is doing now |
| **Sweep** | How long the keyboard and trackpad stay locked (default 30 s) |
| **Permissions** | Live status of every permission (Screen Recording, Accessibility, Notifications, Local Network, Finder extension, Camera, Microphone, Photos), with shortcuts to System Settings |
| **About** | Version, license, acknowledgements and the GitHub link (also **About Cheese** in the palette) |

## Troubleshooting

<details>
<summary><b>"Cheese can't be opened" or "Apple could not verify…"</b></summary>

Cheese isn't notarized. Open **System Settings → Privacy & Security** and click **Open Anyway**, or run:

```sh
xattr -dr com.apple.quarantine /Applications/Cheese.app
```
</details>

<details>
<summary><b>Screenshots only show the wallpaper, or capture does nothing</b></summary>

Turn on **Cheese** under **System Settings → Privacy & Security → Screen Recording**, then quit Cheese (menu bar icon → Quit Cheese) and open it again.
</details>

<details>
<summary><b>Choosing an item in history copies it but doesn't paste</b></summary>

Pasting needs **Accessibility** access. Turn on Cheese under **Privacy & Security → Accessibility**. If it's already on but still doesn't work (for example after an update), select Cheese in that list, remove it with **–**, and add it again.
</details>

<details>
<summary><b>A shortcut doesn't do anything</b></summary>

Another app may already be using it. Pick a different combination in **Settings → Shortcuts**.
</details>

<details>
<summary><b>My phone can't open the QR share link</b></summary>

The phone has to be on the same Wi-Fi as your Mac, and links stop working after 10 minutes. If the macOS firewall is on, allow incoming connections for Cheese in **System Settings → Network → Firewall → Options**. Some guest or office networks block devices from reaching each other; there's no way around that from Cheese.
</details>

<details>
<summary><b>Cheese Share doesn't find my phone or PC</b></summary>

Both have to be on the same network, the other device needs LocalSend open, and Cheese needs **Local Network** access (System Settings → Privacy & Security → Local Network). Guest and office networks often block devices from seeing each other; the **Phone** tile's QR page still works wherever the phone can reach the Mac's address.
</details>

<details>
<summary><b>My Mac still sleeps when I close the lid</b></summary>

Check that **Caffeinate ▸ Keep Awake With Lid Closed** is ticked and the menu bar shows `Lid` before the countdown. If you cancelled the password prompt, the session only covers an open lid; start it again. If Cheese says macOS isn't letting its helper run, turn Cheese on under **System Settings → General → Login Items & Extensions → Allow in the Background**. While a session covers the lid, `pmset -g | grep SleepDisabled` in Terminal shows `1`.
</details>

<details>
<summary><b>My Mac won't sleep with the lid closed any more</b></summary>

The helper restores lid-close sleep whenever a session ends, Cheese quits or crashes, and at startup. If it's still stuck (for example, the helper was deleted mid-session), run `sudo pmset -a disablesleep 0` in Terminal.
</details>

<details>
<summary><b>Terminal Trace copies nothing, or the wrong thing</b></summary>

For Terminal and iTerm2, allow Cheese under **System Settings → Privacy & Security → Automation** (Cheese offers a button). For other terminals, Cheese needs **Accessibility**. Trace reads the terminal you were just in; if you ran it from somewhere else, it picks the first open terminal. If the last command didn't print a recognisable prompt, pick **Everything** to copy the whole terminal. In VS Code, Cursor, Windsurf or Antigravity, the terminal's text may stay hidden until you add `"editor.accessibilitySupport": "on"` to the editor's `settings.json`; it can make the terminal slower, and removing the line undoes it. If an AI session is missing or the wrong one is shown, choose another in the menu at the top of the list.
</details>

<details>
<summary><b>There's no "Cheese ▸" when I right-click files in Finder</b></summary>

The Finder extension has to be switched on once: **Settings → Files → Open Extension Settings…**, then turn on **Cheese**. If it's on but missing, relaunch Finder (hold <kbd>⌥</kbd>, right-click Finder in the Dock → Relaunch). The submenu only appears when at least one tool fits the selection, and shows "Cheese Files is turned off" if the Files module is off.
</details>

<details>
<summary><b>A converted Word, Excel or PowerPoint file doesn't look like the original</b></summary>

The built-in renderer is approximate (see [Known limits](#convert-offline-pdf-document-and-image-tools)). If you have Microsoft Office or LibreOffice, turn on **Settings → Files → Use Microsoft Office or LibreOffice when available** for closer results.
</details>

<details>
<summary><b>I can't see the icon in the menu bar</b></summary>

On MacBooks with a notch, a crowded menu bar can hide icons. Quit a few other menu bar apps, or hold <kbd>⌘</kbd> and drag icons to rearrange them. Your shortcuts keep working even while the icon is hidden.
</details>

More fixes are in the [install guide](INSTALL.md#troubleshooting).

## Uninstall

Quit Cheese, then:

```sh
rm -rf /Applications/Cheese.app "$HOME/Library/Application Support/Cheese" "$HOME/Library/Logs/Cheese"
defaults delete com.maanitgupta.cheese
tccutil reset ScreenCapture com.maanitgupta.cheese
tccutil reset Accessibility com.maanitgupta.cheese
tccutil reset AppleEvents com.maanitgupta.cheese
rm -rf "$HOME/Library/Group Containers/8H5274FWRC.com.maanitgupta.cheese"
```

If you turned on launch at login, also remove Cheese from **System Settings → General → Login Items**.

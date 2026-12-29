# Installing Cheese

This guide takes you from download to a working Cheese in about two minutes. Pick **one** of the three install options, then follow [First launch](#first-launch).

- [Requirements](#requirements)
- [Option 1: one-line install](#option-1-one-line-install-recommended)
- [Option 2: download the zip](#option-2-download-the-zip)
- [Option 3: build from source](#option-3-build-from-source)
- [First launch](#first-launch)
- [Updating](#updating)
- [Uninstalling](#uninstalling)
- [Troubleshooting](#troubleshooting)

## Requirements

- **macOS 15 Sequoia** or later (check with  → About This Mac)
- An **Apple silicon** Mac (M1 or newer)
- About 15 MB of disk space

Cheese ships as a **zip file**, not a `.dmg`. There's nothing to mount or eject.

## Option 1: one-line install (recommended)

1. Open **Terminal** (press <kbd>⌘</kbd><kbd>Space</kbd>, type *Terminal*, press <kbd>↩</kbd>).
2. Paste this line and press <kbd>↩</kbd>:

   ```sh
   curl -fsSL https://raw.githubusercontent.com/maanit-gupta/Cheese/main/install.sh | bash
   ```

3. If `/Applications` isn't writable by your account, you'll be asked for your Mac password.

The [install script](../install.sh) does exactly five things:

1. downloads `Cheese.zip` from the [latest GitHub release](https://github.com/maanit-gupta/Cheese/releases/latest)
2. checks it against the published SHA-256 checksum
3. quits Cheese if it's running and replaces `/Applications/Cheese.app`
4. removes the quarantine flag, so Gatekeeper doesn't block an app that isn't notarized
5. opens Cheese

**Without admin rights?** Install into your user Applications folder instead:

```sh
curl -fsSL https://raw.githubusercontent.com/maanit-gupta/Cheese/main/install.sh | CHEESE_INSTALL_DIR=~/Applications bash
```

Continue with [First launch](#first-launch).

## Option 2: download the zip

1. Go to the [latest release](https://github.com/maanit-gupta/Cheese/releases/latest) and download **`Cheese.zip`** under *Assets*.
2. Open your **Downloads** folder and double-click `Cheese.zip`. Finder unzips it to **Cheese.app**.
3. Drag **Cheese.app** into your **Applications** folder.
4. Double-click **Cheese** in Applications.

Opened straight from Downloads or the Desktop instead, Cheese moves itself to `/Applications/Cheese.app` (replacing an older copy there and quitting it if it's running), moves the extra copies in Downloads, on the Desktop and in Applications (such as `Cheese 2.app`) to the Trash, and reopens from Applications. If the copy in Applications is newer, that one opens instead. When `/Applications` isn't writable by your account, Cheese stays where it is.

### Getting past Gatekeeper (one time only)

Cheese is free and open source, and it isn't notarized by Apple (that needs a paid developer account). The first time you open it, macOS shows **"Cheese" Not Opened** or **Apple could not verify "Cheese"…**. That's expected.

1. Click **Done** (not *Move to Trash*).
2. Open ** → System Settings → Privacy & Security**.
3. Scroll down to **Security**. You'll see *"Cheese" was blocked to protect your Mac.*
4. Click **Open Anyway**, then confirm with your password or Touch ID.
5. In the dialog that follows, click **Open Anyway** again.

macOS remembers this choice, so you won't see the warning again for this copy of Cheese.

**Or use Terminal** instead of steps 1–5:

```sh
xattr -dr com.apple.quarantine /Applications/Cheese.app
open /Applications/Cheese.app
```

### Optional: verify the download

Each release also includes `Cheese.zip.sha256`. Download both files into the same folder, then:

```sh
cd ~/Downloads && shasum -a 256 -c Cheese.zip.sha256
```

You should see `Cheese.zip: OK`.

## Option 3: build from source

You need **Xcode 27** and [XcodeGen](https://github.com/yonaskolb/XcodeGen).

```sh
brew install xcodegen
git clone https://github.com/maanit-gupta/Cheese.git
cd Cheese
```

Open `project.yml` and set `DEVELOPMENT_TEAM` to **your** Apple team ID. A free personal team from any Apple ID works: in Xcode, open *Settings → Accounts* and add your Apple ID. Then:

```sh
make run        # Debug build, launched from build/DerivedData
make release    # or: Release build, zipped into dist/Cheese.zip
```

Sign with a stable identity rather than ad hoc. macOS ties Screen Recording and Accessibility grants to the signature, so a changing signature means granting permissions again after every build.

## First launch

When Cheese starts, a prompt offers to turn on **Accessibility** access and **Open Cheese automatically when you log in**, whichever is still off. Click **Turn On** and System Settings opens on the Accessibility list, where you switch on **Cheese**. Untick what you don't want, click **Not Now** to be asked next launch, or tick **Don't ask again**.

### 1. The welcome screen

The first time Cheese opens, a short welcome appears after that prompt:

| Screen | What it's for |
|---|---|
| **Cheese** | Who Cheese is |
| **Pick your tools** | Every tool, grouped by what you do (Copy, Capture, Draw, Convert, Share, Control), each with a switch, a line on what it does and its shortcut. Switch off anything you won't use |
| **Permissions** | Only the permissions the tools you kept need, each with a **Grant** button and live status |

Everything is skippable. Reopen it later from **Settings → General → Show Welcome…**

### 2. Grant permissions

Cheese asks for these only because the tools can't work without them. Nothing leaves your Mac.

**Screen Recording**, used for screenshots, OCR, scrolling capture, screen recordings, draw-mode snapshots and Hush spotting meeting apps:

1. In the welcome screen (or **Settings → Permissions**), click **Grant…** next to Screen Recording.
2. Turn on **Cheese** in the list.
3. If macOS offers **Quit & Reopen**, click it. Otherwise click the menu bar icon → **Quit Cheese**, then open Cheese again.

**Accessibility**, used for pasting from history, window snapping (keys and dragging), Fill to Screen, auto-scrolling, Terminal Trace in terminals other than Terminal and iTerm2, and Sweep:

1. Click **Grant…** next to Accessibility.
2. Turn on **Cheese**. No restart is needed.

**Notifications** (finished Files jobs, files received by Cheese Share), **Local Network** (Cheese Share finding nearby devices) and the **Finder extension** are asked for the same way, if you kept the tools that use them. macOS asks for Local Network itself the first time you open the Share panel, and for the **Camera** and **Microphone** the first time you switch them on in a screen recording.

**Hush** needs two small shortcuts in the Shortcuts app ("Cheese Hush On" and "Cheese Hush Off") to switch Focus; **Settings → Hush** shows the steps and tests them.

The welcome screen and Settings show a green ✓ as soon as each permission is granted. You can skip all of them for now: when you use a tool that needs a missing permission, Cheese explains why and links to the right page.

### 3. Find Cheese in the menu bar

Look for the cheese wedge near the clock.

**Click** it to open the Cheese menu. Every tool is there, so you never *have* to remember a shortcut:

| Menu item | What it does |
|---|---|
| **Clipboard History** | Opens your history under the icon |
| **Capture ▸** Region, Window, Screen, OCR, Scrolling, Record Region, Record Full Screen | Screenshots, text from the screen and screen recordings (hold <kbd>⇧</kbd> as you finish a screenshot to annotate) |
| **Draw on Screen** | Ink over everything |
| **Files ▸** | Every Files tool; pick one, then the files |
| **Share…** | Cheese Share: send to phones and computers nearby |
| **Shelf** | The floating drop shelf |
| **Windows ▸** | Fill every window to the screen edge to edge (Stage Manager aware), fill or restore one, and snap to halves |
| **Tools ▸** | Auto-Kill Apps…, Kill All Open Apps Now, Show Clipboard as QR, Terminal Trace ▸ (copy a command, error or reply from your terminal or AI session), Mode ▸ Sweep (lock the keyboard and trackpad while you clean) |
| **Caffeinate ▸** | Keep the Mac awake for 30 minutes, 1 or 2 hours, until a time or indefinitely; **Keep Awake With Lid Closed** makes it survive closing the lid |
| **Clear History** | Empties history (hold <kbd>⌥</kbd> for **Clear All…**, which also removes pins) |
| **Settings… / Quit Cheese** | |

Each item shows its current shortcut on the right. Tools you switched off aren't listed.

**Tools ▸ Hush** hushes notifications for a while, or automatically while you share your screen.

### 4. Make the shortcuts yours (optional)

Open **Settings → Shortcuts**. Click any shortcut, press the new keys, and it takes effect immediately. Click **ⓧ** to turn a shortcut off, or **Restore Defaults** to start over.

### 5. Turn on the Finder menu (optional)

The Files tools (merge, split and compress PDFs, convert Office documents and images, and more) can run from a **Cheese ▸** submenu when you right-click files in Finder. macOS keeps Finder extensions off until you allow them:

1. Open **Settings → Files** and click **Open Extension Settings…**.
2. Turn on **Cheese** in the list of Finder extensions.

Settings → Files shows **On** once it's enabled. You can also drop files on the menu bar icon, or type "Files:" in the command palette, without the extension.

Terminal Trace asks once for **Automation → Terminal** (or **iTerm2**) the first time it reads that terminal, and **Caffeinate** asks for your administrator password once, to install the small helper that keeps the Mac awake with the lid closed (it runs `pmset -a disablesleep 1` only while a session asks). macOS then shows **Background Items Added** for it.

The Files tools may ask for two more permissions, each only when first needed: **Notifications**, to tell you when a job finishes, and **Automation → Finder**, when you run a tool from the command palette with Finder in front (Cheese reads the selected files). If you turn on Microsoft Office or LibreOffice for Office → PDF, macOS also asks once per Office app.

## Updating

Cheese updates itself. At launch and every 12 hours it asks GitHub for the latest release; when there's a newer one, a note appears and the menu bar menu shows **Update Available (2.4)…** in place of **Check for Updates…**. Choose **Update & Relaunch** (or **Later**, or **Skip This Version**), and Cheese:

1. downloads `Cheese.zip` and its `Cheese.zip.sha256` from the release, and checks they match,
2. unpacks it with `ditto` and checks it's Cheese, newer than yours, and code-signed by the same developer,
3. quits, swaps the new `Cheese.app` in where the old one was (keeping the old one until the new one is in place), and reopens.

The next launch says **Updated to Cheese 2.4**, or that the update couldn't be installed, in which case the old version is still there. The swap script writes what it did to `~/Library/Logs/Cheese/Update.log`.

Self-updating needs Cheese to be somewhere your account can change: `/Applications` on an admin account, or `~/Applications`. Opened straight from Downloads (macOS runs such apps from a read-only copy) or from a disk image, Cheese asks you to move it to Applications first. On a standard account, where `/Applications` belongs to an administrator, run the [one-line install](#option-1-one-line-install-recommended) again instead, or download the new `Cheese.zip` and replace the app yourself. Your history, pins, settings and shortcuts are kept either way.

Turn the automatic check off in **Settings → General → Updates**; **Check for Updates…** in the menu and **Check Now** in Settings still work.

Permissions usually carry over because every release is signed with the same certificate. On the first launch after an update, Cheese clears a stale Accessibility or Screen Recording entry if macOS reports it as not granted (one that looks on in System Settings but no longer matches the app), so asking again adds a working one. If a feature stops working after an update, see [Permissions are on but features still don't work](#permissions-are-on-but-features-still-dont-work).

## Uninstalling

1. Click the menu bar icon → **Quit Cheese**.
2. Delete the app and its data:

   ```sh
   rm -rf /Applications/Cheese.app "$HOME/Library/Application Support/Cheese" "$HOME/Library/Logs/Cheese"
   defaults delete com.maanitgupta.cheese
   ```

3. Optionally, remove the permission entries:

   ```sh
   tccutil reset ScreenCapture com.maanitgupta.cheese
   tccutil reset Accessibility com.maanitgupta.cheese
   tccutil reset AppleEvents com.maanitgupta.cheese
   tccutil reset Camera com.maanitgupta.cheese
   tccutil reset Microphone com.maanitgupta.cheese
   rm -rf "$HOME/Library/Group Containers/8H5274FWRC.com.maanitgupta.cheese"
   ```

4. If you turned on launch at login, remove Cheese from **System Settings → General → Login Items**.
5. If Caffeinate's lid-closed helper is installed, remove it **before** deleting Cheese: **Settings → Caffeinate → Remove…**. Or by hand:

   ```sh
   sudo launchctl bootout system/com.maanitgupta.cheese.caffeinate
   sudo rm -f /Library/PrivilegedHelperTools/com.maanitgupta.cheese.caffeinate /Library/LaunchDaemons/com.maanitgupta.cheese.caffeinate.plist
   sudo rm -rf "/Library/Application Support/Cheese"
   sudo pmset -a disablesleep 0
   ```

`~/Library/Application Support/Cheese` holds your clipboard history (`History.store`) and copied images (`Images/`). Screenshots you saved yourself stay where you put them.

## Troubleshooting

### "Cheese is damaged and can't be opened"
This is Gatekeeper's quarantine flag on a download that isn't notarized, not real damage. Run:

```sh
xattr -dr com.apple.quarantine /Applications/Cheese.app
```

### "Cheese needs macOS 15 or later" from the install script
Cheese uses APIs that first shipped in macOS 15 Sequoia (the newer text recognizer, among others). Update macOS in **System Settings → General → Software Update**.

### Screenshots show only the wallpaper, or nothing happens
Screen Recording isn't active yet. Turn it on (see [Grant permissions](#2-grant-permissions)), then **quit and reopen** Cheese. macOS only applies a new Screen Recording grant after a relaunch.

### Choosing an item in history copies it but doesn't paste
Pasting into other apps needs **Accessibility**. Without it, Cheese copies the item so you can press <kbd>⌘</kbd><kbd>V</kbd> yourself.

### Permissions are on but features still don't work
macOS can keep a stale entry after an app is replaced. For each permission:

1. Open **System Settings → Privacy & Security → Screen Recording** (or **Accessibility**).
2. Select **Cheese** and click **–** to remove it.
3. Click **+**, choose **Applications → Cheese**, and turn it on.
4. Quit and reopen Cheese.

### A shortcut does nothing
Another app or a macOS shortcut may already use that combination. Open **Settings → Shortcuts** and choose a different one. Cheese warns you if macOS has already reserved a combination.

### Window snapping doesn't move a window
Check Accessibility first. Some windows, like fixed-size panels and certain dialogs, can't be resized. Cheese moves them as far as they allow.

### Scrolling capture stops early or repeats content
Pages that change while scrolling (auto-playing carousels, lazy-loaded feeds) can confuse stitching. Select only the part of the page that scrolls, and avoid areas with animations.

### Hindi isn't available for OCR
Cheese checks which languages the system's text recognizer supports. If Hindi shows as unavailable in **Settings → OCR**, your macOS installation doesn't offer it yet. English still works.

### "Cheese ▸" doesn't appear when I right-click in Finder
Turn the extension on (see [Turn on the Finder menu](#5-turn-on-the-finder-menu-optional)). If it's on but still missing, relaunch Finder: hold <kbd>⌥</kbd>, right-click Finder in the Dock and choose **Relaunch**. The submenu only appears when a tool fits the selected files.

### A Files job finished but nothing was saved next to my file
If the file's folder isn't writable (a shared or read-only folder), Cheese saves to **Downloads** instead and says so in the notification. A compressed file that wouldn't be smaller than the original isn't saved either; the notification explains that too.

### The icon is missing from the menu bar
On Macs with a notch, extra icons can hide behind it. Quit a few other menu bar apps, or hold <kbd>⌘</kbd> and drag icons to rearrange them. Shortcuts work even while the icon is hidden. To check that Cheese is running, look for it in **Activity Monitor**.

### Still stuck?
[Open an issue](https://github.com/maanit-gupta/Cheese/issues/new). Include your macOS version, what you expected and what happened.

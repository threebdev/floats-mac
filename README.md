# Floats for Mac

Round buttons that float above every window, one per app. Click a button to bring its app to the front, or open it if it isn't running. Click it again to minimise the app.

This is the Mac version of [Floats](https://github.com/threebdev/floats) (Windows, AutoHotkey). It is a small native app in Swift and AppKit, with nothing else to install.

## Install

You need macOS 14 (Sonoma) or later, on an Apple silicon or Intel Mac. (So far it has only been tried on Apple silicon.)

1. Download **Floats-mac.zip** from the [latest release](https://github.com/threebdev/floats-mac/releases/latest) and double-click it to unpack it.
2. Drag **Floats** into your **Applications** folder.
3. Open it. macOS asks once whether you want to open an app from the internet: click **Open**. (Floats is signed and notarized by Apple.)
4. Floats asks for Accessibility permission, which lets it bring apps forward and minimise them. Click **Open System Settings** and switch on **Floats**.
5. The manager opens. Click **Add…** to choose an app, a file or folder, or a web address. You can also drop apps from Finder straight onto the round Floats button at the right-hand side of the screen.

Point at the round button and your buttons fan out. Click one to open its app, and click it again to minimise the app.

Floats starts by itself when you log in. To stop that, untick **Start Floats at login** in the manager.

**To update:** quit Floats from its menu-bar icon, then replace it in Applications with the new version. Your buttons are kept. Coming from 1.0.0, macOS needs the Accessibility permission again, because the app is now signed differently: if Floats is already in the list in **System Settings › Privacy & Security › Accessibility**, remove it with **–**, then open Floats and allow it again.

## What it does

- **One hub for all your buttons.** A round Floats button sits at the side of the screen, on every desktop (Space) and over full-screen apps. Point at it and your buttons fan out around it; move away and they slide back in.
- **The app you're using stays out.** Its button sits straight above the hub (below it when the hub is in the top half of the screen), so one click minimises it.
- **Buttons for anything.** An app (including web apps you installed from Chrome), a file, a folder or a web address. A web address that is also installed as a Chrome web app opens as that app. Any other web address opens in its own app window (Chrome, Edge, Brave, Vivaldi or Chromium), which the button then brings forward and minimises like an app.
- **Drag and drop.** Drop an app, file, folder or link on the hub or any button to add it. Drag a button onto another to swap them, or to the bin to remove it, with Undo.
- **Your look, per button.** Icon, colour and size for each button, a default size for all of them, and a size for the hub.
- **Shortcut keys.** Give a button a key combination with ⌃ or ⌥ (or an F-key), such as ⌃⌥D, that works like clicking it. ⌘-only combinations are refused, so ⌘C, ⌘Q and the like keep working in every app.
- **Starts at login.** Switch it off in the manager.

The fan follows the Windows version: half a circle at the side of the screen, a quarter in a corner, a full circle in the open, and more rings when one is full. The top of the manager list is nearest the hub.

## Using it

| Do this | What happens |
| --- | --- |
| Point at the hub | The buttons fan out around it |
| Click a button | Its app comes to the front, or opens if it isn't running |
| Click it again while the app is in front | The app is minimised. The next click brings the same windows back |
| Drag the hub | It moves, and remembers the spot |
| Drag a fan button onto another fan button | The two swap places |
| Drag a button to the bin at the bottom of the screen | It's removed from Floats (the app or file itself is not touched). A message shows for a few seconds: click it to **Undo** |
| Drag a button anywhere else | It slides back to its spot |
| Drop an app, file, folder or link on the hub or a button | It's added as a new button (the fan opens when you drag onto the hub) |
| Right-click the hub › Add "App" to Floats | The app you're using is added (icons dragged off the Dock can't be dropped anywhere, so use this or Finder) |
| Hover over a button | Its name and shortcut key are shown |
| Right-click (or Control-click) a button | Open or minimise, edit this button, remove it (with Undo), and the menu-bar commands |
| Right-click the hub | Show the buttons, and the menu-bar commands |
| Click the Floats icon in the menu bar | Add a button, manager, start at login, reset the hub's position, quit |

The first time, Floats has no buttons and opens the manager: add some there, or drop apps on the hub.

Opening Floats again (for example from Applications) also opens the manager.

### Accessibility permission

To minimise an app, and to bring an app to the front reliably, Floats needs Accessibility permission: **System Settings › Privacy & Security › Accessibility › Floats**. The manager shows whether it is allowed and has an **Allow…** button. Without it, a second click hides the app instead of minimising it.

Web addresses need it too, to find their app window again: without it they open as an ordinary browser tab.

Shortcut keys need no permission.

## Building

Only the Command Line Tools are needed (`xcode-select --install`).

```bash
./build.sh            # builds build/Floats.app
./build.sh install    # also replaces /Applications/Floats.app and quits the running copy
```

To run the tests (these need Xcode, and run on your own Mac, not on GitHub):

```bash
./test.sh
```

They cover settings, adding and removing buttons, Undo, the fan's layout and typing in the manager. They use a temporary settings folder, so your own buttons aren't touched. Bringing apps forward, minimising and dragging need a real screen and are checked by hand.

The build signs with a Developer ID certificate if the keychain has one, or with a personal certificate named "Floats Local" if there is one, and otherwise ad hoc. With an ad-hoc signature macOS asks for Accessibility again after every rebuild; a fixed certificate keeps the permission.

## Files

| Where | What |
| --- | --- |
| `Sources/App.swift` | Settings, start-up, menu-bar icon, Chrome web apps |
| `Sources/Floater.swift` | The hub, the buttons and the fan |
| `Sources/Actions.swift` | Bringing apps to the front, minimising, shortcut keys |
| `Sources/Manager.swift` | The manager window |
| `Icon/make_icon.swift` | Draws the app icon |
| `~/Library/Application Support/Floats/config.json` | Your buttons, sizes and the hub's position. If it can't be read, Floats keeps it aside as `config.unreadable-<date>.json` and tells you |
| `~/Library/Application Support/Floats/icons/` | Copies of pictures you chose for buttons |

## Uninstalling

Quit Floats from the menu-bar icon, untick **Start Floats at login** first if you like, then delete `/Applications/Floats.app` and `~/Library/Application Support/Floats`.

## Privacy

Floats only switches apps and opens things. It looks only at which windows are open, in front or minimised, never at what is in them. It sends nothing anywhere and makes no network requests itself. (For a web address's button it notes which browser window is its own, only while Floats runs.)

## License

[MIT](LICENSE)

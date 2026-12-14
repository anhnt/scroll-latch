# scroll-latch

A tiny macOS background tool that stops a free-spinning mouse wheel from scrolling whatever the pointer moves onto.

## The problem

Mice with a free-spin wheel (for example the Logitech MX Anywhere 3S, MX Master, with SmartShift) keep spinning, and keep sending scroll events, after you flick them. macOS delivers mouse-wheel events to whatever is under the pointer *right now*. So if you scroll in one place and then move the pointer, the rest of the spin scrolls the new place: another window, another app, or another pane of the same window (an IDE's editor vs. its file tree).

Trackpads don't have this problem because macOS latches a trackpad gesture to where it started. scroll-latch does the same for the mouse wheel.

## How it works

scroll-latch installs a Quartz event tap on scroll-wheel events. Events less than `gap` seconds apart (default 0.3 s) count as one burst, and each burst is latched to the point and window where it started:

| Pointer during the burst | What happens |
| --- | --- |
| Still over the starting window | The event is delivered at the starting point, so the original pane keeps scrolling (e.g. IntelliJ editor, not the project tree). |
| Over a different window | The event is dropped. macOS routes wheel events between windows by the real cursor position, so they can't be redirected. |

Trackpad and Magic Mouse scrolling (events with a scroll or momentum phase) are passed through untouched; macOS already latches those.

Window lookups (~1 ms) only happen while the pointer moves during a burst; otherwise the cost per event is negligible.

## Requirements

- macOS on Apple Silicon or Intel
- Xcode Command Line Tools (`xcode-select --install`) for `swiftc`
- Optional but recommended: an **Apple Development** signing identity in your keychain (any free Apple ID added in Xcode works). With it, macOS keeps the Accessibility permission across rebuilds. Without it the app is signed ad-hoc and you have to re-grant after every rebuild.

## Install

```sh
git clone https://github.com/anhnt/scroll-latch.git
cd scroll-latch
./install.sh            # or ./install.sh 0.5 for a longer gap
```

The script:

1. Builds `ScrollLatch.app` (a background-only app, no Dock icon) and runs its self-test.
2. Signs it with your first Apple Development identity (override with `SIGN_ID="..." ./install.sh`).
3. Copies it to `~/Applications/ScrollLatch.app`.
4. Installs a LaunchAgent (`~/Library/LaunchAgents/local.scroll-latch.plist`) so it starts at login and is restarted if it exits.

Then grant permission:

1. Open **System Settings > Privacy & Security > Accessibility**.
2. Click **+**, choose `~/Applications/ScrollLatch.app` (press Cmd+Shift+G to type the path) and switch it on.
3. Restart it, because a running process doesn't see a new grant:

   ```sh
   launchctl kickstart -k gui/$(id -u)/local.scroll-latch
   ```

Check it's running:

```sh
cat /tmp/scroll-latch.log   # "scroll-latch running, gap 0.3s"
```

If the log says `no Accessibility permission`, the grant didn't match the installed build: remove the entry with **−**, add it again, and restart.

## Tuning

`gap` is the pause (in seconds) that ends a burst.

- The slow tail of a spin still reaches the other window: raise it (e.g. `0.5`).
- Your first scroll right after moving to a new place is sometimes ignored: lower it.

Change it without rebuilding by editing the number in `~/Library/LaunchAgents/local.scroll-latch.plist`, then reload:

```sh
launchctl bootout gui/$(id -u)/local.scroll-latch
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/local.scroll-latch.plist
```

## Uninstall

```sh
launchctl bootout gui/$(id -u)/local.scroll-latch
rm -rf ~/Library/LaunchAgents/local.scroll-latch.plist ~/Applications/ScrollLatch.app
```

Then remove ScrollLatch from **Accessibility** in System Settings.

## Development

```sh
xcrun swiftc -O -swift-version 5 scroll-latch.swift -o scroll-latch
./scroll-latch --selftest   # checks the latching logic
```

Re-run `./install.sh` to deploy a change. It deletes the old app before copying the new one: copying over the old file in place keeps the kernel's cached code signature, and macOS then refuses the grant.

## Known limits

- If a burst starts somewhere with no normal window under the pointer (the desktop), moving onto a window drops the rest of the burst.
- Only normal (layer 0) windows are considered, so floating panels and menus count as "no window".
- Without the tool, the native alternatives are: press the button under the wheel to switch to ratchet mode, or turn SmartShift off / raise its sensitivity in Logi Options+ (and turn Options+ "Smooth scrolling" off, which adds its own momentum).

## License

[MIT](LICENSE)

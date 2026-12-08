# Caffeinator

<img src="caffeinated-large.png" width="140" alt="Caffeinator mascot, awake">

A small macOS menu bar app that keeps your Mac awake while an AI agent (or anything else) is working. Pick a duration, walk away, and the work does not stop because the screen went to sleep.

It can also keep the Mac awake **with the lid closed**.

Download the ready-to-use app: **[jonkraayen.com/productos/caffeinator](https://jonkraayen.com/productos/caffeinator)** or the [latest release](https://github.com/kraayenjon/caffeinator/releases/latest).

## What it does

- Lives in the menu bar. No Dock icon, no window.
- Sessions of fixed length or indefinitely. The icon fills like a cup of coffee and shows the time left.
- Uses Apple's own `/usr/bin/caffeinate`, so nothing exotic runs on your machine.
- Detects `caffeinate` sessions started by other tools and shows them.
- Optional **Keep awake with lid closed** mode.

## Lid-closed mode

macOS does not let a normal app stop lid-close sleep. This mode runs `pmset -a disablesleep 1`, which needs administrator rights, so macOS asks for your password once per session.

Normal sleep is always restored (`pmset -a disablesleep 0`) when:

- the session timer ends,
- you stop the session,
- you quit the app,
- or the battery drops to 15% or less while unplugged.

Keep the Mac ventilated when you run it with the lid closed.

## Warning

**Stop Caffeinate ends every `caffeinate` process on the Mac**, including ones started by other apps or by you in a terminal. This is on purpose, so one click always means "let the Mac sleep again".

## Install the downloaded app

The release is signed with an Apple Developer ID and notarized by Apple, so macOS opens it with no warning.

1. Unzip `Caffeinator.zip` and drag `Caffeinator.app` into **Applications**.
2. Double-click it. The mascot shows up in the menu bar.

## Build from source

Needs macOS 13+ and the Command Line Tools (`xcode-select --install`).

```sh
./build.sh          # builds Caffeinator.app (universal: Apple Silicon + Intel)
./build.sh --zip    # also writes Caffeinator.zip (ad hoc signed)
./build.sh --release  # Developer ID signed + notarized Caffeinator.zip (maintainer only)
```

A Mac you build on yourself does not show the Gatekeeper warning.

## License

MIT. See [LICENSE](LICENSE).

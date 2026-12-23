# Tokengochi

A macOS menu-bar virtual pet that *is* your Claude usage. Session usage feeds it, weekly usage keeps it happy, and neglect (wasting your session window) leaves a mess you can only clean by coming back and using Claude.

| Thriving | Claude skin | Pika skin | Neglected | Built-in help |
| :---: | :---: | :---: | :---: | :---: |
| <img src="screenshots/raw/mac/healthy.png" width="180" alt="Classic pet thriving at 64% session usage" /> | <img src="screenshots/raw/mac/claude.png" width="180" alt="Claude skin at 97% weekly usage" /> | <img src="screenshots/raw/mac/pika.png" width="180" alt="Pika skin at 88% session usage" /> | <img src="screenshots/raw/mac/neglected.png" width="180" alt="Sick pet surrounded by four messes" /> | <img src="screenshots/raw/mac/help.png" width="180" alt="Help panel explaining each mood" /> |

## Install

Download the DMG from [Releases](https://github.com/wezzcoetzee/tokengochi/releases) and drag Tokengochi to Applications.

The app is not notarized, so the first launch shows "Apple could not verify Tokengochi". Click Done, then open System Settings, Privacy & Security, and click Open Anyway next to Tokengochi. Or clear the quarantine flag:

```sh
xattr -dr com.apple.quarantine /Applications/Tokengochi.app
```

## Architecture

```
Claude Code statusline ──stdin JSON──▶ TokengochiWriter ──┐
                                                            ├──writes──▶ snapshot.json
Anthropic OAuth usage API ◀──polls── TokengochiPoller ────┘                │ polled
                                                                            ▼
                                                                 Tokengochi.app (menu bar)
```

There are two ways to feed the snapshot — use whichever matches how you run Claude:

- **TokengochiWriter** — a statusline command interactive Claude Code runs. It captures the `rate_limits` / `context_window` JSON Claude Code pipes to stdin and writes it to `~/Library/Application Support/Tokengochi/snapshot.json`. It can chain to your existing statusline so you keep it (see below). This is the only source that includes **context-window %**, but it only fires while you're in an interactive Claude Code TUI session.
- **TokengochiPoller** — a standalone fetcher for everyone who *doesn't* sit in interactive Claude Code (e.g. you drive your subscription through T3 Code, the Agent SDK, or anything that wraps Claude Code). It reads your Claude OAuth token from the macOS Keychain and calls Anthropic's `/api/oauth/usage` endpoint — the same data behind Claude Code's `/usage` — then writes the snapshot. It fills session + weekly %; context % is per-conversation and not available here. Run it on a schedule (see below).
- **Tokengochi** — the menu-bar app. Polls the snapshot, runs the pet engine, draws the LCD creature. It neither knows nor cares which writer produced the snapshot.
- **TokengochiKit** — shared model + the `PetEngine` care logic.

## Build

```sh
swift build -c release
```

Binaries land in `.build/release/Tokengochi` and `.build/release/TokengochiWriter`.

## Test

`PetEngine` (window rollover, mess accrual, auto-clean, mood/health) is covered by `TokengochiKitTests`.

```sh
swift test
```

With full Xcode installed this works as-is. On a Command Line Tools–only machine the Swift Testing framework isn't on the default search path, so point at it explicitly:

```sh
FW=/Library/Developer/CommandLineTools/Library/Developer/Frameworks
LIB=/Library/Developer/CommandLineTools/Library/Developer/usr/lib
swift test -Xswiftc -F -Xswiftc "$FW" -Xlinker -rpath -Xlinker "$FW" -Xlinker -rpath -Xlinker "$LIB"
```

## Run the app

```sh
.build/release/Tokengochi
```

It lives in the menu bar (no Dock icon). It shows "no data yet" until a Claude Code session writes a snapshot.

To have it start automatically when you log in, open the menu and turn on **Launch at login**. This registers the app as a macOS login item (via `SMAppService`); you can also see and toggle it under System Settings → General → Login Items. Launch-at-login requires the installed `.app` bundle — it has no effect when running the bare `.build/release/Tokengochi` binary.

## Update the screenshots

```sh
screenshots/capture.sh
```

This builds a debug app, launches it with demo data in each state, and writes the window captures to `screenshots/raw/mac/`. Your terminal needs Screen Recording permission.

## Package for distribution

To produce a shareable `.app`, run:

```sh
./make-app.sh 0.1.0
```

This builds the release binaries, assembles `dist/Tokengochi.app`, ad-hoc signs it, and writes two shareable artifacts: a `dist/Tokengochi-0.1.0.zip` and a `dist/Tokengochi-0.1.0.dmg` (a drag-to-`Applications` disk image). The bundle ships all three executables — the menu-bar app in `Contents/MacOS/`, and `TokengochiWriter` + `TokengochiPoller` in `Contents/Helpers/` — so a single download has everything. Hand people the `.dmg` for the familiar drag-to-install flow, or the `.zip` if they'd rather just unzip.

To give it an icon, drop a 1024×1024 `AppIcon.png` in the repo root; the script generates `AppIcon.icns` from it on the next run (or commit your own `AppIcon.icns` directly).

### GitHub releases

Pull requests and pushes to `main` run `swift format lint --strict` and the tests through the [shared macOS CI workflow](https://github.com/wezzcoetzee/.github/blob/main/.github/workflows/macos-ci.yml). Run `swift format format -i -r .` to fix formatting before pushing.

Push a version tag on a commit containing `.github/workflows/release.yml` to publish a release:

```sh
git tag v0.1.0
git push origin v0.1.0
```

The [shared macOS release workflow](https://github.com/wezzcoetzee/.github/blob/main/.github/workflows/macos-release.yml) runs `./make-app.sh "$VERSION"` on `macos-26`, using the tag without its leading `v` as `VERSION`. It uploads the DMG and ZIP from `dist/` to a GitHub Release with generated release notes. To rerun manually, select an existing tag with `gh workflow run release.yml --ref v0.1.0`; branch runs are rejected. Reruns replace matching release assets and preserve existing release notes.

Because the app is ad-hoc signed rather than notarized, the first launch on someone else's Mac is blocked by Gatekeeper — regardless of whether they got the `.dmg` or the `.zip`. They open it once via **right-click → Open → Open** (or System Settings → Privacy & Security → "Open Anyway"); after that it launches normally. For zero-warning distribution you'd need a paid Apple Developer ID plus notarization.

## Wire up the statusline writer

Tokengochi reads data that only Claude Code can provide, via its statusline hook. Point your statusline at the writer in `~/.claude/settings.json`. To keep your current statusline (e.g. `claude-hud`) visible, pass its command through:

```json
{
  "statusLine": {
    "type": "command",
    "command": "TOKENGOCHI_PASSTHROUGH_CMD='<your previous statusLine command>' /absolute/path/to/.build/release/TokengochiWriter"
  }
}
```

If you don't set `TOKENGOCHI_PASSTHROUGH_CMD`, the writer prints a minimal `🐣 S:.. W:..` line as your statusline.

If you installed the packaged app, the writer lives inside the bundle — point the command at `/Applications/Tokengochi.app/Contents/Helpers/TokengochiWriter` instead of the `.build` path.

## Run the poller (no interactive Claude Code needed)

If you don't live in the Claude Code TUI — you use **T3 Code**, the Agent SDK, or any other wrapper around your subscription — the statusline writer never fires. Use the poller instead. It needs Claude Code installed and signed in *once* (so the OAuth token exists in your Keychain); after that it refreshes the snapshot on its own.

**If you installed the packaged app, this is automatic.** Tokengochi ships the poller as a bundled LaunchAgent and registers it on first launch (`SMAppService`), so it starts polling every 2 minutes and keeps running across reboots — no setup. You can toggle it under **Background updates** in the menu. The steps below are only for running the poller from a source checkout or for manual control.

One-shot:

```sh
.build/release/TokengochiPoller
```

Watch mode (foreground loop, default 60s; override with a number):

```sh
.build/release/TokengochiPoller --watch 120
```

Run it automatically with a LaunchAgent (recommended — survives logout/reboot):

```sh
sed -e "s|__POLLER_PATH__|$(pwd)/.build/release/TokengochiPoller|" \
    -e "s|__LOG_PATH__|$HOME/Library/Logs/tokengochi-poller.log|" com.tokengochi.poller.plist \
  > ~/Library/LaunchAgents/com.tokengochi.poller.plist
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/com.tokengochi.poller.plist
launchctl kickstart -k gui/$(id -u)/com.tokengochi.poller   # force an immediate first poll
```

It polls every 120s and logs to `~/Library/Logs/tokengochi-poller.log`. To stop: `launchctl bootout gui/$(id -u)/com.tokengochi.poller`. (The older `launchctl load`/`unload` verbs fail with "Input/output error" on recent macOS — use `bootstrap`/`bootout`.)

**First run** the binary reads the `Claude Code-credentials` Keychain item, so macOS shows a one-time "wants to use confidential information" prompt — click **Always Allow**. This prompt appears whether the poller runs from the bundled LaunchAgent or by hand. If the token expires the poll returns HTTP 401; opening Claude Code or T3 Code refreshes it.

## Known constraint

The poller depends on a valid OAuth token kept fresh in your Keychain by Claude Code / T3 Code — it does not implement the token-refresh flow itself, so if you go a long time without launching either, polls will 401 until you do. Context-window % is only available via the statusline writer (it's per-conversation, not an account-wide limit). Between successful updates the app shows last-known values with an "updated Nm ago" indicator and uses each limit's reset timestamp to roll windows over.

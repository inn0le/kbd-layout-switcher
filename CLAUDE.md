# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## What this is

A macOS Swift utility that watches for one USB/HID keyboard and swaps one keyboard layout (input source) for another: one layout while the keyboard is connected, another while it is not. The keyboard and the two layouts come from a config file. It runs in the background as a LaunchAgent that starts the bare executable; there is no `.app` bundle. It's a SwiftPM package with no external dependencies, hosted at https://github.com/inn0le/kbd-layout-switcher.

## Commands

```sh
swift build                                   # debug build
swift test                                    # all tests (Swift Testing)
swift test --filter ConnectionTrackerTests    # one suite
swift test --filter RedirectTests/forwardWrapsAroundEnd   # one test
swift run kbd-layout-switcher keyboards   # connected keyboards, IDs ready to paste into the config
swift run kbd-layout-switcher sources     # all keyboard input source IDs
swift run kbd-layout-switcher config      # check the config and the layouts it names
swift run kbd-layout-switcher run         # run the watcher in the foreground (logs to stdout)
swift run kbd-layout-switcher plist       # print the LaunchAgent definition
swift run kbd-layout-switcher help        # usage
make build                                # release build
make test                                 # same as swift test
scripts/build-release.sh 1.2.3            # universal signed binary in dist/*.tar.gz
scripts/render-cask.sh 1.2.3 <sha256>     # the Homebrew cask for that archive, to stdout
```

`run` and `config` take `--config <path>`. `version` prints `dev` outside a release build.

Installing the agent is two commands of the user's; nothing in the tool writes the plist or talks to launchd:

```sh
kbd-layout-switcher plist > ~/Library/LaunchAgents/kbd-layout-switcher.plist
launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/kbd-layout-switcher.plist
```

The agent belongs to the user's `gui/<uid>` domain, never `sudo`. `Bootstrap failed: 5` most likely means the agent is already loaded (`launchctl bootout gui/$(id -u)/kbd-layout-switcher` first). A plist that carries `com.apple.quarantine` gives the same error (check with `xattr -l`); one written by shell redirection doesn't get that attribute.

Releases: pushing a tag `vN.N.N` runs `.github/workflows/release.yml`. Its `release` job tests, builds the archive and publishes a GitHub release; its `tap` job downloads the published archive, renders `packaging/kbd-layout-switcher.rb.tmpl` and commits the cask to `inn0le/homebrew-tap` with the `HOMEBREW_TAP_TOKEN` secret. The template uses `@VERSION@` and `@SHA256@` as placeholders because `{{...}}` belongs to Homebrew (`{{staged_path}}`). `build-release.sh` rewrites `Version.swift` for the build and puts it back on exit.

Logs: the agent's plist sends stdout and stderr to `~/Library/Logs/kbd-layout-switcher.log`. Past 1 MB (`maxLogBytes` in `Logging.swift`) the app renames it to `.log.1` and `dup2`s a fresh file onto fds 1 and 2, so the total stays at most ~2 MB. Rotation runs only when stdout's inode matches the log file, so terminal runs never rotate it. If the log is deleted while the agent runs, the next log line starts a new file under the same name instead of writing on into the deleted one.

## Configuration

`~/.config/kbd-layout-switcher/config.json5`, or the path given with `--config`. The location is fixed: `XDG_CONFIG_HOME` is ignored, because launchd doesn't set it.

```json5
{
  // IDs from `kbd-layout-switcher keyboards`
  keyboard: { vendorID: 0x1234, productID: 0xABCD },
  // IDs from `kbd-layout-switcher sources`
  sources: {
    connected: "org.example.keyboardlayout.custom",
    disconnected: "com.apple.keylayout.Dvorak",
  },
  notifications: true,    // optional, default true
  disconnectDelay: 1.0,   // optional, default 1.0, seconds
}
```

- The format is JSON5, parsed by `JSONDecoder` with `allowsJSON5`; plain JSON works too. `ConfigTests` pins the features the example uses (comments, unquoted keys, trailing commas, hex numbers).
- IDs are numbers in `0...0xFFFF`, never strings. The layouts must be non-empty and different. `disconnectDelay` is in `0...60`.
- An unknown key is an error, so a typo never silently falls back to a default. Errors name the key by its dotted path (`keyboard.vendorID`).
- The config is never swapped into a running watcher. An edit that changes the settings makes the process exit within about 20 s; under launchd that is a restart, in a terminal `run` has to be started again.

## Architecture

- `Sources/SwitcherCore`: the decisions, with no TIS or IOKit calls (Swift 6 language mode). Everything that needs tests goes here. It also holds the small file-system pieces that are tested on temporary directories: `LogRotator`, `InstanceLock`, `loadConfig`.
- `Sources/kbd-layout-switcher`: the macOS layer. It turns events into core calls and core decisions into system calls.
  - `main.swift`: command dispatch only. It must declare no globals: globals in `main.swift` are initialized in statement order, so code in other files could read them too early. In every other file they are initialized lazily.
  - `Run.swift`: the `run` command (instance lock, waiting for a config, starting the watcher).
  - `Watcher.swift`: the `Watcher` class with IOKit events, switching and the redirect, and all of its state.
  - `Restart.swift`: `RestartWatch`, which exits the process when its executable or config is replaced.
  - `InputSources.swift` (TIS lookups), `Keyboards.swift` (IOKit lookups), `Logging.swift` (`log`, `notify`), `ConfigCommand.swift`, `PlistCommand.swift`, `Paths.swift`, `Version.swift`.
  - The target uses Swift 5 language mode: the watcher's state is touched from IOKit C callbacks and main-queue closures, and strict concurrency can't see that they all run on the main run loop.

New logic should go into the core as a pure function or value type, with the macOS layer passing system state in as arguments (as `planSwitch(targetEnabled:replacedInstalled:current:)`, `redirectTarget(order:)` and `configReport(path:load:system:)` do).

Everything runs on the main run loop (`CFRunLoopRun`). The only other scheduling is `DispatchQueue.main.asyncAfter` and two run loop `Timer`s: one every 2 s while waiting for a config, one every 10 s for the restart check.

### Non-obvious behavior

- **Commands (`parseCommand`):** there is no default command. No arguments or an unknown command prints the usage and exits with 64, so the watcher never starts by accident.
- **The agent definition (`LaunchAgent`):** `plist` writes the path the command was started with, symlinks unresolved, so after a Homebrew install the agent runs the stable link in `bin` and not a versioned directory that the next upgrade removes. Both paths in it are absolute, because launchd doesn't expand `~` and runs agents in `/`. `LaunchAgentTests` compares the output with `Tests/SwitcherCoreTests/Fixtures/agent.plist`; change the two together.
- **One instance (`InstanceLock`):** `run` takes a non-blocking `flock` on `~/.config/kbd-layout-switcher/` and writes its PID to `.pid` there. A second `run` exits with `already running as process <pid>`.
  - The directory is locked, not the config file: editors save by renaming, which would leave the lock on the old file.
  - It is always the standard directory, even with `--config`: two watchers interfere whatever configs they read.
  - The kernel drops the lock when the process exits, so nothing has to release it.
- **Waiting for a config (`ConfigWait`):** without a usable config `run` does not exit, or launchd would restart it in a loop. It looks at the file every 2 s and starts the watcher once it is valid.
  - A missing file is logged once and never notified about: that is what a fresh install looks like.
  - An invalid file is logged for each distinct problem and notified about once.
- **Self-restart (`FileWatch`, `ConfigReload`, `RestartWatch`):** every 10 s the process checks its own executable and its config file, and exits with status 0 when either has new contents. launchd (`KeepAlive`) then starts it again, at most once per 10 s.
  - The check is cheap: inode, size and modification time. Only when those differ is the file read, and SHA-256 decides, so a touch or an identical rebuild is not a change.
  - New contents count only when two checks in a row saw the same ones, so a half-written file is never acted on. A file that can't be inspected is not a change either: mid-upgrade the path may briefly not exist.
  - The executable is watched at the path the process was started with, symlinks unresolved (`_NSGetExecutablePath`): after `brew upgrade` the link in `bin` is the same path leading to a new file. Its baseline is taken at startup, before any waiting for a config, or an upgrade during the wait would go unnoticed.
  - The config's baseline is the file as it was just before it was read. Taken after the watcher has started, it could already be a newer save, and the old settings would keep running unnoticed.
  - A changed config is parsed first. Not usable: logged, notified about once, and the old settings keep running. Usable but the same settings (a comment was edited): nothing. Usable and different: exit.
  - No exit while a disconnect is waiting out `disconnectDelay`: the new process would see the keyboard gone and switch at once. The change is seen again on the next check.
- **Device detection (`ConnectionTracker`):** IOKit matching notifications filtered by vendor/product ID. One keyboard shows up as several HID interfaces, so it counts as connected while any registry entry ID is present.
  - A disconnect returns `.scheduleDisconnect`. `Watcher` calls `confirmDisconnect()` after `disconnectDelay` and cancels that on every new device event, so quick drop-and-return events cause no switch.
  - The first `drain` at startup applies the initial state with `isStartup: true`, and no success notification is shown for it.
  - If the IOKit notifications fail to register, the process exits so launchd restarts it.
- **Switching (`planSwitch`):**
  - `TISEnableInputSource` triggers a consent prompt for third-party layouts even when they are already enabled, so the utility never enables one. If the target is third-party and not enabled, `planSwitch` returns `nil` and the whole switch is skipped: nothing is selected, disabled or blocked, one line goes to the log, and no notification is shown. The user adds the layout to Input Sources themselves and reconnects the keyboard; `config` is the command that explains this state.
  - An Apple target is enabled only if it isn't already.
  - The selection moves only if the user is currently on the layout being replaced.
  - Apple layouts are really disabled. Third-party layouts are never disabled, because re-enabling them would prompt again; they are "blocked" instead. These constraints explain the asymmetry, so keep them in mind when changing this.
  - A replaced layout that isn't installed at all is neither disabled nor blocked, but the target is still switched to.
  - `carryOut` runs the plan's steps and decides their order: enable, select, and only then disable. If enabling or selecting the target fails, the replaced layout is left alone and no new block is set; otherwise a failed switch would take away the layout the user is typing in. A block left over on the target itself is lifted then (`blockAfterFailedSwitch`), or picking it by hand would bounce off. Failing only to disable the replaced layout still counts as switched: the user has the layout they need, and the leftover is logged.
- **Blocking (`redirectTarget`):** an observer on `kTISNotifySelectedKeyboardInputSourceChanged` catches selection of the blocked layout and redirects after 0.15 s. Redirecting immediately gets overridden by macOS's own in-progress switch.
  - `planSwitch` returns the blocked layout together with its fallback, which is the switch target. It is not always the `disconnected` layout: with two third-party layouts, each blocks the other in turn.
  - Normally the redirect goes to the fallback.
  - If the user came from the fallback, it moves to a neighbor of the blocked layout in Input Sources order, so cycling and Ctrl-Space can't get stuck. That order comes from `TISCreateInputSourceList`, which is assumed (but not documented) to match the menu.
  - After the 0.15 s the block is checked again: a keyboard event in between may have lifted it.
- **Stopping changes nothing:** stopping or uninstalling the tool leaves the input sources as they are at that moment. There is deliberately no cleanup on exit.
- **Notifications** use `osascript`, because a bare CLI binary can't use `UNUserNotificationCenter`. The Show button on such a notification opens a file dialog of the script runner; that was accepted as a limitation rather than going back to an `.app` bundle. The texts are in English and live in the core (`NotificationText.swift`). `notifications: false` silences the switch notifications; the one about an invalid config is always shown, since the setting can't be read then.

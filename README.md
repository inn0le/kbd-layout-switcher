# kbd-layout-switcher

A background process for macOS that swaps one keyboard layout for another while a specific keyboard is connected.

```json5
// ~/.config/kbd-layout-switcher/config.json5
{
  keyboard: { vendorID: 0x1234, productID: 0xABCD },
  sources: {
    connected: "org.example.keyboardlayout.custom",
    disconnected: "com.apple.keylayout.Dvorak",
  },
}
```

With this config the custom layout is the one you can type with while the keyboard is plugged in, and Dvorak takes its place when it is unplugged.

## Motivation

A programmable or ergonomic keyboard often needs its own layout for a language: the letters sit on other keys than on the built-in keyboard. That leaves two layouts for one language in the input menu, and at any moment only one of them is right. Cycling through input sources then stops on a layout that types the wrong characters on the keyboard in front of you.

As far as we know, macOS has no setting that ties a layout to a keyboard. kbd-layout-switcher does that for one keyboard and one pair of layouts: whichever layout of the pair doesn't fit the current keyboard is taken out of use, and if you were typing in it, the selection moves to the other one.

## Install

```console
$ brew install inn0le/tap/kbd-layout-switcher
```

It needs macOS 13 or later. Then:

1. write the config, see [Configuration](#configuration);
2. if one of the layouts is a third-party one, add it in System Settings > Keyboard > Input Sources (see [Third-party layouts are never enabled for you](#third-party-layouts-are-never-enabled-for-you));
3. set up the launchd agent, see [Running](#running).

## Configuration

The config is `~/.config/kbd-layout-switcher/config.json5`. The location is fixed, and `XDG_CONFIG_HOME` is ignored: launchd doesn't set it, so the agent and your terminal would read different files.

```console
$ mkdir -p ~/.config/kbd-layout-switcher
```

```json5
{
  // IDs from `kbd-layout-switcher keyboards`
  keyboard: { vendorID: 0x1234, productID: 0xABCD },
  // IDs from `kbd-layout-switcher sources`
  sources: {
    connected: "org.example.keyboardlayout.custom",
    disconnected: "com.apple.keylayout.Dvorak",
  },
  notifications: true,
  disconnectDelay: 1.0,
}
```

| Key | Default | |
|---|---|---|
| `keyboard.vendorID`, `keyboard.productID` | required | numbers from 0 to 0xFFFF, decimal or hex; not strings |
| `sources.connected` | required | input source ID to use while the keyboard is connected |
| `sources.disconnected` | required | input source ID to use while it is not; must differ from the other one |
| `notifications` | `true` | show a notification on each switch |
| `disconnectDelay` | `1.0` | seconds, 0 to 60: a disconnect shorter than this causes no switch |

The format is JSON5: comments, unquoted keys, single quotes, trailing commas and hex numbers are fine, and so is plain JSON. An unknown key is an error rather than ignored, so a typo doesn't silently fall back to a default. A key written twice is not caught: the parser keeps one of the two values without saying which.

`kbd-layout-switcher keyboards` prints the connected keyboards with the `keyboard` line ready to paste:

```console
$ kbd-layout-switcher keyboards
Example Keyboard (USB)
  keyboard: { vendorID: 0x1234, productID: 0xABCD },
```

`kbd-layout-switcher sources` prints every input source ID on the Mac, and `kbd-layout-switcher config` checks the result:

```console
$ kbd-layout-switcher config
Config /Users/me/.config/kbd-layout-switcher/config.json5: valid
Keyboard 0x1234:0xABCD: connected
Layout while connected: org.example.keyboardlayout.custom (enabled)
Layout while disconnected: com.apple.keylayout.Dvorak (not enabled now; it is enabled when needed)
Notifications: on
Disconnect delay: 1.0 s
```

It exits with 1 when the config is missing or invalid, a layout is not installed, or a third-party layout is not enabled.

## Running

kbd-layout-switcher is meant to run as a launchd agent that starts at login.

```console
$ mkdir -p ~/Library/LaunchAgents
$ kbd-layout-switcher plist > ~/Library/LaunchAgents/kbd-layout-switcher.plist
$ launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/kbd-layout-switcher.plist
$ launchctl print gui/$(id -u)/kbd-layout-switcher | grep -E 'state|runs'
```

The agent's stdout and stderr go to `~/Library/Logs/kbd-layout-switcher.log`. Past 1 MB the file is renamed to `kbd-layout-switcher.log.1`, replacing the previous one, so the two take at most about 2 MB.

Only one watcher runs at a time. A second `kbd-layout-switcher run` exits with `already running as process <pid>`; that includes one you start in a terminal while the agent is loaded.

## Commands

| Command | |
|---|---|
| `run [--config <path>]` | what the agent executes: watch the keyboard and switch layouts |
| `plist` | print a LaunchAgent definition to stdout; it installs and starts nothing |
| `keyboards` | list connected keyboards with their IDs |
| `sources` | list input source IDs |
| `config [--config <path>]` | check the config and the layouts it names |
| `version` | print the version |
| `help` | print the usage |

There is no default command: without arguments the usage is printed and the exit status is 64, as for any mistake on the command line.

`run` exits with 0 when it makes way for a new binary or a changed config, and with 1 when another instance is running or the keyboard notifications can't be registered.

## How it works

### Detecting the keyboard

The keyboard is recognized by its USB vendor and product ID. One keyboard shows up as several HID interfaces; it counts as connected while any of them is present.

A disconnect takes effect after `disconnectDelay`. If the keyboard is back before that, nothing is switched, so a loose cable or a hub that re-enumerates causes no flicker.

### Switching

Two things macOS does shape everything here:

- Enabling a third-party layout through the API shows a consent prompt every time, even when the layout is already enabled.
- Disabling a layout and enabling it again is therefore free for Apple's layouts and costs a prompt for third-party ones.

So the two kinds are treated differently:

- **An Apple layout** of the pair is really disabled while the other one is in use, and enabled again when its turn comes. It disappears from the input menu and comes back.
- **A third-party layout** is never disabled and never enabled. While it is the wrong one it stays in the menu but is *blocked*: selecting it moves you to the other layout of the pair a moment later.

The selection moves only if you were on the layout being replaced. If you were typing in some other layout, you stay in it.

### Third-party layouts are never enabled for you

If a third-party layout from the config is not in your Input Sources, the switch to it is skipped as a whole: nothing is selected, disabled or blocked, there is one line in the log and no notification. Add the layout in System Settings > Keyboard > Input Sources, then reconnect the keyboard. The tool acts only when the keyboard is connected or disconnected and when it starts, so it does not notice the layout being added.

`kbd-layout-switcher config` shows this state.

### Getting past a blocked layout

Selecting the blocked layout normally sends you to the other layout of the pair. If that is where you came from, you were cycling through the input sources, and going back would trap you between the two. In that case you are moved on to the layout next to the blocked one in the Input Sources order.

The redirect happens 0.15 seconds after the selection: done at once, it gets overridden by the switch macOS is still finishing.

### Notifications

A notification is shown when a switch followed the keyboard being connected or disconnected, and when a switch fails. A successful check at startup shows none; a failed one does. `notifications: false` turns them off, except the one about an invalid config.

### Stopping changes nothing

Stopping or uninstalling the tool leaves your input sources as they are at that moment: whatever is enabled stays enabled, whatever is disabled stays disabled. If an Apple layout of the pair is disabled then, enable it again in System Settings.

## Upgrading and uninstalling

After `brew upgrade` nothing has to be done. The running agent checks every 10 seconds whether its binary was replaced; once it has seen the same new file twice in a row it exits, and launchd starts the new version. `brew upgrade` leaves the agent's definition alone and does not unload it. The restart itself takes less than a second.

An edited config is picked up the same way. A change that leaves the settings as they were (a comment, the formatting) does nothing. A config that is not valid is reported in the log and with one notification, and the agent keeps running with the previous settings.

To restart the agent by hand:

```console
$ launchctl kickstart -k gui/$(id -u)/kbd-layout-switcher
```

Before `brew uninstall`, stop the agent and remove its definition:

```console
$ launchctl bootout gui/$(id -u)/kbd-layout-switcher
$ rm ~/Library/LaunchAgents/kbd-layout-switcher.plist
```

A plain `brew uninstall` is not told to touch the agent. The cask stops it only under `--zap`, because Homebrew runs the uninstall steps on every upgrade as well.

`brew uninstall --zap kbd-layout-switcher` does both for you, and also moves the config directory and the logs to the Trash. Keep a copy of your config if you mean to come back.

## Limitations and what is not verified

Everything was developed and tried on one Mac with Apple silicon, macOS 27.2, one USB keyboard, and one pair of layouts: a third-party one and an Apple one. That includes installing with Homebrew, `brew upgrade`, and `brew uninstall --zap`.

- **One keyboard and one pair of layouts.** Several keyboards or several pairs are out of scope for now.
- **Starting at login:** the agent was loaded with `launchctl bootstrap` and restarted by launchd; logging out and in again was not tried.
- **Intel Macs and macOS 13 to 26:** not verified. The release binary is universal, and the package declares macOS 13 as its minimum.
- **Two third-party layouts as the pair:** covered by tests of the decision logic only, never tried on a real system.
- **Input methods** (Japanese, Chinese and the like) instead of plain keyboard layouts: not verified.
- **Bluetooth keyboards:** not verified.
- **A wireless receiver counts as the keyboard.** The keyboard is known only by its vendor and product ID, so a dongle that stays plugged in looks like a keyboard that is always connected.
- **"Automatically switch to a document's input source".** With this macOS setting on, focusing a document that remembers the blocked layout looks the same to the tool as cycling onto it. If you were on the other layout of the pair, you would probably be moved to a neighboring layout rather than back to it. Not verified.
- **Order of the input menu.** Moving on past a blocked layout relies on macOS listing input sources in the order of the input menu. That is what we see; it is not documented.
- **Notifications are sent through `osascript`**, because a bare executable can't use the notification API. They don't carry the tool's name, and the Show button on one opens a file-selection dialog of the script runner instead of anything useful.
- **The binary is signed ad hoc and not notarized.** The Homebrew cask removes the quarantine attribute after installation, and the installed binary started without a Gatekeeper prompt. A binary downloaded by hand from the releases page keeps the attribute.

## License

[WTFPL](LICENSE).

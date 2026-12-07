# kbd-layout-switcher

A background process for macOS that swaps one keyboard layout for another while a specific keyboard is connected.

A programmable or ergonomic keyboard often needs its own layout for a language. That leaves two layouts for one language in the input menu, and only one of them is right for the keyboard in front of you. As far as we know, macOS has no setting that ties a layout to a keyboard. kbd-layout-switcher does that for one keyboard and one pair of layouts.

## Setup

It needs macOS 13 or later.

1. Install it:

   ```console
   $ brew install inn0le/tap/kbd-layout-switcher
   ```

2. Find the IDs of your keyboard and of the two layouts:

   ```console
   $ kbd-layout-switcher keyboards
   Example Keyboard (USB)
     keyboard: { vendorID: 0x1234, productID: 0xABCD },
   $ kbd-layout-switcher sources
   ```

3. Put them into `~/.config/kbd-layout-switcher/config.json5` (create the directory first):

   ```json5
   {
     keyboard: { vendorID: 0x1234, productID: 0xABCD },
     sources: {
       connected: "org.example.keyboardlayout.custom",  // while the keyboard is plugged in
       disconnected: "com.apple.keylayout.Dvorak",      // while it is not
     },
   }
   ```

4. If one of the layouts is a third-party one, add it in System Settings > Keyboard > Input Sources. The tool never does this for you, because macOS would show a consent prompt every time.

5. Check the result:

   ```console
   $ kbd-layout-switcher config
   ```

6. Set it up as a launchd agent, so that it starts at login:

   ```console
   $ mkdir -p ~/Library/LaunchAgents
   $ kbd-layout-switcher plist > ~/Library/LaunchAgents/kbd-layout-switcher.plist
   $ launchctl bootstrap gui/$(id -u) ~/Library/LaunchAgents/kbd-layout-switcher.plist
   ```

## What to expect

- When the keyboard is connected or disconnected, the layout that doesn't fit is taken out of use. If you were typing in it, you are moved to the other layout of the pair. If you were in any other layout, you stay in it.
- An Apple layout disappears from the input menu while it is the wrong one, and comes back later. A third-party layout stays in the menu, but selecting it moves you to another layout a moment later.
- A disconnect shorter than a second causes no switch, so a loose cable is not a problem. `disconnectDelay` in the config changes that time.
- Each switch shows a notification. `notifications: false` in the config turns them off.
- An edited config and a `brew upgrade` are picked up without a restart, within about 20 seconds.
- The log is `~/Library/Logs/kbd-layout-switcher.log`. It takes at most about 2 MB.
- Stopping or uninstalling the tool leaves your input sources as they are at that moment. If an Apple layout of the pair is disabled then, enable it again in System Settings.

## Uninstall

```console
$ launchctl bootout gui/$(id -u)/kbd-layout-switcher
$ rm ~/Library/LaunchAgents/kbd-layout-switcher.plist
$ brew uninstall kbd-layout-switcher
```

`brew uninstall --zap kbd-layout-switcher` does all of this, and also moves the config and the logs to the Trash.

## Limitations

- One keyboard and one pair of layouts.
- The keyboard is known only by its USB vendor and product ID, so a wireless receiver that stays plugged in looks like a keyboard that is always connected.
- Notifications don't carry the tool's name, and their Show button opens a useless file dialog.
- Everything was tried on one Mac only: Apple silicon, one USB keyboard, a third-party layout paired with an Apple one. Intel Macs, Bluetooth keyboards and input methods are not verified.

[docs/details.md](docs/details.md) has the rest: every config key and command, how switching works, upgrading, and the full list of what is not verified.

## License

[WTFPL](LICENSE).

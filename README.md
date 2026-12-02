# DockSwitch

A native macOS app to save several Docks and switch between them. A saved Dock holds its apps, folders and spacers, and its settings, such as size, magnification, position and auto-hide.

![The DockSwitch window, with a list of saved Docks, a preview, and the items and settings of one Dock](docs/screenshot.jpg)

- Switch from the window, the menu bar, or a round glass button in the bottom-right corner of the desktop.
- See a Liquid Glass preview of each Dock, and edit its items and settings.
- Keep a small or regular spacer between pinned apps and apps that are only open.
- Changes you make directly in the Dock show up in the saved Dock that's in use within a few seconds.
- New Docks get their own color and a fun name.

## Install

There's no download yet, so you build it yourself. You need macOS 26 or later and the full Xcode app (a version that builds Swift tools 6.2 packages and compiles Icon Composer icons). It has only been run on macOS 27.

```bash
git clone https://github.com/schependom/DockSwitch.git
cd DockSwitch
./build.sh --install
open /Applications/DockSwitch.app
```

`./build.sh` without `--install` only builds `build/DockSwitch.app`. To update, pull and run `./build.sh --install` again. The app is signed with your Apple Development certificate if you have one; otherwise it's signed ad hoc, and macOS may ask for permissions again after an update.

## Good to know

- On first launch, the current Dock is saved as "My Dock".
- Switching restarts the Dock, so it disappears for a moment.
- It runs in the background and, once run from `/Applications`, opens at login. You can turn off opening at login, hide the glass button, or quit from the menu bar panel. Its Dock icon shows only while the editor window is open.
- Saved Docks are kept in `~/Library/Application Support/DockSwitch`, so updating the app doesn't touch them.
- The Dock is backed up before every switch, in the `Backups` folder there. To restore one, choose "From Backup…" in the + menu, then switch to it.

## Development

Run the tests with `swift test`. To try the app without touching the real Dock, quit any running copy, then:

```bash
./build.sh
defaults export com.apple.dock - | defaults import be.visco.dockswitch.scratch -
open -n build/DockSwitch.app --args -DockDomain be.visco.dockswitch.scratch -DataFolder /tmp/dockswitch
```

`Sources/DockCore` reads, writes and stores Docks. `Sources/DockSwitch` is the app. The icon is `Support/AppIcon.icon`; edit it in Icon Composer.

See [CONTRIBUTING.md](CONTRIBUTING.md) to contribute, and [SECURITY.md](SECURITY.md) to report a vulnerability.

## License

[MIT](LICENSE)

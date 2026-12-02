# DockSwitch

Native macOS app that saves several Docks and switches between them. See `README.md` for what it does and how to install it.

## Commands

- `swift test`: run the tests. They use a throwaway preferences domain and never touch the real Dock.
- `./build.sh`: build `build/DockSwitch.app`. Needs full Xcode, because `actool` compiles the icon.
- `./build.sh --install`: also replace `/Applications/DockSwitch.app`. Ask first, unless the person has said otherwise.

To see a change running, use the `run-dockswitch` skill. It doesn't touch the real Dock or the saved Docks.

## Never

- Switch, write or restart the real Dock to test something, unless the person asked for that.
- Edit or delete `~/Library/Application Support/DockSwitch`. It holds people's saved Docks and backups.
- Run a build without `-DataFolder` for testing. It would share that folder with the installed app.
- Commit a real Dock, `docks.json`, wallpaper, or screenshot of someone's own apps. Use system apps in examples.
- Commit CLAUDE.local.md, certificates or signing identities. `build.sh` finds the identity in the keychain.

## Layout

- `Sources/DockCore`: the model and logic, without UI. Put testable logic here.
  - `DockTile`: one item. It keeps its raw plist, including keys we don't know; don't rebuild tiles from fields.
  - `DockContents`: settings plus items, what they compare equal on, and `managedKeys`, the only keys we write.
  - `DockPreferences`: reads and writes the preferences domain, and restarts the Dock.
  - `DockStore`: saved Docks, switching, syncing, backups, files.
  - `DockNaming`: colors and names for new Docks.
- `Sources/DockSwitch`: the SwiftUI/AppKit app. This target is MainActor by default.
- `Support`: `Info.plist` and `AppIcon.icon` (edit in Icon Composer).

## How it works, and why

- **Switching:** back up, write, `killall Dock`, read back. A quitting Dock can overwrite the new values with its own, so `apply` checks and retries once.
- **Baseline:** what the Dock and the active profile last agreed on. It tells edits made in the app from edits made in the Dock; on a conflict in the settings, apps or folders, the app's edits win for that part. It's nil during a switch, so an interrupted switch can't copy one Dock into another profile. Keep that.
- **Following the Dock:** polls about every 1.5 s, and waits for two equal readings.
- **`trailingSpace`** (setting "Space after last app") is stored as a spacer at the end of the Dock's apps.
- **`docks.json`:** decode leniently, since older and newer versions share it. Never save over a file that couldn't be opened or read.
- **One copy only:** two would overwrite each other's data. The guard is off when `-DataFolder` is given. On SIGTERM the app saves and quits, which `build.sh --install` relies on.
- **Wallpaper** is copied once into the data folder and refreshed by hand, because reading it can trigger a permission prompt each time.
- **Signing:** a stable identity keeps permissions across updates; ad hoc signing doesn't.
- **Background app:** `LSUIElement`, and `.regular` only while the editor window is open.
- **Login item:** enabled on the first run from `/Applications` only. After that it's the person's choice.
- **Desktop switcher:** an `NSPanel` whose glass is drawn from one animated progress value. Separate animations for size and position made it drift; keep it short and without bounce.

## Changes

- Add a test in `Tests/DockCoreTests` for changed `DockCore` behavior, and run `swift test`.
- Keep it macOS 26 compatible, without dependencies. CI builds with Xcode 26.
- Update `README.md` when behavior changes, and this file when a reason above does.
- The app has no network access code. Adding any needs discussion first.

---
name: run-dockdrobe
description: Run a build of Dockdrobe safely to see, try or screenshot a change, without touching the real Dock, the saved Docks or the installed app. Use whenever the app has to be launched for checking something.
---

# Run Dockdrobe safely

The copy gets its own bundle ID, preferences domain and data folder. It can be open next to the installed app.

1. Build, and make the test copy:

   ```bash
   ./build.sh
   T=$(mktemp -d)
   ditto build/Dockdrobe.app "$T/DockdrobeTest.app"
   rm -rf build/Dockdrobe.app
   plutil -replace CFBundleIdentifier -string be.visco.dockdrobe.testcopy "$T/DockdrobeTest.app/Contents/Info.plist"
   plutil -replace CFBundleName -string DockdrobeTest "$T/DockdrobeTest.app/Contents/Info.plist"
   codesign --force --sign - "$T/DockdrobeTest.app"
   echo "$T"
   ```

2. Copy the Dock into the scratch domain (this only reads the real one) and launch. Shell variables may not survive between calls, so set `T` to the path printed above:

   ```bash
   defaults export com.apple.dock - | defaults import be.visco.dockdrobe.scratch -
   open -n "$T/DockdrobeTest.app" --args -DockDomain be.visco.dockdrobe.scratch -DataFolder "$T/data" -wallpaperAttempted YES
   ```

   All arguments are required. `-wallpaperAttempted YES` avoids a permission prompt for the wallpaper. Switching then only writes the scratch domain, and the real Dock isn't restarted.

3. Check the change in the window, the menu bar panel, or the glass button in the bottom-right corner. The installed app has the same menu bar icon and button, so make sure it's the test copy you use. For a screenshot to publish, import a Dock with only system apps in step 2 instead.

4. Clean up, also when something failed:

   ```bash
   pkill -f "DockDomain be.visco.dockdrobe.scratch"
   defaults delete be.visco.dockdrobe.scratch
   defaults delete be.visco.dockdrobe.testcopy
   rm -rf "$T"
   ```

Not covered this way: restarting the real Dock, and opening at login. Those need the installed app and the person's go-ahead.

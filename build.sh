#!/bin/bash
# Builds build/DockSwitch.app. Pass --install to copy it to /Applications too.
set -euo pipefail
cd "$(dirname "$0")"

swift build -c release
app=build/DockSwitch.app
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$(swift build -c release --show-bin-path)/DockSwitch" "$app/Contents/MacOS/"
cp Support/Info.plist "$app/Contents/"

# The Liquid Glass icon; edit Support/AppIcon.icon in Icon Composer.
xcrun actool Support/AppIcon.icon --compile "$app/Contents/Resources" --app-icon AppIcon \
    --platform macosx --minimum-deployment-target 26.0 \
    --output-partial-info-plist build/icon-info.plist >/dev/null

# A stable identity lets macOS keep permissions across updates. Ad hoc works, but asks again.
identity=$(security find-identity -v -p codesigning | awk '/Apple Development/ {print $2; exit}')
codesign --force --sign "${identity:--}" "$app"
echo "Built $PWD/$app"

if [[ "${1:-}" == "--install" ]]; then
    installed=/Applications/DockSwitch.app
    # Also a copy opened straight from the build folder; it shares the same saved Docks.
    pattern="^($installed|$PWD/$app)/Contents/MacOS/DockSwitch"
    was_running=false
    if pkill -f "$pattern"; then
        was_running=true
        # Give it time to save; never replace it while it's running.
        for _ in {1..50}; do pgrep -f "$pattern" >/dev/null || break; sleep 0.2; done
        if pgrep -f "$pattern" >/dev/null; then
            echo "DockSwitch didn't quit. Quit it, then run this again." >&2
            exit 1
        fi
    fi

    # Saved Docks live outside the app, so installing leaves them alone. Keep a copy regardless.
    data="$HOME/Library/Application Support/DockSwitch"
    if [[ -f "$data/docks.json" ]]; then
        mkdir -p "$data/Backups"
        cp "$data/docks.json" "$data/Backups/docks-before-update-$(date +%Y-%m-%d-%H%M%S).json"
        # Keep the latest ten.
        ls -t "$data/Backups"/docks-before-update-*.json | tail -n +11 | while read -r old; do rm "$old"; done
    fi

    rm -rf "$installed"
    ditto "$app" "$installed"
    rm -rf "$app"  # Otherwise Spotlight finds two.
    echo "Installed $installed"
    if $was_running; then open "$installed"; fi
fi

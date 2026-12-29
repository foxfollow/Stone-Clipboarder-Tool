#!/bin/bash
# Signs a built app the way it is released: ad hoc (no Developer ID), with
# the hardened runtime, and checks the result.
#
#   scripts/sign-adhoc.sh path/to/StoneClipboarderTool.app
#
# Used by .github/workflows/release.yml and `make install`, so both ship the
# same profile:
#   - Hardened runtime: other processes can't inject a library through DYLD_*
#     variables or attach a debugger to read the unlocked Passwords.
#   - One entitlement, disable-library-validation: an ad-hoc signature has no
#     team, so without it the app couldn't load its own Sparkle.framework.
#   - No App Sandbox, on purpose: it would move the data of every installed
#     copy into a container (AGENTS.md, "Sandbox differs between builds").
set -euo pipefail

APP=${1:?usage: sign-adhoc.sh path/to/App.app}
ENTITLEMENTS="$(cd "$(dirname "$0")/.." && pwd)/StoneClipboarderTool/Release.entitlements"
SPARKLE="$APP/Contents/Frameworks/Sparkle.framework"

fail() { echo "error: $*" >&2; exit 1; }
sign() { codesign --force --sign - --options runtime "$@"; }

# Inside out. Sparkle's helpers get the runtime but not the entitlement:
# they load no library of ours.
sign "$SPARKLE/Versions/B/XPCServices/Installer.xpc"
sign --preserve-metadata=entitlements "$SPARKLE/Versions/B/XPCServices/Downloader.xpc"
sign "$SPARKLE/Versions/B/Autoupdate"
sign "$SPARKLE/Versions/B/Updater.app"
sign "$SPARKLE"
sign --entitlements "$ENTITLEMENTS" "$APP"

codesign --verify --deep --strict "$APP"
for code in "$APP" "$SPARKLE/Versions/B/Autoupdate" "$SPARKLE/Versions/B/Updater.app"; do
    info=$(codesign -dv "$code" 2>&1)
    [[ "$info" == *flags=*runtime* ]] || fail "no hardened runtime on $code"
done
entitlements=$(codesign -d --entitlements - --xml "$APP" 2>/dev/null | plutil -convert json -o - -)
[[ "$entitlements" == '{"com.apple.security.cs.disable-library-validation":true}' ]] ||
    fail "unexpected entitlements: $entitlements"
echo "Signed ad hoc with the hardened runtime: $APP"

#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mode="${1:---local}"
if [[ "$mode" == --release ]]; then
  : "${LSO_TEAM_ID:?Specify the confirmed LSO team ID}" "${LSO_INSTALLER_IDENTITY:?Specify the full Developer ID Installer identity}"
  [[ "$LSO_INSTALLER_IDENTITY" == "Developer ID Installer: "*" ($LSO_TEAM_ID)" ]] || {
    echo "Installer signing identity must match the LSO team." >&2
    exit 1
  }
fi
Scripts/build.sh "$mode"
stage=$(mktemp -d "$PWD/build/package.XXXXXXXX")
trap 'rm -rf "$stage"' EXIT
mkdir "$stage/root" "$stage/scripts"
cat > "$stage/scripts/postinstall" <<'POSTINSTALL'
#!/bin/sh
# Installer runs as root. Only launch into the current desktop on the boot volume.
[ "${3:-}" = "/" ] || exit 0
app=/Applications/HotModel.app
[ -d "$app" ] || exit 0
uid=$(/usr/bin/stat -f '%u' /dev/console) || exit 0
case "$uid" in ''|*[!0-9]*|0) exit 0 ;; esac
[ "$uid" -ge 501 ] || exit 0
/bin/launchctl print "gui/$uid" >/dev/null 2>&1 || exit 0
# A failed launch should not turn a completed installation into an install error.
/bin/launchctl asuser "$uid" /usr/bin/sudo -H -u "#$uid" /usr/bin/open "$app" ||
  echo "HotModel installed. Open it from Applications to finish setup." >&2
exit 0
POSTINSTALL
chmod 755 "$stage/scripts/postinstall"
ditto build/HotModel.app "$stage/root/HotModel.app"
version=$(plutil -extract CFBundleShortVersionString raw build/HotModel.app/Contents/Info.plist)
pkgbuild --analyze --root "$stage/root" "$stage/components.plist"
# Do not redirect installation to a development copy elsewhere on the Mac.
plutil -replace 0.BundleIsRelocatable -bool NO "$stage/components.plist"
pkgbuild --root "$stage/root" --component-plist "$stage/components.plist" --install-location /Applications \
  --scripts "$stage/scripts" --identifier codes.lonestar.hotmodel.pkg --version "$version" --ownership recommended "$stage/component.pkg"
if [[ "$mode" == --release ]]; then
  productbuild --package "$stage/component.pkg" --sign "$LSO_INSTALLER_IDENTITY" --timestamp "$stage/HotModel.pkg"
  report=$(pkgutil --check-signature "$stage/HotModel.pkg")
  grep -F "1. $LSO_INSTALLER_IDENTITY" <<< "$report"
else
  productbuild --package "$stage/component.pkg" "$stage/HotModel.pkg"
  echo "Local development only. Installer is unsigned and application uses ad hoc signing."
fi
mv "$stage/HotModel.pkg" build/HotModel.pkg
echo "$PWD/build/HotModel.pkg"

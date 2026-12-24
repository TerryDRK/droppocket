#!/bin/bash
set -euo pipefail

app=${1:?Expected the Release app path}
output=${2:?Expected the disk image path}
staging=$(mktemp -d "${TMPDIR:-/tmp}/DropPocket.XXXXXXXX")
trap 'rm -rf "$staging"' EXIT

mkdir "$staging/volume"
ditto "$app" "$staging/volume/DropPocket.app"
ln -s /Applications "$staging/volume/Applications"
hdiutil create -volname DropPocket -srcfolder "$staging/volume" -format UDZO "$staging/DropPocket.dmg"
hdiutil verify "$staging/DropPocket.dmg"
mv -f "$staging/DropPocket.dmg" "$output"

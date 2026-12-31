#!/bin/sh
# Builds dist/YHPCoop.zip, laid out to unzip into the game's Win64 folder.
set -e
cd "$(dirname "$0")/.."
d=$(mktemp -d); trap 'rm -rf "$d"' EXIT
mkdir -p "$d/ue4ss/Mods" dist
cp -r mod/YHPCoop "$d/ue4ss/Mods/"
cp package/*.bat "$d/"; cp package/THIRD-PARTY-LICENSES.txt "$d/YHPCoop-licenses.txt"; cp README.md "$d/YHPCoop-README.md"
(cd helper && GOOS=windows GOARCH=amd64 CGO_ENABLED=0 go build -trimpath -ldflags="-s -w" -o "$d/yhpcoop.exe" .)
rm -f dist/YHPCoop.zip; (cd "$d" && zip -qr - .) > dist/YHPCoop.zip

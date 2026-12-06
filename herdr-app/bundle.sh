#!/usr/bin/env bash
# Packs the app bundle a release ships for one platform: what the Herdr app
# install needs, with a prebuilt binary, so no clone and no Rust toolchain.
#
#   herdr-app/bundle.sh <herdr-gitview binary> <target> <out dir>
#
# Writes <out dir>/herdr-gitview-app-<target>.tar.gz and its .sha256. Inside,
# one folder laid out like this repo (bin/herdr-gitview[.exe],
# herdr-app/install.sh, keys.json, mods/), so its binary's `app-install`
# finds the mods above it as in a clone. The root install.sh and install.ps1
# download it and run that.
set -euo pipefail
[ $# -eq 3 ] || { sed -n '5p' "$0" >&2; exit 2; }
binary=$1 target=$2 out=$3
repo=$(cd "$(dirname "$0")/.." && pwd)
name=herdr-gitview-app-$target
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
b=$work/$name
mkdir -p "$b/bin" "$b/herdr-app/mods"
case $binary in *.exe) exe=.exe ;; *) exe= ;; esac
cp "$binary" "$b/bin/herdr-gitview$exe" && chmod +x "$b/bin/herdr-gitview$exe"
cp "$repo/herdr-app/install.sh" "$repo/herdr-app/keys.json" "$b/herdr-app/"
# The mods as git has them: a shared file is a symlink (mode 120000) whose
# blob names its target, which is copied in its place. Read from git, not
# the disk, so a Windows checkout that wrote links as text packs the same.
git -C "$repo" ls-files -s -- herdr-app/mods | while read -r mode _ _ path; do
  dest=$b/$path
  mkdir -p "$(dirname "$dest")"
  if [ "$mode" = 120000 ]; then
    target=$(git -C "$repo" cat-file blob ":$path")
    cp "$repo/$(dirname "$path")/$target" "$dest"
  else
    cp "$repo/$path" "$dest"
  fi
done
mkdir -p "$out"
out=$(cd "$out" && pwd)
(cd "$work" && tar -czf "$out/$name.tar.gz" "$name")
# shasum (macOS), else sha256sum (Linux, Git for Windows).
if command -v shasum >/dev/null 2>&1; then sum() { shasum -a 256 "$@"; }; else sum() { sha256sum "$@"; }; fi
(cd "$out" && sum "$name.tar.gz" >"$name.tar.gz.sha256")
echo "$out/$name.tar.gz"

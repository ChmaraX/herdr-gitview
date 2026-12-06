#!/bin/sh
# Install gitview into the Herdr desktop app (herdr-app ≥ 0.1.11):
#
#   herdr-app/install.sh [--uninstall] [--home DIR] [--app-bin PATH] [--binary PATH]
#
# It builds the release binary (cargo build --release) and runs
# `herdr-gitview app-install`, which does the install on every OS (see
# src/appinstall.rs and RECIPE.md for what it changes). --binary PATH runs
# that prebuilt binary's instead (the release bundle's: the root install.sh
# passes it; $GITVIEW_BIN does the same; an uninstall without cargo runs the
# installed one). Running it again upgrades in
# place. The app must be open for the install; the uninstall doesn't need
# it.
#
# The herdr TUI plugin (herdr-plugin.toml, herdr/) is separate and untouched.
set -eu
root=$(cd "$(dirname "$0")/.." && pwd)
binary=${GITVIEW_BIN:-}
for arg in "$@"; do
  shift
  if [ "$binary" = --next ]; then binary=$arg; continue; fi
  if [ "$arg" = --binary ]; then binary=--next; continue; fi
  set -- "$@" "$arg"
done
[ "$binary" != --next ] || { echo "gitview: --binary needs a path" >&2; exit 1; }
installed=${HERDR_APP_HOME:-$HOME/.config/herdr-app}/mods/gitview/bin/herdr-gitview
case " $* " in
  *" --uninstall "*) [ -n "$binary" ] || command -v cargo >/dev/null 2>&1 || [ ! -x "$installed" ] || binary=$installed ;;
esac
if [ -z "$binary" ]; then
  command -v cargo >/dev/null 2>&1 || { echo "gitview: cargo not found (https://rustup.rs), or pass --binary" >&2; exit 1; }
  echo "gitview: building (cargo build --release)…"
  (cd "$root" && cargo build --release --quiet)
  binary=$root/target/release/herdr-gitview
fi
[ -x "$binary" ] || { echo "gitview: no binary at $binary" >&2; exit 1; }
exec "$binary" app-install --source "$root" "$@"

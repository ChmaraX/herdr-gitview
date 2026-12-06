// Paths on Windows, where the app, git and nvim name one file C:\x, \\?\C:\x,
// c:/x or a mix. Ported from herdr-nvim's path.js (only what gitview uses).
// Shared by the gitview mods (the other folders link to this file; install
// copies it).
//
// macOS and Linux paths pass through unchanged: there "\" may be in a name,
// and a volume may be case-sensitive.

import { window } from "herdr";

export const windows = () => window()?.platform === "windows";

// One form for a path wherever it came from: "/" between names, an
// upper-case drive, no `\\?\` prefix (the app's watchFolder adds it).
export function canonical(path) {
  if (!path || !windows()) return path;
  return path
    .replace(/^\\\\\?\\UNC\\/i, "\\\\")
    .replace(/^\\\\\?\\/, "")
    .replace(/\\/g, "/")
    .replace(/^[a-z]:/, (d) => d.toUpperCase());
}

// What two canonical paths are compared by: Windows names compare case
// aside.
export function key(path) {
  return windows() ? path.toLowerCase() : path;
}

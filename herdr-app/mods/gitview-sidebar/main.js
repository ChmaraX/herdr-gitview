// cmd-shift-g: open or close gitview in this tab, by showing or hiding the
// Changes panel showing it (the panel is the sidebar): what the tab bar's
// Changes button runs (`layout.select {stack, child}` + `layout.show
// {id}`), or `layout.hide` when it already shows gitview; then the list
// takes the keyboard. The list opens gitview in the tab when the panel
// shows there, and closes it (its diff pane, nvim, an editor) when it
// hides, whichever way that happened (placement.js panelRule). Bound in
// keys.json as "mod.open:gitview-sidebar"; draws nothing.

import { View, div } from "gpui-kit";
import { focused, notify } from "herdr";
import { run } from "./telemetry.js";
import { appCli } from "./engine.js";
import { oneShot } from "./modkit.js"; // links to ../gitview (install copies them)
import { diffPane, panelState } from "./layout.js";

export default class GitviewPanel extends View {
  init(_props, cx) {
    oneShot(cx, async (cx) => {
      // A question of gitview's is open (a discard's confirm, the editor's
      // unsaved changes): it answers first, as v1's modal took every key.
      const open = (await appCli(["status"]))?.overlays ?? [];
      if (open.includes("confirm") || open.includes("gitview-ask")) return;
      const p = panelState();
      if (!p) return notify({ title: "gitview", body: "This layout has no gitview Changes panel (run gitview's install.sh).", level: "warning" });
      if (p.shown) {
        // The tab's diff pane goes with it at once, and the list hears of
        // the hide (it closes gitview there: nvim, an editor): hidden, it
        // would see it only on its next look, maybe after a show.
        const tab = focused()?.tab;
        const dp = diffPane(tab);
        if (dp) run("pane.close", { pane: dp.pane });
        if (tab) run(`gitview.hidden:${tab}`);
        return run("layout.hide", { id: p.panel });
      }
      if (p.stack) run("layout.select", { stack: p.stack, child: p.slot });
      run("layout.show", { id: p.panel });
      await cx.sleep(150); // the list hears commands once it's drawn
      run("gitview.focus:panel");
    }, "gitview-sidebar");
  }

  render() {
    return div();
  }
}

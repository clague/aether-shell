// Pure-function checks for services/workspacerules.js.
// Run by tools/verify.sh: QT_QPA_PLATFORM=offscreen /usr/lib/qt6/bin/qml tests/workspace-rules.qml
import QtQuick
import "../services/workspacerules.js" as WorkspaceRules

Item {
    id: root

    property bool failed: false

    function check(name, got, want) {
        if (JSON.stringify(got) !== JSON.stringify(want)) {
            console.error("workspace-rules: " + name + " got " + JSON.stringify(got) + ", want " + JSON.stringify(want));
            root.failed = true;
        }
    }

    Component.onCompleted: {
        try {
            const mons = [
                {
                    id: 1,
                    name: "HDMI-A-1",
                    description: "External"
                },
                {
                    id: 0,
                    name: "eDP-1",
                    description: "Laptop"
                }
            ];

            const blocks = WorkspaceRules.buildRules(mons, 0, 5, true, 4);
            check("dedicated blocks rule count", blocks.batch.length, 5 + 5 + 1);
            check("dedicated blocks first monitor", blocks.batch[0], 'eval hl.workspace_rule({ workspace = "1", monitor = "desc:Laptop", default = true, persistent = true })');
            check("dedicated blocks second monitor", blocks.batch[5], 'eval hl.workspace_rule({ workspace = "6", monitor = "desc:External", default = true, persistent = true })');
            check("dedicated blocks non-default", blocks.batch[1], 'eval hl.workspace_rule({ workspace = "2", monitor = "desc:Laptop", default = false, persistent = false })');

            const shared = WorkspaceRules.buildRules(mons, 1, 5, true, 4);
            check("shared pool count", shared.batch.length, 10 + 1);
            check("shared pool has no monitor lock", shared.batch[9], 'eval hl.workspace_rule({ workspace = "10", monitor = "" })');

            const inter = WorkspaceRules.buildRules(mons, 2, 5, true, 4);
            check("interleaved odd on first", inter.batch[0], 'eval hl.workspace_rule({ workspace = "1", monitor = "desc:Laptop", default = true, persistent = true })');
            check("interleaved even on second", inter.batch[1], 'eval hl.workspace_rule({ workspace = "2", monitor = "desc:External", default = true, persistent = true })');
            check("interleaved later not default", inter.batch[2], 'eval hl.workspace_rule({ workspace = "3", monitor = "desc:Laptop", default = false, persistent = false })');

            const primary = WorkspaceRules.buildRules(mons, 3, 5, false, 3);
            check("primary-only count", primary.batch.length, 5 + 1 + 1);
            check("primary-only secondary slot", primary.batch[5], 'eval hl.workspace_rule({ workspace = "6", monitor = "desc:External", default = true, persistent = true })');
            check("gesture disabled target", primary.lua.includes("local target = false"), true);
            check("gesture disabled keeps unset path", primary.lua.includes('action = "unset"'), true);

            const three = WorkspaceRules.buildRules(mons, 0, 5, true, 3);
            check("gesture three-finger target", three.lua.includes("local target = 3"), true);

            check("nav scope 0 prev", WorkspaceRules.navTarget(0, false), "r-1");
            check("nav scope 1 next", WorkspaceRules.navTarget(1, true), "m+1");
            check("nav scope 2 prev", WorkspaceRules.navTarget(2, false), "e-1");
            check("nav scope fallback", WorkspaceRules.navTarget(9, true), "r+1");
        } catch (e) {
            console.error("workspace-rules: " + e);
            root.failed = true;
        }
        console.log(root.failed ? "workspace-rules: FAILED" : "workspace-rules: PASS");
        Qt.exit(root.failed ? 1 : 0);
    }
}

#!/usr/bin/env python3
"""Unit & integration tests for Pailabs Python CLI and QML codegen."""

from __future__ import annotations

import json
import os
import stat
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

SCRIPT_DIR = Path(__file__).resolve().parent
CLI_PATH = SCRIPT_DIR / "pailabs-cli.py"
if str(SCRIPT_DIR) not in sys.path:
    sys.path.insert(0, str(SCRIPT_DIR))

import pailabs_codegen as codegen  # noqa: E402


class PailabsTestBase(unittest.TestCase):
    def setUp(self) -> None:
        self._tmp = tempfile.TemporaryDirectory(prefix="pailabs-test-")
        self.tmp_root = Path(self._tmp.name)
        self.cfg_dir = self.tmp_root / "config"
        self.rt_dir = self.tmp_root / "runtime"
        self.export_dir = self.tmp_root / "export"
        self.backend_dir = self.tmp_root / "user-backend"
        self.cfg_dir.mkdir(parents=True)
        self.rt_dir.mkdir(parents=True)
        self.export_dir.mkdir(parents=True)
        self.backend_dir.mkdir(parents=True)
        self.env = os.environ.copy()
        self.env["PAILABS_CONFIG_DIR"] = str(self.cfg_dir)
        self.env["PAILABS_RUNTIME_DIR"] = str(self.rt_dir)

    def tearDown(self) -> None:
        self._tmp.cleanup()

    def run_cli(self, *args: str, stdin_data: str | None = None) -> tuple[int, dict]:
        proc = subprocess.run(
            [sys.executable, str(CLI_PATH), *args],
            input=stdin_data,
            text=True,
            capture_output=True,
            env=self.env,
            timeout=20,
        )
        payload = json.loads((proc.stdout or "{}").strip() or "{}")
        return proc.returncode, payload


class TestCodegenAndParser(unittest.TestCase):
    def test_validate_ids(self) -> None:
        self.assertTrue(codegen.is_valid_module_id("my-tool_01"))
        self.assertFalse(codegen.is_valid_module_id(""))
        self.assertFalse(codegen.is_valid_module_id("BadCaps"))
        self.assertFalse(codegen.is_valid_module_id("settings"))
        self.assertFalse(codegen.is_valid_module_id("pailabs"))
        self.assertFalse(codegen.is_valid_module_id("../escape"))

    def test_parse_and_lint_custom_qml(self) -> None:
        src = """pragma Singleton
import QtQuick
import qs.services
Item {
    property string label: "Load"
    property real level: 0.75
    property bool active: true
    property int count: 4
    Rectangle {
        property string nestedIgnore: "nope"
        color: "#ffffff"
    }
}
"""
        props = codegen.parse_qml_properties(src)
        self.assertEqual([p["name"] for p in props], ["label", "level", "active", "count"])
        self.assertEqual(props[0]["defaultValue"], "Load")
        self.assertEqual(props[1]["defaultValue"], 0.75)
        self.assertIs(props[2]["defaultValue"], True)
        self.assertEqual(props[3]["defaultValue"], 4)
        warnings = codegen.lint_custom_qml(src)
        self.assertEqual(len(warnings), 3)

    def test_generate_all_frames_components_and_actions(self) -> None:
        project = {
            "meta": {
                "id": "kitchen-sink",
                "name": "Kitchen Sink",
                "version": "1.2.0",
                "description": "Tests every node type.",
                "category": "Developer",
                "icon": "code",
                "keywords": "test",
            },
            "island": {"attachable": True, "detachable": True, "preferredWidth": 920, "preferredHeight": 626},
            "layout": {"sharedSidebar": True, "sidebarCompact": True, "sidebarTitle": "Sink"},
            "state": [
                {"key": "msg", "type": "string", "defaultValue": "hi", "persist": True},
                {"key": "pct", "type": "real", "defaultValue": 0.4, "persist": False},
                {"key": "flag", "type": "bool", "defaultValue": False, "persist": False},
            ],
            "pages": [
                {
                    "id": "home",
                    "title": "Home",
                    "icon": "home",
                    "kind": "screen",
                    "root": {
                        "id": "r1",
                        "kind": "frame",
                        "type": "column",
                        "children": [
                            {"id": "c_h", "kind": "component", "type": "heading", "props": {"text": "Title"}},
                            {"id": "c_t", "kind": "component", "type": "text", "props": {"text": "Val: {{state.msg}}", "mono": True}},
                            {"id": "c_sl", "kind": "component", "type": "sectionLabel", "props": {"text": "Section"}},
                            {"id": "c_ic", "kind": "component", "type": "icon", "props": {"iconName": "terminal"}},
                            {"id": "c_pb", "kind": "component", "type": "progressBar", "bindings": {"value": "pct"}},
                            {"id": "c_dv", "kind": "component", "type": "divider"},
                            {"id": "c_sp", "kind": "component", "type": "spacer"},
                            {
                                "id": "f_row",
                                "kind": "frame",
                                "type": "row",
                                "children": [
                                    {
                                        "id": "c_btn",
                                        "kind": "component",
                                        "type": "button",
                                        "props": {"text": "Run", "variant": "primary"},
                                        "events": {
                                            "onClicked": [
                                                {"type": "run_cli", "command": "{{backendDir}}/run.sh", "args": ["{{state.msg}}"], "parseMode": "json"},
                                                {"type": "open_modal", "pageId": "dlg"},
                                                {"type": "api_status", "text": "Done", "tone": "ok"},
                                            ]
                                        },
                                    },
                                    {"id": "c_lb", "kind": "component", "type": "largeButton", "props": {"title": "Preset"}},
                                    {"id": "c_hc", "kind": "component", "type": "hubCard", "props": {"title": "Hub"}},
                                ],
                            },
                            {
                                "id": "f_grid",
                                "kind": "frame",
                                "type": "grid",
                                "props": {"columns": 2},
                                "children": [
                                    {"id": "c_chk", "kind": "component", "type": "checkbox", "bindings": {"checked": "flag"}},
                                    {"id": "c_ms", "kind": "component", "type": "multiSelect", "props": {"options": ["A", "B"]}},
                                    {"id": "c_seg", "kind": "component", "type": "segmentTab", "props": {"options": ["One", "Two", "Three"], "currentValue": "One", "accentThumb": True}},
                                ],
                            },
                            {
                                "id": "f_grp",
                                "kind": "frame",
                                "type": "settingGroup",
                                "children": [
                                    {
                                        "id": "f_sr",
                                        "kind": "frame",
                                        "type": "settingRow",
                                        "props": {"title": "Row", "showDivider": False},
                                        "children": [
                                            {"id": "c_tg", "kind": "component", "type": "toggle", "bindings": {"checked": "flag"}},
                                            {"id": "c_sld", "kind": "component", "type": "slider", "bindings": {"value": "pct"}},
                                            {"id": "c_drp", "kind": "component", "type": "dropdown", "props": {"options": ["X", "Y"]}},
                                        ],
                                    }
                                ],
                            },
                            {
                                "id": "f_adv",
                                "kind": "frame",
                                "type": "advancedSection",
                                "children": [
                                    {"id": "c_inp", "kind": "component", "type": "inputField", "bindings": {"text": "msg"}}
                                ],
                            },
                            {"id": "f_scroll", "kind": "frame", "type": "scroll", "children": []},
                            {"id": "f_card", "kind": "frame", "type": "card", "children": []},
                            {"id": "f_split", "kind": "frame", "type": "split", "children": []},
                            {"id": "c_cust", "kind": "custom", "type": "StatusMeter", "props": {"label": "CPU", "level": 0.6}},
                        ],
                    },
                },
                {
                    "id": "dlg",
                    "title": "Confirm",
                    "kind": "modal",
                    "modalWidth": 380,
                    "root": {"id": "mr1", "kind": "frame", "type": "column", "children": []},
                },
            ],
        }
        custom = {"StatusMeter.qml": "import QtQuick\nItem { property string label: \"X\"; property real level: 0 }\n"}
        files = codegen.generate_module(project, custom)
        self.assertIn("module.json", files)
        self.assertIn("KitchenSinkService.qml", files)
        self.assertIn("KitchenSinkView.qml", files)
        self.assertIn("components/StatusMeter.qml", files)

        manifest = json.loads(files["module.json"])
        self.assertEqual(manifest["configFiles"], ["appconfig/kitchen-sink/kitchen-sink.json"])
        self.assertEqual(manifest["entryView"], "KitchenSinkView.qml")
        self.assertEqual(manifest["entryService"], "KitchenSinkService.qml")

        svc = files["KitchenSinkService.qml"]
        self.assertIn("Scope {", svc)
        self.assertNotIn("pragma Singleton", svc)
        self.assertIn("api.readConfig", svc)
        self.assertIn("api.writeConfig", svc)
        self.assertIn("api.cleanupModule(moduleId)", svc)

        view = files["KitchenSinkView.qml"]
        self.assertNotIn("import qs.services", view)
        self.assertIn('import "components" as Custom', view)
        self.assertIn("Custom.StatusMeter", view)
        self.assertIn("UI.Sidebar", view)
        self.assertIn("UI.Modal", view)
        self.assertIn("UI.SettingGroup", view)
        self.assertIn("UI.SettingRow", view)
        self.assertIn("UI.AdvancedSection", view)
        self.assertIn("UI.LargeButton", view)
        self.assertIn("UI.HubCard", view)
        self.assertIn("UI.MultiSelect", view)
        self.assertIn("UI.SegmentTab", view)
        self.assertIn("UI.Checkbox", view)
        self.assertIn("UI.ProgressBar", view)

    def test_codegen_layout_parity(self) -> None:
        project = {
            "meta": {"id": "parity-app", "name": "Parity App", "version": "1.0.0"},
            "island": {"attachable": True, "detachable": True, "preferredWidth": 920, "preferredHeight": 626},
            "pages": [
                {
                    "id": "home",
                    "title": "Home",
                    "kind": "screen",
                    "root": {
                        "id": "root_col",
                        "kind": "frame",
                        "type": "column",
                        "children": [
                            {"id": "sp_col", "kind": "component", "type": "spacer"},
                            {
                                "id": "row_cards",
                                "kind": "frame",
                                "type": "row",
                                "children": [
                                    {"id": "card_a", "kind": "frame", "type": "card", "children": []},
                                    {"id": "card_b", "kind": "frame", "type": "card", "children": []},
                                    {"id": "sp_row", "kind": "component", "type": "spacer"},
                                ],
                            },
                            {
                                "id": "split_1",
                                "kind": "frame",
                                "type": "split",
                                "props": {"splitRatio": 0.4},
                                "children": [
                                    {"id": "pane_l", "kind": "frame", "type": "card", "children": []},
                                    {"id": "pane_r", "kind": "frame", "type": "card", "children": []},
                                ],
                            },
                            {
                                "id": "sg_1",
                                "kind": "frame",
                                "type": "settingGroup",
                                "children": [
                                    {
                                        "id": "sr_1",
                                        "kind": "frame",
                                        "type": "settingRow",
                                        "props": {"title": "Controls", "showDivider": False},
                                        "children": [
                                            {"id": "c_sld", "kind": "component", "type": "slider"},
                                            {"id": "c_drp", "kind": "component", "type": "dropdown"},
                                            {"id": "c_inp", "kind": "component", "type": "inputField"},
                                            {"id": "c_pb", "kind": "component", "type": "progressBar"},
                                        ],
                                    }
                                ],
                            },
                        ],
                    },
                }
            ],
        }
        files = codegen.generate_module(project, {})
        view = files["ParityAppView.qml"]
        self.assertIn("Layout.preferredWidth: 400", view)
        self.assertIn("Layout.preferredWidth: 600", view)
        self.assertIn("Layout.preferredWidth: 188", view)
        self.assertIn("Layout.preferredWidth: 156", view)
        self.assertIn("Layout.preferredWidth: 184", view)
        self.assertIn("Layout.preferredWidth: 160", view)
        self.assertIn("Layout.preferredWidth: 1", view)
        self.assertIn("Item { Layout.fillWidth: true; implicitWidth: 16; implicitHeight: 1 }", view)
        self.assertIn("Item { Layout.fillWidth: true; implicitHeight: 16 }", view)

    def test_tab_view_and_conditional_visibility(self) -> None:
        project = {
            "meta": {"id": "tab-cond-app", "name": "Tab Cond App", "version": "1.0.0"},
            "island": {"attachable": True, "detachable": True, "preferredWidth": 920, "preferredHeight": 626},
            "state": [
                {"key": "mode", "type": "string", "defaultValue": "General", "persist": False},
                {"key": "showExtra", "type": "bool", "defaultValue": False, "persist": False},
            ],
            "pages": [
                {
                    "id": "home",
                    "title": "Home",
                    "kind": "screen",
                    "root": {
                        "id": "root_col",
                        "kind": "frame",
                        "type": "column",
                        "children": [
                            {
                                "id": "tv1",
                                "kind": "frame",
                                "type": "tabView",
                                "props": {"tabs": ["General", "Network"], "activeTab": "General", "accentThumb": True},
                                "bindings": {"activeTab": "mode"},
                                "children": [
                                    {
                                        "id": "pane_0",
                                        "kind": "frame",
                                        "type": "column",
                                        "children": [
                                            {"id": "t_gen", "kind": "component", "type": "text", "props": {"text": "Gen Content"}}
                                        ],
                                    },
                                    {
                                        "id": "pane_1",
                                        "kind": "frame",
                                        "type": "column",
                                        "children": [
                                            {"id": "t_net", "kind": "component", "type": "text", "props": {"text": "Net Content"}}
                                        ],
                                    },
                                ],
                            },
                            {
                                "id": "cond_card",
                                "kind": "frame",
                                "type": "card",
                                "visibleWhen": {"stateKey": "showExtra", "op": "truthy"},
                                "children": [
                                    {
                                        "id": "cond_txt",
                                        "kind": "component",
                                        "type": "text",
                                        "props": {"text": "Only when Network"},
                                        "visibleWhen": {"stateKey": "mode", "op": "eq", "value": "Network"},
                                    }
                                ],
                            },
                            {
                                "id": "adv1",
                                "kind": "frame",
                                "type": "advancedSection",
                                "bindings": {"expanded": "showExtra"},
                                "children": [],
                            },
                            {
                                "id": "lb1",
                                "kind": "component",
                                "type": "largeButton",
                                "props": {"title": "Mode Card"},
                                "bindings": {"active": "showExtra"},
                            },
                        ],
                    },
                }
            ],
        }
        files = codegen.generate_module(project, {})
        view = files["TabCondAppView.qml"]
        self.assertIn('visible: String(root.stateVal("mode", "General")) === "General"', view)
        self.assertIn('visible: String(root.stateVal("mode", "General")) === "Network"', view)
        self.assertIn('visible: Boolean(root.stateVal("showExtra", false))', view)
        self.assertIn('visible: String(root.stateVal("mode", "")) === "Network"', view)
        self.assertIn('expanded: Boolean(root.stateVal("showExtra", false))', view)
        self.assertIn('active: Boolean(root.stateVal("showExtra", false))', view)

        # Object options with iconName and mono tag (Settings parity)
        project["pages"][0]["root"]["children"][0]["props"]["tabs"] = [
            {"value": "general", "label": "General", "iconName": "settings"},
            {"value": "tablet", "label": "Tablet", "iconName": "tablet", "tag": "osu!"},
        ]
        project["pages"][0]["root"]["children"][0]["props"]["activeTab"] = "general"
        files2 = codegen.generate_module(project, {})
        view2 = files2["TabCondAppView.qml"]
        self.assertIn('"iconName": "settings"', view2)
        self.assertIn('"tag": "osu!"', view2)
        self.assertIn('visible: String(root.stateVal("mode", "general")) === "general"', view2)
        self.assertIn('visible: String(root.stateVal("mode", "general")) === "tablet"', view2)

    def test_context_hover_codegen(self) -> None:
        project = {
            "meta": {
                "id": "hover-app",
                "name": "Hover App",
                "icon": "info",
            },
            "pages": [
                {
                    "id": "main",
                    "name": "Main",
                    "isModal": False,
                    "root": {
                        "id": "root",
                        "kind": "frame",
                        "type": "column",
                        "children": [
                            {
                                "id": "btn_ar",
                                "kind": "component",
                                "type": "button",
                                "props": {"text": "Approach Rate 9.1"},
                                "contextHover": {
                                    "enabled": True,
                                    "title": "Approach Rate",
                                    "description": "Affects how early objects appear on screen.",
                                    "mediaSource": "file:///tmp/demo.mp4",
                                    "mediaType": "video",
                                    "placement": "bottom",
                                    "followCursor": True,
                                    "delayMs": 200,
                                    "details": [
                                        {"label": "Approach time", "value": "584 ms"}
                                    ],
                                },
                            },
                            {
                                "id": "btn_off",
                                "kind": "component",
                                "type": "button",
                                "props": {"text": "No Tooltip"},
                                "contextHover": {
                                    "enabled": False,
                                    "description": "Should not emit",
                                },
                            },
                        ],
                    },
                }
            ],
        }
        files = codegen.generate_module(project, {})
        view = files["HoverAppView.qml"]
        self.assertIn("UI.ContextHover {", view)
        self.assertIn('title: "Approach Rate"', view)
        self.assertIn('description: "Affects how early objects appear on screen."', view)
        self.assertIn('mediaSource: "file:///tmp/demo.mp4"', view)
        self.assertIn('mediaType: "video"', view)
        self.assertIn('placement: "bottom"', view)
        self.assertIn("followCursor: true", view)
        self.assertIn("delayMs: 200", view)
        self.assertIn('"Approach time"', view)
        self.assertIn('"584 ms"', view)
        self.assertNotIn("Should not emit", view)

    def test_schema_smart_drop_matrix(self) -> None:
        schema_path = SCRIPT_DIR.parent / "PailabsSchema.js"
        schema_src = schema_path.read_text(encoding="utf-8")
        schema_src = schema_src.replace(".pragma library", "")

        js_harness = schema_src + r"""
const assert = require("assert");

// 1. Left/right drop in Column -> auto-wrap Row (autoWrapped: true)
const r1 = createNode("column", { id: "root1", children: [
    createNode("inputField", { id: "inp1" }),
    createNode("button", { id: "btn1" })
]});
const d1 = { kind: "tree", nodeId: "btn1", type: "button", surface: "canvas" };
const p1 = planDrop(r1, d1, "inp1", "right");
assert.strictEqual(p1.valid, true);
assert.strictEqual(p1.actionKind, "wrap-row");
applyPlannedDrop(r1, d1, p1, null);
assert.strictEqual(r1.children.length, 1);
assert.strictEqual(r1.children[0].type, "row");
assert.strictEqual(r1.children[0].autoWrapped, true);
assert.deepStrictEqual(r1.children[0].children.map(c => c.id), ["inp1", "btn1"]);

// 2. Top/bottom drop in Row -> auto-wrap Column (autoWrapped: true)
const sub = createNode("text", { id: "sub1" });
r1.children.push(sub);
const d2 = { kind: "tree", nodeId: "sub1", type: "text", surface: "canvas" };
const p2 = planDrop(r1, d2, "inp1", "bottom");
assert.strictEqual(p2.actionKind, "wrap-column");
applyPlannedDrop(r1, d2, p2, null);
const rowAfter = r1.children[0];
assert.strictEqual(rowAfter.children[0].type, "column");
assert.strictEqual(rowAfter.children[0].autoWrapped, true);
assert.deepStrictEqual(rowAfter.children[0].children.map(c => c.id), ["inp1", "sub1"]);

// 3. Auto-unwrap: removing child leaving 1 child unwraps autoWrapped frames; explicit Row stays
const d3 = { kind: "tree", nodeId: "sub1", type: "text", surface: "canvas" };
const p3 = planDrop(r1, d3, "root1", "inside");
applyPlannedDrop(r1, d3, p3, null);
assert.strictEqual(r1.children[0].type, "row");
assert.strictEqual(r1.children[0].children[0].id, "inp1");

const rExplicit = createNode("column", { id: "rootE", children: [
    createNode("row", { id: "expRow", children: [
        createNode("button", { id: "b1" }),
        createNode("button", { id: "b2" })
    ]})
]});
removeNode(rExplicit, "b2");
cleanupAutoWrappers(rExplicit);
assert.strictEqual(rExplicit.children[0].type, "row");
assert.strictEqual(rExplicit.children[0].children.length, 1);

// 4. Control dropped into SettingGroup -> wraps in SettingRow + syncs showDivider
const rSg = createNode("column", { id: "rootSg", children: [
    createNode("settingGroup", { id: "sg", children: [
        createNode("settingRow", { id: "sr0", props: { title: "First", showDivider: true }, children: [createNode("toggle", { id: "t0" })] })
    ]}),
    createNode("slider", { id: "sLoose", props: { label: "Gain" } })
]});
const d4 = { kind: "tree", nodeId: "sLoose", type: "slider", surface: "canvas" };
const p4 = planDrop(rSg, d4, "sg", "inside");
assert.strictEqual(p4.actionKind, "wrap-setting-row");
applyPlannedDrop(rSg, d4, p4, null);
const sgNode = findNode(rSg, "sg");
assert.strictEqual(sgNode.children.length, 2);
assert.strictEqual(sgNode.children[0].props.showDivider, false);
assert.strictEqual(sgNode.children[1].type, "settingRow");
assert.strictEqual(sgNode.children[1].autoWrapped, true);
assert.strictEqual(sgNode.children[1].props.showDivider, true);

// 5. SettingRow dropped outside SettingGroup -> wraps in SettingGroup (autoWrapped: true)
const d5 = { kind: "tree", nodeId: "sr0", type: "settingRow", surface: "canvas" };
const p5 = planDrop(rSg, d5, "rootSg", "inside");
assert.strictEqual(p5.actionKind, "wrap-setting-group");
applyPlannedDrop(rSg, d5, p5, null);
assert.strictEqual(rSg.children[1].type, "settingGroup");
assert.strictEqual(rSg.children[1].autoWrapped, true);
assert.strictEqual(sgNode.children[0].props.showDivider, false);

// 6. 3rd item dropped into 2-child Split -> routes into pane without creating 3rd column
const rSp = createNode("column", { id: "rootSp", children: [
    createNode("split", { id: "sp", children: [
        createNode("text", { id: "leftLeaf" }),
        createNode("card", { id: "rightCard", children: [] })
    ]}),
    createNode("button", { id: "extra" })
]});
const d6 = { kind: "tree", nodeId: "extra", type: "button", surface: "canvas", relX: 0.2 };
const p6 = planDrop(rSp, d6, "sp", "inside");
assert.strictEqual(p6.actionKind, "route-split-pane");
assert.strictEqual(p6.paneIndex, 0);
applyPlannedDrop(rSp, d6, p6, null);
const spNode = findNode(rSp, "sp");
assert.strictEqual(spNode.children.length, 2);
assert.strictEqual(spNode.children[0].type, "column");
assert.strictEqual(spNode.children[0].autoWrapped, true);

// 7. Cycle rejection
const pCycle = planDrop(rSp, { kind: "tree", nodeId: "sp", type: "split", surface: "canvas" }, "rightCard", "inside");
assert.strictEqual(pCycle.valid, false);
assert.strictEqual(pCycle.reason, "cycle");

// 8. wrapNode & unwrapFrame
const wid = wrapNode(rExplicit, "b1", "card");
assert.ok(wid);
assert.strictEqual(findNode(rExplicit, wid).autoWrapped, false);
assert.strictEqual(unwrapFrame(rExplicit, wid), true);
assert.strictEqual(findNode(rExplicit, "expRow").children[0].id, "b1");

// 9. SettingRow dropped onto SettingRow inside SettingGroup redirects into SettingGroup (never nests SettingGroup inside SettingRow)
const rSr = createNode("column", { id: "rootSr", children: [
    createNode("settingGroup", { id: "sg2", children: [
        createNode("settingRow", { id: "srA", props: { title: "A", showDivider: false }, children: [] })
    ]})
]});
const dSrTop = { kind: "palette", type: "settingRow", surface: "canvas", relX: 0.5, relY: 0.25 };
const pSrTop = planDrop(rSr, dSrTop, "srA", "inside");
assert.strictEqual(pSrTop.valid, true);
assert.strictEqual(pSrTop.actionKind, "insert-sibling");
assert.strictEqual(pSrTop.receiverId, "sg2");
assert.strictEqual(pSrTop.side, "top");
applyPlannedDrop(rSr, dSrTop, pSrTop, createNode("settingRow", { id: "srNew", props: { title: "New" } }));
const sg2Node = findNode(rSr, "sg2");
assert.deepStrictEqual(sg2Node.children.map(c => c.id), ["srNew", "srA"]);
assert.strictEqual(sg2Node.children[0].props.showDivider, false);
assert.strictEqual(sg2Node.children[1].props.showDivider, true);

console.log("SCHEMA_DROP_MATRIX_OK");
"""
        proc = subprocess.run(["node", "-e", js_harness], capture_output=True, text=True, timeout=15)
        self.assertEqual(proc.returncode, 0, proc.stderr + proc.stdout)
        self.assertIn("SCHEMA_DROP_MATRIX_OK", proc.stdout)


class TestPailabsCli(PailabsTestBase):
    def test_project_crud_and_templates(self) -> None:
        for tmpl, pid in [("blank", "app-blank"), ("settings", "app-settings"), ("cli-tool", "app-cli")]:
            code, res = self.run_cli("create", "--id", pid, "--name", pid.title(), "--template", tmpl)
            self.assertEqual(code, 0, res)
            self.assertTrue(res["ok"])

        code, res = self.run_cli("list")
        self.assertEqual(code, 0)
        self.assertEqual(len(res["projects"]), 3)

        code, res = self.run_cli("load", "--id", "app-cli")
        self.assertEqual(code, 0)
        proj = res["project"]
        proj["meta"]["version"] = "2.0.0"

        code, res = self.run_cli("save", "--id", "app-cli", stdin_data=json.dumps(proj))
        self.assertEqual(code, 0)

        code, res = self.run_cli("duplicate", "--id", "app-cli", "--new-id", "app-cli-copy", "--new-name", "CLI Copy")
        self.assertEqual(code, 0)
        self.assertEqual(res["project"]["meta"]["version"], "2.0.0")

        code, res = self.run_cli("delete", "--id", "app-cli-copy")
        self.assertEqual(code, 0)

        # Reject reserved ID
        code, res = self.run_cli("create", "--id", "settings", "--name", "Bad")
        self.assertNotEqual(code, 0)
        self.assertFalse(res["ok"])

    def test_custom_qml_roundtrip(self) -> None:
        self.run_cli("create", "--id", "cust-app", "--name", "Custom App")
        qml_src = 'import QtQuick\nItem { property string badge: "OK"; property int count: 3 }\n'
        code, res = self.run_cli("custom-save", "--id", "cust-app", "--name", "MyBadge", stdin_data=qml_src)
        self.assertEqual(code, 0, res)
        self.assertEqual([p["name"] for p in res["props"]], ["badge", "count"])

        code, res = self.run_cli("custom-read", "--id", "cust-app", "--name", "MyBadge")
        self.assertEqual(code, 0)
        self.assertIn('property string badge: "OK"', res["source"])

        src_file = self.tmp_root / "ExternalChip.qml"
        src_file.write_text('import QtQuick\nItem { property bool on: false }\n', encoding="utf-8")
        code, res = self.run_cli("custom-import", "--id", "cust-app", "--src", str(src_file))
        self.assertEqual(code, 0, res)
        self.assertEqual(res["name"], "ExternalChip")

        code, res = self.run_cli("custom-delete", "--id", "cust-app", "--name", "ExternalChip")
        self.assertEqual(code, 0)

    def test_build_runtime_guard_backend_exec_and_export(self) -> None:
        # 1. Create a fake system module without .pailabs-built marker
        sys_mod = self.rt_dir / "sys-tool"
        sys_mod.mkdir()
        (sys_mod / "module.json").write_text('{"id":"sys-tool"}', encoding="utf-8")

        self.run_cli("create", "--id", "sys-tool", "--name", "Sys Tool")
        code, res = self.run_cli("build", "--id", "sys-tool", "--target", "runtime")
        self.assertNotEqual(code, 0)
        self.assertIn(".pailabs-built", res["error"])

        # Refuse uninstalling non-pailabs module
        code, res = self.run_cli("uninstall-test", "--app-id", "sys-tool")
        self.assertNotEqual(code, 0)

        # 2. Prepare executable backend script + ignored .git dir
        be_script = self.backend_dir / "tool.sh"
        be_script.write_text("#!/bin/sh\necho ok\n", encoding="utf-8")
        be_script.chmod(be_script.stat().st_mode | stat.S_IXUSR | stat.S_IXGRP | stat.S_IXOTH)
        (self.backend_dir / ".git").mkdir()
        (self.backend_dir / ".git" / "HEAD").write_text("ref: refs/heads/main\n", encoding="utf-8")

        code, res = self.run_cli(
            "create",
            "--id",
            "demo-tool",
            "--name",
            "Demo Tool",
            "--template",
            "cli-tool",
            "--backend-dir",
            str(self.backend_dir),
        )
        self.assertEqual(code, 0, res)

        # 3. Runtime build writes .pailabs-built and preserves +x
        code, res = self.run_cli("build", "--id", "demo-tool", "--target", "runtime")
        self.assertEqual(code, 0, res)
        self.assertTrue(res["backendCopied"])
        self.assertEqual(res["backendFileCount"], 1)
        rt_mod = self.rt_dir / "demo-tool"
        self.assertTrue((rt_mod / ".pailabs-built").is_file())
        self.assertFalse((rt_mod / "backend" / ".git").exists())
        copied_mode = (rt_mod / "backend" / "tool.sh").stat().st_mode
        self.assertTrue(copied_mode & stat.S_IXUSR)

        # 4. Rebuild succeeds when marker exists
        code, res = self.run_cli("build", "--id", "demo-tool", "--target", "runtime")
        self.assertEqual(code, 0, res)

        # 5. Export produces clean folder without .pailabs-built
        code, res = self.run_cli("build", "--id", "demo-tool", "--target", "export", "--dest", str(self.export_dir))
        self.assertEqual(code, 0, res)
        exp_mod = self.export_dir / "demo-tool"
        self.assertTrue((exp_mod / "module.json").is_file())
        self.assertTrue((exp_mod / "backend" / "tool.sh").is_file())
        self.assertFalse((exp_mod / ".pailabs-built").exists())

        # 6. List reports testBuild & uninstall-test removes cleanly
        code, res = self.run_cli("list")
        self.assertEqual(len(res["testBuilds"]), 1)
        self.assertEqual(res["testBuilds"][0]["appId"], "demo-tool")

        code, res = self.run_cli("uninstall-test", "--app-id", "demo-tool")
        self.assertEqual(code, 0)
        self.assertTrue(res["removed"])
        self.assertFalse(rt_mod.exists())


class TestPailabsSfxAssets(unittest.TestCase):
    def test_sfx_wavs_valid_and_referenced(self) -> None:
        import re
        import struct
        import wave

        mod_dir = SCRIPT_DIR.parent
        sounds_dir = mod_dir / "sounds"
        referenced_set = set()
        for qml in mod_dir.glob("*.qml"):
            src = qml.read_text(encoding="utf-8")
            referenced_set.update(re.findall(r'playLabsSfx\("([a-z0-9-]+)"', src))
        referenced = sorted(referenced_set)
        self.assertGreaterEqual(len(referenced), 15)

        on_disk = sorted(p.stem for p in sounds_dir.glob("*.wav"))
        self.assertEqual(on_disk, referenced, "Unused or missing SFX WAV assets")

        for name in referenced:
            wav_path = sounds_dir / f"{name}.wav"
            self.assertTrue(wav_path.is_file(), f"Missing SFX asset: {wav_path}")
            with wave.open(str(wav_path), "rb") as wf:
                self.assertEqual(wf.getnchannels(), 1)
                self.assertEqual(wf.getsampwidth(), 2)
                self.assertEqual(wf.getframerate(), 48000)
                nframes = wf.getnframes()
                self.assertGreater(nframes, 480)
                raw = wf.readframes(nframes)
                samples = struct.unpack(f"<{nframes}h", raw)
                self.assertGreater(max(abs(s) for s in samples), 1000)

    def test_codegen_sidebar_customizations(self) -> None:
        # 1. No Sidebar mode omits UI.Sidebar completely
        no_sb_project = {
            "meta": {"id": "keyshow-lite", "name": "Keyshow Lite", "version": "1.0.0"},
            "layout": {"sharedSidebar": False},
            "pages": [
                {
                    "id": "main",
                    "title": "Main",
                    "kind": "screen",
                    "root": {"id": "r1", "kind": "frame", "type": "column", "children": []},
                }
            ],
        }
        files_no_sb = codegen.generate_module(no_sb_project, {})
        self.assertNotIn("UI.Sidebar", files_no_sb["KeyshowLiteView.qml"])

        # 2. Custom sidebar: standard width, header + subtitle + icon, searchable + placeholder, top & bottom pages
        custom_sb_project = {
            "meta": {"id": "soft-demo", "name": "Soft Demo", "version": "1.0.0", "icon": "packages"},
            "layout": {
                "sharedSidebar": True,
                "sidebarCompact": False,
                "sidebarShowHeader": True,
                "sidebarTitle": "Software",
                "sidebarSubtitle": "App Center",
                "sidebarIcon": "sparkles",
                "sidebarSearchable": True,
                "sidebarSearchPlaceholder": "Filter sections...",
            },
            "pages": [
                {
                    "id": "discover",
                    "title": "Discover",
                    "icon": "home",
                    "kind": "screen",
                    "sidebarPosition": "top",
                    "root": {"id": "r_disc", "kind": "frame", "type": "column", "children": []},
                },
                {
                    "id": "updates",
                    "title": "System Updates",
                    "icon": "refresh",
                    "kind": "screen",
                    "sidebarPosition": "bottom",
                    "root": {"id": "r_upd", "kind": "frame", "type": "column", "children": []},
                },
            ],
        }
        view = codegen.generate_module(custom_sb_project, {})["SoftDemoView.qml"]
        self.assertIn("UI.Sidebar", view)
        self.assertIn("compact: false", view)
        self.assertIn("searchable: true", view)
        self.assertIn('searchPlaceholder: "Filter sections..."', view)
        self.assertIn('sourceName: "sparkles"', view)
        self.assertIn('text: "Software"', view)
        self.assertIn('text: "App Center"', view)
        self.assertIn("footerNavItems:", view)
        self.assertIn('"System Updates"', view)
        self.assertIn('"Discover"', view)
        self.assertNotIn("footer: ColumnLayout", view)

    def test_sidebar_component_slots_codegen(self):
        proj = {
            "meta": {"id": "sb-slots", "name": "Sidebar Slots", "icon": "layers"},
            "island": {"attachable": True, "detachable": True},
            "layout": {
                "sharedSidebar": True,
                "sidebarCompact": True,
                "sidebarShowHeader": True,
                "sidebarTitle": "Slots App",
                "sidebarCustomBody": True,
                "sidebarHeaderRoot": {
                    "id": "sidebar_header_root",
                    "kind": "frame",
                    "type": "column",
                    "props": {"spacing": 6},
                    "children": [
                        {"id": "hdr_btn", "kind": "component", "type": "button", "props": {"text": "Quick Add"}}
                    ],
                },
                "sidebarBodyRoot": {
                    "id": "sidebar_body_root",
                    "kind": "frame",
                    "type": "column",
                    "props": {"spacing": 6},
                    "children": [
                        {"id": "body_txt", "kind": "component", "type": "text", "props": {"text": "Custom Nav Body"}}
                    ],
                },
                "sidebarFooterRoot": {
                    "id": "sidebar_footer_root",
                    "kind": "frame",
                    "type": "column",
                    "props": {"spacing": 6},
                    "children": [
                        {"id": "ftr_btn", "kind": "component", "type": "button", "props": {"text": "Sign Out"}}
                    ],
                },
            },
            "pages": [
                {
                    "id": "home",
                    "title": "Home",
                    "kind": "screen",
                    "root": {"id": "r_home", "kind": "frame", "type": "column", "children": []},
                }
            ],
        }
        view = codegen.generate_module(proj, {})["SbSlotsView.qml"]
        self.assertIn("UI.Sidebar", view)
        self.assertIn("header: ColumnLayout", view)
        self.assertIn('text: "Quick Add"', view)
        self.assertIn("body: Flickable", view)
        self.assertIn('text: "Custom Nav Body"', view)
        self.assertIn("footer: ColumnLayout", view)
        self.assertIn('text: "Sign Out"', view)
        self.assertNotIn("navItems:", view)


if __name__ == "__main__":
    unittest.main()

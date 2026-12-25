#!/usr/bin/env python3
"""Unit tests for scripts/yosys_to_hwschematic.py against d3-hwschematic@0.1.6 schema."""

from __future__ import annotations

import json
import sys
import tempfile
import unittest
from pathlib import Path
from typing import Any

REPO_ROOT = Path(__file__).resolve().parent.parent
sys.path.insert(0, str(REPO_ROOT / "scripts"))

import yosys_to_hwschematic as conv  # noqa: E402


def validate_hwschematic_tree(graph: dict[str, Any], test: unittest.TestCase) -> None:
    """Strictly validate d3-hwschematic@0.1.6 ELK JSON schema."""
    seen_ids: set[str] = set()
    max_num = -1

    def record_id(obj_id: Any, ctx: str) -> None:
        nonlocal max_num
        test.assertIsInstance(obj_id, str, f"{ctx}: id must be str")
        test.assertNotIn(obj_id, seen_ids, f"{ctx}: duplicate id {obj_id!r}")
        seen_ids.add(obj_id)
        if obj_id.isdigit():
            max_num = max(max_num, int(obj_id))

    def check_node(node: dict[str, Any], is_root: bool = False) -> None:
        record_id(node.get("id"), "LNode")
        hm = node.get("hwMeta")
        test.assertIsInstance(hm, dict, f"Node {node.get('id')} missing hwMeta dict")
        test.assertIn("name", hm)
        test.assertIn("cls", hm)
        if "bodyText" in hm:
            bt = hm["bodyText"]
            test.assertIsInstance(bt, list, f"Node {node['id']} bodyText must be list[str], got {type(bt)}")
            for line in bt:
                test.assertIsInstance(line, str)

        props = node.get("properties")
        test.assertIsInstance(props, dict)
        test.assertIn("org.eclipse.elk.portConstraints", props)

        ports = node.get("ports", [])
        test.assertIsInstance(ports, list)
        own_ports: set[str] = set()
        for p in ports:
            record_id(p.get("id"), "LPort")
            own_ports.add(p["id"])
            test.assertIn(p.get("direction"), {"INPUT", "OUTPUT"})
            pprops = p.get("properties", {})
            test.assertIn(pprops.get("side"), {"WEST", "EAST", "NORTH", "SOUTH"})
            test.assertIsInstance(pprops.get("index"), int)
            test.assertIsInstance(p.get("hwMeta"), dict)
            test.assertIn("name", p["hwMeta"])

        # Cannot have both expanded and collapsed simultaneously
        has_exp = "children" in node
        has_col = "_children" in node
        test.assertFalse(has_exp and has_col, f"Node {node['id']} has both children and _children")

        child_list = node.get("children") if has_exp else node.get("_children", [])
        edge_list = node.get("edges") if has_exp else node.get("_edges", [])

        visible_ports: dict[str, set[str]] = {node["id"]: own_ports}
        for child in child_list:
            check_node(child, is_root=False)
            visible_ports[child["id"]] = {cp["id"] for cp in child.get("ports", [])}

        for e in edge_list:
            record_id(e.get("id"), "LEdge")
            test.assertIsInstance(e.get("hwMeta"), dict)
            if "sources" in e:
                test.assertIn("targets", e)
                for sn, sp in e["sources"]:
                    test.assertIn(sn, visible_ports, f"Hyperedge source node {sn} not directly visible")
                    test.assertIn(sp, visible_ports[sn], f"Hyperedge source port {sp} not on node {sn}")
                for dn, dp in e["targets"]:
                    test.assertIn(dn, visible_ports, f"Hyperedge target node {dn} not directly visible")
                    test.assertIn(dp, visible_ports[dn], f"Hyperedge target port {dp} not on node {dn}")
            else:
                sn, sp = e.get("source"), e.get("sourcePort")
                dn, dp = e.get("target"), e.get("targetPort")
                test.assertIn(sn, visible_ports, f"Edge source node {sn} not directly visible")
                test.assertIn(sp, visible_ports[sn], f"Edge source port {sp} not on node {sn}")
                test.assertIn(dn, visible_ports, f"Edge target node {dn} not directly visible")
                test.assertIn(dp, visible_ports[dn], f"Edge target port {dp} not on node {dn}")

        if is_root:
            test.assertIn("maxId", hm)
            test.assertGreaterEqual(hm["maxId"], max_num)

    check_node(graph, is_root=True)


def make_sample_yosys_json() -> dict[str, Any]:
    """Build a realistic hierarchical Yosys netlist with primitives, submodule, and blackboxes."""
    return {
        "modules": {
            "top_cpu": {
                "attributes": {"top": "00000000000000000000000000000001"},
                "ports": {
                    "clk": {"direction": "input", "bits": [2]},
                    "rst": {"direction": "input", "bits": [3]},
                    "a": {"direction": "input", "bits": [4, 5]},
                    "b": {"direction": "input", "bits": [6, 7]},
                    "y": {"direction": "output", "bits": [14, 15]},
                    "mem_q": {"direction": "output", "bits": [16, 17]},
                },
                "cells": {
                    "u_sub": {
                        "type": "alu_sub",
                        "port_directions": {"a": "input", "b": "input", "sel": "input", "q": "output"},
                        "connections": {"a": [4, 5], "b": [6, 7], "sel": [3], "q": [10, 11]},
                    },
                    "u_reg": {
                        "type": "$sdffe",
                        "port_directions": {"CLK": "input", "SRST": "input", "EN": "input", "D": "input", "Q": "output"},
                        "connections": {"CLK": [2], "SRST": [3], "EN": ["1"], "D": [10, 11], "Q": [14, 15]},
                    },
                    "u_mem": {
                        "type": "memory",
                        "port_directions": {"clk": "input", "address": "input", "read_data": "output"},
                        "connections": {"clk": [2], "address": [14, 15], "read_data": [16, 17]},
                    },
                    "u_rf": {
                        "type": "register_file",
                        "port_directions": {"clk": "input", "rst": "input", "write_data": "input"},
                        "connections": {"clk": [2], "rst": [3], "write_data": [10, 11]},
                    },
                },
                "netnames": {
                    "clk": {"hide_name": 0, "bits": [2]},
                    "rst": {"hide_name": 0, "bits": [3]},
                    "alu_out": {"hide_name": 0, "bits": [10, 11]},
                    "y": {"hide_name": 0, "bits": [14, 15]},
                    "mem_q": {"hide_name": 0, "bits": [16, 17]},
                },
            },
            "alu_sub": {
                "ports": {
                    "a": {"direction": "input", "bits": [2, 3]},
                    "b": {"direction": "input", "bits": [4, 5]},
                    "sel": {"direction": "input", "bits": [6]},
                    "q": {"direction": "output", "bits": [14, 15]},
                },
                "cells": {
                    "c_add": {
                        "type": "$add",
                        "port_directions": {"A": "input", "B": "input", "Y": "output"},
                        "connections": {"A": [2, 3], "B": [4, 5], "Y": [8, 9]},
                    },
                    "c_sub": {
                        "type": "$sub",
                        "port_directions": {"A": "input", "B": "input", "Y": "output"},
                        "connections": {"A": [2, 3], "B": [4, 5], "Y": [10, 11]},
                    },
                    "c_and": {
                        "type": "$and",
                        "port_directions": {"A": "input", "B": "input", "Y": "output"},
                        "connections": {"A": [2, 3], "B": [4, 5], "Y": [12, 13]},
                    },
                    "c_mux": {
                        "type": "$mux",
                        "port_directions": {"A": "input", "B": "input", "S": "input", "Y": "output"},
                        "connections": {"A": [8, 9], "B": [10, 11], "S": [6], "Y": [14, 15]},
                    },
                    "c_not": {
                        "type": "$not",
                        "port_directions": {"A": "input", "Y": "output"},
                        "connections": {"A": [6], "Y": [16]},
                    },
                    "c_pmux": {
                        "type": "$pmux",
                        "port_directions": {"A": "input", "B": "input", "S": "input", "Y": "output"},
                        "connections": {"A": [8, 9], "B": [10, 11, 12, 13], "S": [6, 16], "Y": [17, 18]},
                    },
                    "c_ram": {
                        "type": "$mem_v2",
                        "port_directions": {"RD_CLK": "input", "RD_DATA": "output"},
                        "connections": {"RD_CLK": [6], "RD_DATA": [19, 20]},
                    },
                },
                "netnames": {
                    "sum": {"hide_name": 0, "bits": [8, 9]},
                    "diff": {"hide_name": 0, "bits": [10, 11]},
                },
            },
            "memory": {
                "attributes": {"blackbox": "00000000000000000000000000000001"},
                "ports": {
                    "clk": {"direction": "input", "bits": [2]},
                    "address": {"direction": "input", "bits": [3, 4]},
                    "read_data": {"direction": "output", "bits": [5, 6]},
                },
                "cells": {},
                "netnames": {},
            },
            "register_file": {
                "attributes": {"blackbox": "00000000000000000000000000000001"},
                "ports": {
                    "clk": {"direction": "input", "bits": [2]},
                    "rst": {"direction": "input", "bits": [3]},
                    "write_data": {"direction": "input", "bits": [4, 5]},
                },
                "cells": {},
                "netnames": {},
            },
        }
    }


class TestYosysToHwSchematic(unittest.TestCase):
    def test_hierarchical_yosys_conversion_and_blackboxes(self) -> None:
        graph, stats = conv.convert_yosys_json(make_sample_yosys_json(), "top_cpu")
        validate_hwschematic_tree(graph, self)

        self.assertEqual(stats["submodules"], ["alu_sub"])
        self.assertEqual(stats["blackboxes"], ["memory", "register_file"])
        self.assertEqual(stats["cells"], 4)

        by_cls = {c["hwMeta"]["cls"]: c for c in graph["children"]}
        # alu_sub must be collapsed by default
        self.assertIn("_children", by_cls["alu_sub"])
        self.assertNotIn("children", by_cls["alu_sub"])
        self.assertIn("_edges", by_cls["alu_sub"])

        # memory and register_file must be blackbox leaf blocks (no _children)
        for bb in ("memory", "register_file"):
            self.assertNotIn("_children", by_cls[bb])
            self.assertNotIn("children", by_cls[bb])
            self.assertIsInstance(by_cls[bb]["hwMeta"]["bodyText"], list)

        # Operator mapping check inside alu_sub
        sub_ops = {c["hwMeta"]["name"] for c in by_cls["alu_sub"]["_children"]}
        for expected in ("ADD", "SUB", "AND", "MUX", "NOT", "PMUX"):
            self.assertIn(expected, sub_ops)

        # Fanout hyperedge check (alu_out[1:0] drives both u_reg and u_rf)
        hyper = [e for e in graph["edges"] if "sources" in e]
        self.assertTrue(len(hyper) >= 1, "Expected at least one hyperedge for fanout")

    def test_preview_vhdl_all_24_entities(self) -> None:
        src_dir = REPO_ROOT / "src"
        with tempfile.TemporaryDirectory() as tmp:
            out_dir = Path(tmp) / "schematics"
            manifest_path = Path(tmp) / "manifest.json"
            conv.run_preview_mode(src_dir, out_dir, manifest_path)

            manifest = json.loads(manifest_path.read_text(encoding="utf-8"))
            self.assertEqual(manifest["source"], "vhdl-structural-preview")
            self.assertEqual(manifest["unitCount"], 24)

            for unit in manifest["units"]:
                sch_path = out_dir / f"{unit['id']}.json"
                self.assertTrue(sch_path.is_file(), f"Missing {sch_path}")
                graph = json.loads(sch_path.read_text(encoding="utf-8"))
                validate_hwschematic_tree(graph, self)

            # Check processor preview keeps memory & register_file blackboxed
            proc_graph = json.loads((out_dir / "processor.json").read_text(encoding="utf-8"))
            by_cls = {c["hwMeta"]["cls"]: c for c in proc_graph["children"]}
            self.assertIn("memory", by_cls)
            self.assertIn("register_file", by_cls)
            self.assertNotIn("_children", by_cls["memory"])
            self.assertNotIn("_children", by_cls["register_file"])
            self.assertIn("_children", by_cls["execute1_stage"])
            self.assertIn("_children", by_cls["memory_stage"])

    def test_yosys_dir_stitching_keeps_blackboxes_and_expands_submodules(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            yosys_dir = Path(tmp) / "yosys"
            out_dir = Path(tmp) / "schematics"
            manifest_path = Path(tmp) / "manifest.json"
            yosys_dir.mkdir(parents=True, exist_ok=True)

            # Populate minimal standalone netlists for all 24 entities
            for entry in conv.UNIT_CATALOG:
                uid = entry["id"]
                mod: dict[str, Any] = {
                    "attributes": {"top": "00000000000000000000000000000001"},
                    "ports": {"clk": {"direction": "input", "bits": [2]}, "q": {"direction": "output", "bits": [3]}},
                    "cells": {
                        "ff0": {
                            "type": "$dff",
                            "port_directions": {"CLK": "input", "D": "input", "Q": "output"},
                            "connections": {"CLK": [2], "D": [2], "Q": [3]},
                        }
                    },
                    "netnames": {"clk": {"hide_name": 0, "bits": [2]}, "q": {"hide_name": 0, "bits": [3]}},
                }
                if uid == "processor":
                    mod["cells"] = {
                        "u_cu": {
                            "type": "control_unit",
                            "port_directions": {"clk": "input", "q": "output"},
                            "connections": {"clk": [2], "q": [6]},
                        },
                        "u_fetch": {
                            "type": "fetch_stage",
                            "port_directions": {"clk": "input", "q": "output"},
                            "connections": {"clk": [2], "q": [3]},
                        },
                        "u_mem": {
                            "type": "memory",
                            "port_directions": {"clk": "input", "q": "output"},
                            "connections": {"clk": [2], "q": [4]},
                        },
                        "u_rf": {
                            "type": "register_file",
                            "port_directions": {"clk": "input", "q": "output"},
                            "connections": {"clk": [2], "q": [5]},
                        },
                    }
                    mod["ports"] = {
                        "clk": {"direction": "input", "bits": [2]},
                        "q": {"direction": "output", "bits": [3]},
                    }
                    # Simulate unbound component stubs in processor.json
                    raw = {
                        "modules": {
                            "processor": mod,
                            "fetch_stage": {"attributes": {"blackbox": "1"}, "ports": {}, "cells": {}},
                        }
                    }
                elif uid == "execute1_stage":
                    mod["cells"] = {
                        "u_alu": {
                            "type": "alu",
                            "port_directions": {"clk": "input", "q": "output"},
                            "connections": {"clk": [2], "q": [3]},
                        },
                    }
                    raw = {"modules": {"execute1_stage": mod}}
                else:
                    raw = {"modules": {uid: mod}}
                (yosys_dir / f"{uid}.json").write_text(json.dumps(raw), encoding="utf-8")

            conv.run_yosys_mode(yosys_dir, out_dir, manifest_path, REPO_ROOT / "src")
            proc_graph = json.loads((out_dir / "processor.json").read_text(encoding="utf-8"))
            validate_hwschematic_tree(proc_graph, self)
            self.assertEqual(proc_graph["hwMeta"]["cls"], "processor")

            by_cls = {c["hwMeta"]["cls"]: c for c in proc_graph["children"]}
            self.assertIn("_children", by_cls["control_unit"])
            self.assertIn("_children", by_cls["fetch_stage"])
            self.assertEqual(by_cls["fetch_stage"]["hwMeta"]["cssClass"], "node-submodule")
            self.assertNotIn("_children", by_cls["memory"])
            self.assertEqual(by_cls["memory"]["hwMeta"]["cssClass"], "node-memory")
            self.assertNotIn("_children", by_cls["register_file"])
            self.assertEqual(by_cls["register_file"]["hwMeta"]["cssClass"], "node-regfile")

            ex1_graph = json.loads((out_dir / "execute1_stage.json").read_text(encoding="utf-8"))
            validate_hwschematic_tree(ex1_graph, self)
            self.assertEqual(ex1_graph["hwMeta"]["cls"], "execute1_stage")
            ex1_by_cls = {c["hwMeta"]["cls"]: c for c in ex1_graph["children"]}
            self.assertIn("_children", ex1_by_cls["alu"])


if __name__ == "__main__":
    unittest.main()

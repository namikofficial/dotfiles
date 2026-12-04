#!/usr/bin/env python3
"""Offline contract tests for production versus experimental router lanes."""
import tempfile
import unittest
import importlib.util
import json
from pathlib import Path

MODULE_PATH = Path(__file__).resolve().parents[1] / "system/llama-router/render-preset.py"
SPEC = importlib.util.spec_from_file_location("render_preset", MODULE_PATH)
render_preset = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(render_preset)


class RouterLaneTests(unittest.TestCase):
    def test_pi_catalogue_tracks_production_lane_ids(self):
        repo = MODULE_PATH.parents[2]
        catalogue_path = repo / "configs/pi/models.json"
        catalogue = json.loads(catalogue_path.read_text())
        ids = {model["id"] for model in catalogue["providers"]["llama-cpp"]["models"]}
        _, lanes = render_preset.parse_template(render_preset.TEMPLATE.read_text())
        lane_ids = {lane[0] for lane in lanes}
        self.assertEqual(ids, lane_ids)
        opencode = json.loads((repo / "configs/opencode/opencode.local-llamacpp.json").read_text())
        self.assertEqual(set(opencode["provider"]["llama-cpp"]["models"]), lane_ids)
        noxflow = (repo / "configs/noxflow/config.toml").read_text()
        self.assertIn('model = "qwen35-4b-224k"', noxflow)

    def test_experimental_lanes_are_opt_in(self):
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            for lane in (
                "chat/qwen3.5-4b/Qwen3.5-4B-Q4_K_M.gguf",
                "chat/omnicoder-9b/omnicoder-9b-q3_k_m.gguf",
            ):
                path = root / lane
                path.parent.mkdir(parents=True, exist_ok=True)
                path.touch()
            production, lanes = render_preset.render(root, render_preset.TEMPLATE.read_text())
            self.assertIn("qwen35-4b-224k", lanes)
            self.assertNotIn("omnicoder-9b-96k", lanes)
            experimental = render_preset.TEMPLATE.read_text() + "\n" + render_preset.EXPERIMENTAL_TEMPLATE.read_text().partition(render_preset.SHARED_MARKER)[2]
            combined, lanes = render_preset.render(root, experimental)
            self.assertIn("omnicoder-9b-96k", lanes)
            self.assertIn("qwen35-4b-224k", lanes)
            self.assertNotIn("qwopus-9b-96k", combined)


if __name__ == "__main__":
    unittest.main()

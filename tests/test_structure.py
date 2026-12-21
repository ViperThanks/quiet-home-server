"""Smoke tests for the companion repository layout and documentation.

These tests intentionally avoid production configuration logic: they only
verify that the chapter directories, README links, and YAML/JSON files are
complete and parseable.
"""
import json
import re
import unittest
from pathlib import Path

import yaml

ROOT = Path(__file__).resolve().parent.parent
SKIP_DIRS = {".git", ".venv", "node_modules", "__pycache__"}


class RepositoryStructureTests(unittest.TestCase):
    def test_chapter_directories_are_complete_and_non_empty(self):
        chapters = sorted(
            path
            for path in ROOT.iterdir()
            if path.is_dir() and re.match(r"^\d{2}-", path.name)
        )
        self.assertEqual(
            [path.name[:2] for path in chapters],
            [f"{number:02d}" for number in range(1, 11)],
        )
        for chapter in chapters:
            files = [item for item in chapter.rglob("*") if item.is_file()]
            self.assertTrue(files, f"{chapter.name} contains no files")

    def test_readme_internal_links_resolve(self):
        text = (ROOT / "README.md").read_text(encoding="utf-8")
        text = re.sub(r"<!--.*?-->", "", text, flags=re.S)
        text = re.sub(r"```.*?```", "", text, flags=re.S)
        text = re.sub(r"`[^`\n]*`", "", text)
        link_pattern = re.compile(r"!?\[[^\]]*\]\(([^)\s]+)(?:\s+\"[^\"]*\")?\)")
        for target in link_pattern.findall(text):
            if target.startswith(("http://", "https://", "mailto:", "#")):
                continue
            if re.match(r"^\.\./\.\./(releases|issues|discussions)(/|$)", target):
                continue
            target_path = target.split("#", 1)[0]
            resolved = (ROOT / target_path).resolve()
            self.assertTrue(resolved.exists(), f"README link target missing: {target}")

    def test_yaml_files_parse_as_mappings(self):
        files = sorted(
            path
            for path in ROOT.rglob("*")
            if path.is_file()
            and path.suffix in {".yml", ".yaml"}
            and not any(part in SKIP_DIRS for part in path.relative_to(ROOT).parts)
        )
        self.assertTrue(files)
        for path in files:
            rel = path.relative_to(ROOT).as_posix()
            with self.subTest(path=rel):
                doc = yaml.safe_load(path.read_text(encoding="utf-8"))
                self.assertIsInstance(doc, dict)

        compose_files = [path for path in files if path.name.startswith("docker-compose")]
        self.assertTrue(compose_files)
        for path in compose_files:
            rel = path.relative_to(ROOT).as_posix()
            with self.subTest(compose=rel):
                doc = yaml.safe_load(path.read_text(encoding="utf-8"))
                self.assertNotIn("version", doc)
                self.assertTrue(doc.get("services"))

    def test_tailnet_policy_hujson_parses(self):
        path = ROOT / "05-tailscale-network" / "tailnet-policy.hujson"
        text = path.read_text(encoding="utf-8")
        text = re.sub(r"//[^\n]*", "", text)
        text = re.sub(r",(\s*[}\]])", r"\1", text)
        doc = json.loads(text)
        self.assertIn("acls", doc)
        self.assertIn("tagOwners", doc)

    def test_foundation_files_exist(self):
        for rel in [
            "LICENSE",
            "CHANGELOG.md",
            "AGENTS.md",
            "README.md",
            "docs/RELEASING.md",
            ".github/release.yml",
            ".github/ISSUE_TEMPLATE/bug_report.md",
            ".github/ISSUE_TEMPLATE/feature_request.md",
            ".github/pull_request_template.md",
            "scripts/privacy-audit.sh",
        ]:
            self.assertTrue((ROOT / rel).is_file(), f"missing {rel}")


if __name__ == "__main__":
    unittest.main()

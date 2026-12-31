#!/usr/bin/env python3
"""Runs Scripts/setup on a copy of the repository, as a person would, and holds it to what it promises."""

from __future__ import annotations

import hashlib
import re
import shutil
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
IGNORED = shutil.ignore_patterns(".git", ".build", ".swiftpm", ".claude", "DerivedData", "xcuserdata", "__pycache__", "Local.xcconfig")

NAME = "Orbit Notes"
BUNDLE_ID = "so.example.orbit-notes"


def snapshot(root: Path) -> dict[str, str]:
    return {
        str(path.relative_to(root)): hashlib.sha256(path.read_bytes()).hexdigest()
        for path in sorted(root.rglob("*"))
        if path.is_file()
    }


class SetupTests(unittest.TestCase):
    def setUp(self) -> None:
        self.directory = tempfile.TemporaryDirectory()
        self.addCleanup(self.directory.cleanup)
        self.copy = Path(self.directory.name) / "copy"
        shutil.copytree(ROOT, self.copy, ignore=IGNORED)

    def invoke(self, *arguments: str) -> subprocess.CompletedProcess[str]:
        return subprocess.run(
            [sys.executable, "-I", str(self.copy / "Scripts/setup"), *arguments], capture_output=True, text=True, check=False
        )

    def run_setup(self, *extra: str) -> subprocess.CompletedProcess[str]:
        return self.invoke("--name", NAME, "--bundle-id", BUNDLE_ID, *extra)

    def test_renames_the_app_and_leaves_no_template_name(self) -> None:
        result = self.run_setup()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertTrue((self.copy / "OrbitNotes.xcodeproj/project.pbxproj").is_file())
        self.assertTrue((self.copy / "OrbitNotes.xcodeproj/xcshareddata/xcschemes/OrbitNotes.xcscheme").is_file())
        self.assertFalse((self.copy / "MarfaApp.xcodeproj").exists())
        base = (self.copy / "Config/Base.xcconfig").read_text()
        self.assertIn("PRODUCT_NAME = OrbitNotes\n", base)
        self.assertIn(f"APP_DISPLAY_NAME = {NAME}\n", base)
        self.assertIn(f"PRODUCT_BUNDLE_IDENTIFIER = {BUNDLE_ID}\n", base)
        self.assertIn('#include "Distribution/DeveloperID.xcconfig"', base)
        self.assertIn("Scripts/setup rewrote the three names below and the distribution include.", base)
        self.assertNotIn("Scripts/setup rewrites", base)
        for path in sorted(self.copy.rglob("*")):
            if path.is_file() and path.name != "setup":
                text = path.read_text(encoding="utf-8", errors="ignore")
                for token in ("MarfaApp", "Marfa App", "com.example.marfa-app"):
                    self.assertNotIn(token, text, f"{token} remains in {path.relative_to(self.copy)}")

    def test_the_renamed_workspace_still_builds_the_app_and_tests_each_package(self) -> None:
        self.assertEqual(self.run_setup().returncode, 0)
        self.assertFalse((self.copy / "MarfaApp.xcworkspace").exists())
        workspace = self.copy / "OrbitNotes.xcworkspace"
        references = (workspace / "contents.xcworkspacedata").read_text()
        for location in ("group:OrbitNotes.xcodeproj", "group:Packages/MarfaConnection", "group:Packages/Updates"):
            self.assertIn(f'location = "{location}"', references)
        scheme = (workspace / "xcshareddata/xcschemes/OrbitNotes Tests.xcscheme").read_text()
        self.assertIn('ReferencedContainer = "container:OrbitNotes.xcodeproj"', scheme)
        # Each package's test target is built and run by the scheme, and every one of them is named by a package that exists.
        for package, target in (("MarfaConnection", "MarfaConnectionTests"), ("Updates", "UpdatesTests")):
            reference = f'BlueprintName = "{target}"\n               ReferencedContainer = "container:Packages/{package}"'
            self.assertEqual(scheme.count(reference), 2, f"{target} must be both built for testing and in the test action")
            self.assertTrue((self.copy / "Packages" / package / "Tests" / target).is_dir())

    def test_the_template_scheme_tests_every_package_target(self) -> None:
        scheme = (ROOT / "MarfaApp.xcworkspace/xcshareddata/xcschemes/MarfaApp Tests.xcscheme").read_text()
        for package in sorted(path.name for path in (ROOT / "Packages").iterdir() if path.is_dir()):
            for target in sorted(path.name for path in (ROOT / "Packages" / package / "Tests").iterdir() if path.is_dir()):
                self.assertIn(f'BlueprintName = "{target}"', scheme, f"{target} is not in the workspace scheme")

    def test_replaces_the_readme_and_drops_the_scripts_own_test(self) -> None:
        self.assertEqual(self.run_setup().returncode, 0)
        self.assertTrue((self.copy / "README.md").read_text().startswith(f"# {NAME}\n"))
        self.assertFalse((self.copy / "Scripts/test_setup.py").exists())
        self.assertFalse("test_setup" in (self.copy / ".github/workflows/ci.yml").read_text())

    def test_the_apps_instructions_name_nothing_the_setup_removed(self) -> None:
        self.assertEqual(self.run_setup().returncode, 0)
        instructions = (self.copy / "AGENTS.md").read_text()
        self.assertNotIn("test_setup", instructions)
        self.assertNotIn("output of `Scripts/setup`", instructions)

    def test_drops_the_passages_that_describe_the_template(self) -> None:
        self.assertEqual(self.run_setup().returncode, 0)
        for path in self.copy.rglob("*.md"):
            self.assertNotIn("template-only", path.read_text(), path.name)

    def test_takes_a_product_name(self) -> None:
        self.assertEqual(self.run_setup("--product", "Orbit").returncode, 0)
        self.assertTrue((self.copy / "Orbit.xcodeproj").is_dir())
        self.assertIn("PRODUCT_NAME = Orbit\n", (self.copy / "Config/Base.xcconfig").read_text())

    def test_refuses_to_run_twice_and_changes_nothing(self) -> None:
        self.assertEqual(self.run_setup().returncode, 0)
        before = snapshot(self.copy)
        again = self.invoke("--name", "Other App", "--bundle-id", "so.example.other")
        self.assertEqual(again.returncode, 1)
        self.assertIn("already been set up", again.stderr)
        self.assertEqual(snapshot(self.copy), before)

    def test_refuses_to_run_twice_even_with_the_template_names(self) -> None:
        first = self.invoke("--name", "Marfa App", "--bundle-id", "com.example.marfa-app")
        self.assertEqual(first.returncode, 0, first.stderr)
        self.assertEqual(self.invoke("--name", "Marfa App", "--bundle-id", "com.example.marfa-app").returncode, 1)

    def test_app_store_exits_with_an_error_and_changes_nothing(self) -> None:
        before = snapshot(self.copy)
        result = self.run_setup("--distribution", "app-store")
        self.assertEqual(result.returncode, 1)
        self.assertIn("not filled in", result.stderr)
        self.assertEqual(snapshot(self.copy), before)

    def test_rejects_bad_values_and_changes_nothing(self) -> None:
        before = snapshot(self.copy)
        cases = [
            ("--name", "", "--bundle-id", BUNDLE_ID),
            ("--name", 'Bad "Name"', "--bundle-id", BUNDLE_ID),
            ("--name", NAME, "--bundle-id", "nodots"),
            ("--name", NAME, "--bundle-id", "com.example.with space"),
            ("--name", NAME, "--bundle-id", BUNDLE_ID, "--product", "1Orbit"),
            ("--name", "123", "--bundle-id", BUNDLE_ID),
        ]
        for arguments in cases:
            with self.subTest(arguments=arguments):
                self.assertEqual(self.invoke(*arguments).returncode, 1)
                self.assertEqual(snapshot(self.copy), before)

    def test_refuses_a_product_that_is_the_name_of_a_module_the_app_imports(self) -> None:
        before = snapshot(self.copy)
        for module in ("Marfa", "MarfaAPI", "MarfaTypes", "MarfaTesting", "MarfaConnection", "Updates", "Sparkle", "SwiftUI", "Foundation"):
            with self.subTest(module=module):
                by_product = self.invoke("--name", NAME, "--bundle-id", BUNDLE_ID, "--product", module)
                self.assertEqual(by_product.returncode, 1)
                self.assertIn("a module the app imports", by_product.stderr)
                self.assertEqual(snapshot(self.copy), before)
        # The default product is the name without spaces, so a name can collide too, whatever its case.
        for name in ("Marfa", "Sparkle", "swift ui", "Updates"):
            with self.subTest(name=name):
                by_name = self.invoke("--name", name, "--bundle-id", BUNDLE_ID)
                self.assertEqual(by_name.returncode, 1)
                self.assertIn("a module the app imports", by_name.stderr)
                self.assertEqual(snapshot(self.copy), before)

    def test_a_name_that_only_starts_like_a_module_is_fine(self) -> None:
        self.assertEqual(self.invoke("--name", "Marfa Notes", "--bundle-id", BUNDLE_ID).returncode, 0)

    def test_says_how_to_guard_the_release_environment_and_the_tags(self) -> None:
        result = self.run_setup()
        self.assertEqual(result.returncode, 0, result.stderr)
        for expected in (
            "required reviewer", "match `v*`", "environments/release/deployment-branch-policies", "type=tag",
            "rulesets", '"target":"tag"', "refs/tags/v*", '"type":"creation"',
        ):
            self.assertIn(expected, result.stdout)

    def test_the_release_steps_point_at_text_that_exists(self) -> None:
        result = self.run_setup()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn("https://github.com/withmarfa/marfa-swift-app-template#release", result.stdout)
        self.assertIn("\n## Release\n", (ROOT / "README.md").read_text())
        self.assertIn("AGENTS.md lists them under Releasing", result.stdout)
        releasing = (self.copy / "AGENTS.md").read_text().split("\n## Releasing\n")[1].split("\n## ")[0]
        secrets = re.findall(r"secrets\.([A-Z0-9_]+)", (self.copy / ".github/workflows/release.yml").read_text())
        self.assertTrue(secrets)
        for secret in set(secrets) - {"GITHUB_TOKEN"}:
            self.assertIn(f"`{secret}`", releasing)

    def test_the_readme_gives_the_same_commands_as_the_setup_output(self) -> None:
        readme = (ROOT / "README.md").read_text()
        setup = (ROOT / "Scripts/setup").read_text()
        for line in setup.splitlines():
            stripped = line.strip()
            if stripped.startswith(("gh api", "repo=$(", '{"')):
                self.assertIn(stripped, readme, "the README lacks a command the setup output gives")

    def test_distribution_include_follows_the_choice(self) -> None:
        self.assertEqual(self.run_setup("--distribution", "developer-id").returncode, 0)
        base = (self.copy / "Config/Base.xcconfig").read_text()
        self.assertEqual(base.count('#include "Distribution/DeveloperID.xcconfig"'), 1)
        self.assertEqual(base.count('#include "Distribution/'), 1)


if __name__ == "__main__":
    unittest.main()

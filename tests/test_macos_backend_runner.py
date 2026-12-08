from __future__ import annotations

import json
import os
import plistlib
import platform
import subprocess
import tempfile
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
RUNNER_SOURCE = ROOT / "native-ui" / "src" / "macos_backend_runner.swift"


@unittest.skipUnless(platform.system() == "Darwin", "the app backend runner is macOS-only")
class MacOSBackendRunnerSelectionTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.temp_dir = tempfile.TemporaryDirectory(prefix="workshed-runner-test-")
        cls.test_root = Path(cls.temp_dir.name)
        cls.cache = cls.test_root / "module-cache"
        cls.clang_cache = cls.test_root / "clang-module-cache"
        cls.cache.mkdir()
        cls.clang_cache.mkdir()
        cls.binary = cls.test_root / "workshed-runner"
        subprocess.run(
            [
                "swiftc",
                "-swift-version",
                "5",
                "-target",
                "arm64-apple-macosx14.0",
                "-O",
                "-module-cache-path",
                str(cls.cache),
                "-Xcc",
                f"-fmodules-cache-path={cls.clang_cache}",
                str(RUNNER_SOURCE),
                "-o",
                str(cls.binary),
            ],
            check=True,
            capture_output=True,
            text=True,
        )

    @classmethod
    def tearDownClass(cls) -> None:
        cls.temp_dir.cleanup()

    def make_app(self, name: str, build_kind: str) -> tuple[Path, Path]:
        app = self.test_root / name / "Token Workshed.app"
        macos = app / "Contents" / "MacOS"
        macos.mkdir(parents=True)
        resources = app / "Contents" / "Resources"
        resources.mkdir()
        (resources / "source" / "token_workshed_nextcore").mkdir(parents=True)
        (resources / "source" / "token_workshed_nextcore" / "desktop_ui.py").write_text("# fixture\n")
        (macos / "workshed-runner").symlink_to(self.binary)
        info = {
            "CFBundleIdentifier": "com.example.TokenWorkshedTest",
            "CFBundleExecutable": "workshed-runner",
            "TokenWorkshedBuildKind": build_kind,
        }
        (app / "Contents" / "Info.plist").write_bytes(plistlib.dumps(info))
        return app, resources

    def run_diagnostics(self, app: Path, environment: dict[str, str]) -> dict[str, object]:
        runner = app / "Contents" / "MacOS" / "workshed-runner"
        result = subprocess.run(
            [str(runner), "--diagnostics-json"],
            check=True,
            capture_output=True,
            text=True,
            env=environment,
        )
        return json.loads(result.stdout)

    def make_runtime(self, install_root: Path) -> Path:
        python = install_root / "runtime" / ".venv" / "bin" / "python3"
        python.parent.mkdir(parents=True, exist_ok=True)
        python.write_text("#!/bin/sh\nexit 0\n")
        python.chmod(0o755)
        return python

    def make_manager_source(self, source: Path) -> Path:
        entry = source / "token_workshed_nextcore" / "desktop_ui.py"
        entry.parent.mkdir(parents=True, exist_ok=True)
        entry.write_text("# fixture\n")
        return source

    def test_release_uses_bundled_manager_and_ignores_developer_overrides(self) -> None:
        app, resources = self.make_app("release", "release")
        install_root = self.test_root / "release-install"
        developer_source = self.make_manager_source(self.test_root / "untrusted-source")
        developer_python = self.make_runtime(self.test_root / "untrusted-python")

        diagnostics = self.run_diagnostics(
            app,
            {
                **os.environ,
                "TOKEN_WORKSHED_INSTALL_ROOT": str(install_root),
                "TOKEN_WORKSHED_SOURCE_DIR": str(developer_source),
                "TOKEN_WORKSHED_PYTHON_BIN": str(developer_python),
                "TOKEN_WORKSHED_DEVELOPER_MODE": "1",
            },
        )

        self.assertEqual(diagnostics["source"], str(resources / "source"))
        self.assertEqual(diagnostics["source_kind"], "bundle")
        self.assertEqual(diagnostics["working_directory"], str((resources / "source").resolve()))
        self.assertFalse(diagnostics["developer_mode"])
        self.assertIsNone(diagnostics["python"])

    def test_isolated_test_uses_bundled_manager_and_isolated_installed_runtime(self) -> None:
        app, resources = self.make_app("isolated", "isolated-test")
        install_root = self.test_root / "isolated-install"
        python = self.make_runtime(install_root)

        diagnostics = self.run_diagnostics(
            app,
            {**os.environ, "TOKEN_WORKSHED_INSTALL_ROOT": str(install_root)},
        )

        self.assertEqual(diagnostics["source"], str(resources / "source"))
        self.assertEqual(diagnostics["source_kind"], "bundle")
        self.assertEqual(diagnostics["working_directory"], str((resources / "source").resolve()))
        self.assertEqual(diagnostics["python"], str(python))
        self.assertEqual(diagnostics["python_kind"], "installed")
        self.assertFalse(diagnostics["developer_mode"])

    def test_development_overrides_require_development_bundle_and_opt_in(self) -> None:
        app, _ = self.make_app("development", "development")
        developer_source = self.make_manager_source(self.test_root / "developer-source")
        developer_python = self.make_runtime(self.test_root / "developer-python")

        diagnostics = self.run_diagnostics(
            app,
            {
                **os.environ,
                "TOKEN_WORKSHED_DEVELOPER_MODE": "1",
                "TOKEN_WORKSHED_SOURCE_DIR": str(developer_source),
                "TOKEN_WORKSHED_PYTHON_BIN": str(developer_python),
            },
        )

        self.assertEqual(diagnostics["source"], str(developer_source))
        self.assertEqual(diagnostics["source_kind"], "developer")
        self.assertEqual(diagnostics["python"], str(developer_python))
        self.assertEqual(diagnostics["python_kind"], "developer")
        self.assertTrue(diagnostics["developer_mode"])


if __name__ == "__main__":
    unittest.main()

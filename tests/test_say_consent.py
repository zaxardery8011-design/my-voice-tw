#!/usr/bin/env python3
"""同意關卡整合測試：不啟動伺服器、不下載模型、不產生音檔。"""
import contextlib
import importlib.util
import io
import json
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

ROOT = Path(__file__).resolve().parent.parent
SCRIPT = ROOT / "use-my-voice" / "say.py"
SPEC = importlib.util.spec_from_file_location("say_consent", SCRIPT)
say = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(say)


class SayConsentTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        # 保留測試證據，避免測試做遞迴清理；只寫系統暫存資料夾。
        cls.work = Path(tempfile.mkdtemp(prefix="say-consent-"))
        print("consent_test_fixtures=" + str(cls.work), flush=True)

    def setUp(self):
        self.case = self.work / self.id().split(".")[-1]
        self.case.mkdir()
        self.settings = self.case / "settings.json"
        self.output = self.case / "output.wav"
        self.voice_dir = self.case / "voice"
        self.cli = [str(SCRIPT)]
        for flag in ("server", "backbone", "model", "ref-audio", "ref-text", "text"):
            self.cli += ["--" + flag, str(self.case / flag)]
        self.cli += ["--output", str(self.output), "--voice-dir", str(self.voice_dir)]

    def assert_rejected(self, content, include_settings=True):
        self.settings.write_text(content, encoding="utf-8-sig")
        cli = self.cli + (["--settings", str(self.settings)] if include_settings else [])
        # CLI 實跑；所有模型／參考音路徑都不存在，必須先被同意關卡拒絕。
        result = subprocess.run(
            [sys.executable, "-B", *cli], capture_output=True, encoding="utf-8",
            errors="replace", timeout=10,
        )
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("CONSENT.md" if include_settings else "--settings", result.stderr)
        self.assertFalse(self.output.exists())
        self.assertFalse(self.voice_dir.exists())
        self.assertEqual(list(self.case.iterdir()), [self.settings])

    def test_missing_flag_and_false_and_non_boolean_values(self):
        for value in ({}, {"voice_is_self_or_written_consent": False},
                      {"voice_is_self_or_written_consent": "true"},
                      {"voice_is_self_or_written_consent": 1},
                      {"voice_is_self_or_written_consent": None}, []):
            with self.subTest(value=value):
                self.assert_rejected(json.dumps(value))

    def test_malformed_json(self):
        self.assert_rejected("{broken")

    def test_settings_argument_required(self):
        self.assert_rejected("{}", include_settings=False)

    def test_missing_settings_file(self):
        stderr = io.StringIO()
        with patch.object(sys, "argv", self.cli + ["--settings", str(self.settings)]), \
                contextlib.redirect_stderr(stderr), \
                patch.object(say.subprocess, "Popen") as launch:
            with self.assertRaises(SystemExit) as stopped:
                say.main()
        self.assertNotEqual(stopped.exception.code, 0)
        self.assertIn("CONSENT.md", stderr.getvalue())
        launch.assert_not_called()
        self.assertEqual(list(self.case.iterdir()), [])

    def test_true_reaches_original_server_flow(self):
        self.settings.write_text(
            json.dumps({"voice_is_self_or_written_consent": True}), encoding="utf-8-sig",
        )
        for flag in ("server", "backbone", "model", "ref-audio", "ref-text", "text"):
            (self.case / flag).write_text("stub", encoding="utf-8")
        # 在原本 Popen 邊界停住，證明通過關卡；不執行模型、不產音檔。
        class ServerBoundary(Exception):
            pass

        with patch.object(sys, "argv", self.cli + ["--settings", str(self.settings)]), \
                patch.object(say, "check_wav") as check_audio, \
                patch.object(say, "pick_port", return_value=8765), \
                patch.object(say.subprocess, "Popen", side_effect=ServerBoundary) as launch:
            with self.assertRaises(ServerBoundary):
                say.main()
        check_audio.assert_called_once_with((self.case / "ref-audio").resolve())
        launch.assert_called_once()
        self.assertIn("--allow-voice-create", launch.call_args.args[0])
        self.assertFalse(self.output.exists())


if __name__ == "__main__":
    unittest.main()

# -*- coding: utf-8 -*-
"""v6.0.5 API 版：配置字段 / 环境变量 / 云端 VLM 参数 / embedding 批量。
# 【跨文件】上游：— ｜ 下游：— ｜ 总览：docs/PROJECT_MAP.md
"""

import io
import json
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from app import config as config_mod
from app.config import AzureConfig
from app import file_service
from app import memory_service

_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, _ROOT)
sys.path.insert(0, os.path.join(_ROOT, "peek"))
import azure_peek  # noqa: E402
import azure_files  # noqa: E402


def _write(tmp, obj):
    p = os.path.join(tmp, "config.json")
    with open(p, "w", encoding="utf-8") as f:
        json.dump(obj, f, ensure_ascii=False)
    return p


class ApiVisionConfigTest(unittest.TestCase):
    def test_defaults(self):
        c = AzureConfig()
        self.assertEqual(c.vlm_api_key, "")
        self.assertEqual(c.vlm_api_model, "")
        self.assertTrue(c.vlm_local_fallback)
        self.assertEqual(c.ocr_mode, "local")
        self.assertEqual(c.vlm_timeout_sec, 120.0)

    def test_round_trip_and_dirty_values(self):
        with tempfile.TemporaryDirectory() as d:
            p = _write(d, {
                "vlm_enabled": True, "vlm_base_url": " https://api.example.com/v1 ",
                "vlm_auto_start": False, "vlm_api_key": "sk-vlm", "vlm_api_model": "qwen-vl-max",
                "vlm_local_fallback": False, "ocr_mode": "API", "vlm_timeout_sec": 9999,
                "vlm_port": 70000,
            })
            c = AzureConfig.load(p)
        self.assertEqual(c.vlm_base_url, "https://api.example.com/v1")
        self.assertFalse(c.vlm_auto_start)
        self.assertEqual(c.vlm_api_key, "sk-vlm")
        self.assertEqual(c.vlm_api_model, "qwen-vl-max")
        self.assertFalse(c.vlm_local_fallback)
        self.assertEqual(c.ocr_mode, "api")
        self.assertEqual(c.vlm_timeout_sec, 300.0)
        self.assertEqual(c.vlm_port, 65535)

    def test_dirty_ocr_mode_falls_back_local(self):
        with tempfile.TemporaryDirectory() as d:
            p = _write(d, {"ocr_mode": "nope", "vlm_api_key": 12345})
            c = AzureConfig.load(p)
        self.assertEqual(c.ocr_mode, "local")
        self.assertEqual(c.vlm_api_key, "12345")

    def test_env_overrides_keys_and_endpoints(self):
        env = {
            "AZURE_LLM_API_KEY": "env-llm", "AZURE_LLM_BASE_URL": "https://llm.example/v1",
            "AZURE_EMBED_API_KEY": "env-embed", "AZURE_TTS_API_KEY": "env-tts",
            "AZURE_VLM_API_KEY": "env-vlm", "AZURE_VLM_BASE_URL": "https://vlm.example/v1",
            "AZURE_KATAGO_TOKEN": "env-kg", "AZURE_KATAGO_URL": "https://kg.example",
        }
        with tempfile.TemporaryDirectory() as d:
            p = _write(d, {"llm_api_key": "file-llm", "embed_api_key": "file-embed",
                           "tts_api_key": "file-tts", "vlm_api_key": "file-vlm",
                           "vlm_base_url": "https://file.example/v1", "katago_token": "file-kg"})
            with mock.patch.dict(os.environ, env, clear=False):
                c = AzureConfig.load(p)
        self.assertEqual(c.llm_api_key, "env-llm")
        self.assertEqual(c.llm_base_url, "https://llm.example/v1")
        self.assertEqual(c.embed_api_key, "env-embed")
        self.assertEqual(c.tts_api_key, "env-tts")
        self.assertEqual(c.vlm_api_key, "env-vlm")
        self.assertEqual(c.vlm_base_url, "https://vlm.example/v1")
        self.assertEqual(c.katago_token, "env-kg")
        self.assertEqual(c.katago_url, "https://kg.example")

    def test_repo_api_template_is_valid_and_cloud_heavy_models(self):
        """仓库随附的 API 模板：重型模型走 API；embedding/OCR 保留本地。"""
        c = AzureConfig.load(os.path.join(_ROOT, "game", "config.api.json"))
        self.assertTrue(c.llm_base_url.startswith("https://"))
        self.assertEqual(c.tts_mode, "openai")
        self.assertTrue(c.tts_base_url.startswith("https://"))
        self.assertEqual(c.tts_local_base_url, "")
        self.assertTrue(c.vlm_base_url.startswith("https://"))
        self.assertFalse(c.vlm_auto_start)
        self.assertFalse(c.vlm_local_fallback)
        self.assertEqual(c.embed_mode, "local")
        self.assertEqual(c.ocr_mode, "local")
        self.assertFalse(c._raw.get("auto_start_services", False))


class VlmApiTest(unittest.TestCase):
    def test_run_vlm_api_sends_key_and_model(self):
        captured = {}

        class _Resp:
            def __enter__(self):
                return self

            def __exit__(self, *a):
                return False

            def read(self):
                return json.dumps({"choices": [{"message": {"content": " 描述 "}}]}).encode()

        def fake_urlopen(req, timeout=None):
            captured["url"] = req.full_url
            captured["headers"] = {k.lower(): v for k, v in req.header_items()}
            captured["body"] = json.loads(req.data.decode("utf-8"))
            return _Resp()

        from PIL import Image
        img = Image.new("RGB", (20, 20))
        with mock.patch("urllib.request.urlopen", fake_urlopen):
            out = azure_peek.run_vlm_api(img, 8, "https://vlm.example/v1", api_key="sk-x",
                                         model="qwen-vl-max", prompt="p")
        self.assertEqual(out, "描述")
        self.assertTrue(captured["url"].endswith("/chat/completions"))
        self.assertEqual(captured["headers"].get("authorization"), "Bearer sk-x")
        self.assertEqual(captured["body"]["model"], "qwen-vl-max")

    def test_run_vlm_api_local_default_has_no_auth(self):
        captured = {}

        class _Resp:
            def __enter__(self):
                return self

            def __exit__(self, *a):
                return False

            def read(self):
                return json.dumps({"choices": [{"message": {"content": "ok"}}]}).encode()

        def fake_urlopen(req, timeout=None):
            captured["headers"] = {k.lower(): v for k, v in req.header_items()}
            captured["body"] = json.loads(req.data.decode("utf-8"))
            return _Resp()

        from PIL import Image
        with mock.patch("urllib.request.urlopen", fake_urlopen):
            azure_peek.run_vlm_api(Image.new("RGB", (8, 8)), 8, "http://127.0.0.1:8090/v1")
        self.assertNotIn("authorization", captured["headers"])
        self.assertEqual(captured["body"]["model"], "vlm")


class FileServiceApiArgsTest(unittest.TestCase):
    def test_scan_passes_cloud_vlm_and_ocr_args(self):
        cfg = AzureConfig()
        cfg.vlm_base_url = "https://vlm.example/v1"
        cfg.vlm_auto_start = False
        cfg.vlm_local_fallback = False
        cfg.vlm_api_key = "sk-vlm"
        cfg.vlm_api_model = "qwen-vl-max"
        cfg.ocr_mode = "local"
        captured = {}

        def fake_run(argv, **kw):
            captured["argv"] = argv
            out = argv[argv.index("--out") + 1]
            with open(out, "w", encoding="utf-8") as f:
                json.dump({"ok": True, "files": []}, f)
            return mock.Mock(stderr="", stdout="")

        with tempfile.TemporaryDirectory() as d:
            inbox = os.path.join(d, "inbox")
            os.makedirs(inbox)
            with open(os.path.join(inbox, "a.png"), "wb") as f:
                f.write(b"x")
            with mock.patch.object(file_service, "inbox_dir", return_value=inbox), \
                    mock.patch.object(file_service, "list_files", return_value={"files": [{"ext": ".png"}]}), \
                    mock.patch.object(file_service, "_find_scanner", return_value=("p", "py", "s")), \
                    mock.patch.object(file_service, "ensure_vlm", return_value="https://vlm.example/v1"), \
                    mock.patch.object(file_service.subprocess, "run", fake_run):
                got = file_service.scan_files(cfg, 5.0)
        self.assertTrue(got.get("ok"))
        argv = captured["argv"]
        self.assertIn("--vlm-url", argv)
        self.assertEqual(argv[argv.index("--vlm-url") + 1], "https://vlm.example/v1")
        self.assertEqual(argv[argv.index("--vlm-key") + 1], "sk-vlm")
        self.assertEqual(argv[argv.index("--vlm-model") + 1], "qwen-vl-max")
        self.assertEqual(argv[argv.index("--vlm-wait") + 1], "0")
        self.assertIn("--no-local-fallback", argv)
        self.assertEqual(argv[argv.index("--ocr-mode") + 1], "local")


class HttpEmbeddingBatchTest(unittest.TestCase):
    def test_http_provider_exposes_batch_fn(self):
        cfg = AzureConfig()
        cfg.embed_mode = "http"
        cfg.embed_base_url = "https://embed.example/v1"
        cfg.embed_model = "text-embedding-v4"
        cfg.embed_api_key = "sk-embed"

        class FakeEmbeddings:
            def __init__(self, **kw):
                self.kw = kw
                self.batch_calls = []

            def embed_query(self, text):
                return [1.0, 0.0]

            def embed_documents(self, texts):
                self.batch_calls.append(list(texts))
                return [[float(i), 1.0] for i, _ in enumerate(texts)]

        created = []
        with mock.patch.object(memory_service, "OpenAIEmbeddings", FakeEmbeddings):
            provider = memory_service.build_embed_fn(cfg)
            created.append(provider)
        self.assertIsNotNone(provider)
        self.assertEqual(provider.kind, "http")
        self.assertEqual(provider.model_id, "text-embedding-v4")
        self.assertIsNotNone(provider._batch_fn)
        got = provider.batch(["a", "b"])
        self.assertEqual(got, [[0.0, 1.0], [1.0, 1.0]])


class PeekArgsTest(unittest.TestCase):
    def test_azure_peek_parses_new_args(self):
        argv = ["azure_peek.py", "--out", "x.json", "--vlm-url", "https://v/v1",
                "--vlm-key", "sk", "--vlm-model", "m", "--ocr-mode", "api",
                "--no-local-fallback"]
        with mock.patch.object(sys, "argv", argv):
            a = azure_peek.parse_args()
        self.assertEqual(a.vlm_key, "sk")
        self.assertEqual(a.vlm_model, "m")
        self.assertEqual(a.ocr_mode, "api")
        self.assertTrue(a.no_local_fallback)

    def test_azure_files_parses_new_args(self):
        argv = ["azure_files.py", "--inbox", "i", "--out", "o", "--vlm-url", "https://v/v1",
                "--vlm-key", "sk", "--vlm-model", "m", "--ocr-mode", "api",
                "--no-local-fallback"]
        with mock.patch.object(sys, "argv", argv):
            a = azure_files.parse_args()
        self.assertEqual(a.vlm_key, "sk")
        self.assertEqual(a.vlm_model, "m")
        self.assertEqual(a.ocr_mode, "api")
        self.assertTrue(a.no_local_fallback)


if __name__ == "__main__":
    unittest.main()

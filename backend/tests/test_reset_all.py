"""一键重置：共享日程网页默认目录 + 日程/课程全清 + 接口直连。"""

import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from app import life, schedule_export
from app.config import AzureConfig

NOW = 1794000000.0


class DefaultSiteDirTest(unittest.TestCase):
    def test_default_site_dir_is_repo_site(self):
        """my site 已并入仓库：默认导出目录应是 <repo>/site。"""
        site = schedule_export.DEFAULT_SITE_DIR
        self.assertTrue(os.path.isabs(site))
        self.assertEqual(os.path.basename(site.rstrip("\\/")), "site")
        self.assertTrue(os.path.isdir(site))
        repo = os.path.dirname(os.path.dirname(os.path.dirname(
            os.path.abspath(life.__file__))))
        self.assertEqual(os.path.dirname(site), repo)


class ResetAllScheduleTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.store = life.LifeStore(os.path.join(self.dir.name, "life.db"))

    def tearDown(self):
        self.store.close()
        self.dir.cleanup()

    def _seed(self):
        self.store.upsert_schedule([
            {"title": "写实验报告", "start_ts": NOW + 3600, "duration_min": 60},
            {"title": "组会", "start_ts": NOW + 7200, "duration_min": 30},
        ], "test", now=NOW)

    def test_reset_removes_all_schedule_rows(self):
        self._seed()
        self.assertEqual(len(self.store.list_schedule(50, include_undated=True)), 2)
        info = self.store.reset_all_schedule()
        self.assertEqual(info["removed"], 2)
        self.assertEqual(self.store.list_schedule(50, include_undated=True), [])

    def test_reset_is_idempotent(self):
        self._seed()
        self.store.reset_all_schedule()
        self.assertEqual(self.store.reset_all_schedule()["removed"], 0)

    def test_reset_on_unavailable_store_is_safe(self):
        store = life.LifeStore(os.path.join(self.dir.name, "missing", "life.db"))
        try:
            self.assertEqual(store.reset_all_schedule()["removed"], 0)
        finally:
            store.close()


class ResetEndpointTest(unittest.TestCase):
    def test_reset_all_endpoint_clears_schedule(self):
        """POST /api/testing/reset {"all": true} 应清空日程并返回条数。"""
        from fastapi.testclient import TestClient
        from app.main import create_app
        from helpers import StubEngine, StubLLM

        with tempfile.TemporaryDirectory() as d:
            store = life.LifeStore(os.path.join(d, "life.db"))
            try:
                cfg = AzureConfig()
                cfg.schedule_site_dir = os.path.join(d, "site")   # 隔离：不碰仓库 site
                app = create_app(cfg=cfg, engine=StubEngine(), llm=StubLLM(text=""),
                                 autostart=False, life=store)
                with TestClient(app) as client:
                    store.upsert_schedule([
                        {"title": "提交材料", "start_ts": NOW + 3600, "duration_min": 30},
                    ], "test", now=NOW)
                    body = client.post("/api/testing/reset", json={"all": True}).json()
                    self.assertTrue(body["ok"], body)
                    self.assertEqual(body["schedule_removed"], 1)
                    self.assertEqual(store.list_schedule(50, include_undated=True), [])
            finally:
                store.close()


if __name__ == "__main__":
    unittest.main()

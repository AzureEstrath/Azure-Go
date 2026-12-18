# -*- coding: utf-8 -*-
"""情景记忆 / 记忆簇：抽取、去重、簇索引、召回、高亮。

关键不变量：**情景摘要写入后不可改写**；相似情景只共享簇，不合并成一段。
"""

import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from app.element_memory import (ElementMemory, _dbscan_2d, _entities_from_text,
                                _freshness, _importance, extract_elements, relative_time)


class ExtractTest(unittest.TestCase):
    def test_extracts_user_elements_first(self):
        rows = extract_elements(
            "我今天很开心，因为发现了一家好吃的面馆。",
            "听起来不错，我也想去看看。",
            {"v": 0.8, "a": 0.6}, "Azure")
        self.assertTrue(rows)
        self.assertEqual(rows[0]["subject"], "玩家")
        self.assertIn(rows[0]["kind"], ("preference", "feeling", "fact"))
        self.assertTrue(any(r["subject"] == "Azure" for r in rows))

    def test_short_chatter_kept_bounded(self):
        rows = extract_elements("嗯。", "好。", {}, "Azure")
        self.assertEqual(rows, [])


class ImportanceAndGraphTest(unittest.TestCase):
    def test_importance_tiers(self):
        daily = _importance("今天收拾了书桌", "fact", {})
        plan = _importance("明天下午三点开组会", "plan", {})
        promise = _importance("我答应你明天一定交报告", "plan", {})
        self.assertLess(daily, plan)
        self.assertLess(plan, promise)
        self.assertGreaterEqual(promise, 0.85)

    def test_freshness_grace_then_decay(self):
        self.assertEqual(_freshness(0, 7 * 86400), 1.0)
        f = _freshness(0, 37 * 86400)          # 30 天衰减
        self.assertGreater(f, 0.30)
        self.assertLess(f, 0.40)

    def test_relative_time_labels(self):
        now = 100 * 86400.0
        self.assertEqual(relative_time(now, now), "今天")
        self.assertEqual(relative_time(now - 86400, now), "昨天")
        self.assertEqual(relative_time(now - 21 * 86400, now), "21天前")
        self.assertEqual(relative_time(now - 90 * 86400, now), "3个月前")

    def test_entities_from_text(self):
        rows = _entities_from_text("今天去图书馆借了《有机化学》，还准备考试。")
        names = {n for n, _k in rows}
        self.assertIn("图书馆", names)
        self.assertIn("有机化学", names)
        self.assertIn("考试", names)


class DreamMaintenanceTest(unittest.TestCase):
    def test_low_retention_goes_dormant_and_keeps_promises(self):
        with tempfile.TemporaryDirectory() as d:
            mem = ElementMemory(os.path.join(d, "m.db"), assistant_name="Azure")
            now = 2000 * 86400.0
            old = now - 40 * 86400.0
            try:
                a = mem.remember_turn("今天收拾了书桌。", "整齐多了。",
                                      {"v": 0.5, "a": 0.5}, ts=old)
                b = mem.remember_turn("我答应你明天一定交报告。", "我记着了。",
                                      {"v": 0.6, "a": 0.6}, ts=old)
                info = mem.maintain(now=now)
                self.assertGreaterEqual(info["dormant"], 1)
                rows = {int(r["id"]): str(r["status"])
                        for r in mem._db.execute("SELECT id,status FROM episodes").fetchall()}
                self.assertEqual(rows[a], "dormant")
                self.assertEqual(rows[b], "active")
                self.assertEqual(mem.recall("书桌", now=now), "")
            finally:
                mem.close()


class EpisodeMemoryTest(unittest.TestCase):
    def setUp(self):
        self.dir = tempfile.TemporaryDirectory()
        self.mem = ElementMemory(os.path.join(self.dir.name, "elements.db"),
                                 embed_fn=None, assistant_name="Azure")

    def tearDown(self):
        self.mem.close()
        self.dir.cleanup()

    def test_dedupe_same_turn(self):
        first = self.mem.remember_turn("我今天去图书馆借了书。", "听起来不错。", ts=1000)
        again = self.mem.remember_turn("我今天去图书馆借了书。", "听起来不错。", ts=1001)
        self.assertGreater(first, 0)
        self.assertEqual(again, 0)

    def test_recall_returns_at_most_five_with_relative_time(self):
        now = 100 * 86400.0
        for i in range(6):
            self.mem.remember_turn("今天去图书馆借了一本书，编号%d。" % i, "好呀。",
                                   {"v": 0.6, "a": 0.5}, ts=now - i * 86400.0)
        note = self.mem.recall("图书馆", now=now, limit=5)
        self.assertEqual(note.count("\n- "), 5)
        self.assertIn("今天", note)
        self.assertIn("情景记忆", note)

    def test_keyword_recall_and_highlight(self):
        self.mem.remember_turn("我最近在学有机化学，觉得很有意思。",
                               "有机化学确实有趣。", {"v": 0.7}, ts=1000)
        note = self.mem.recall("有机化学", now=1001)
        self.assertIn("有机化学", note)
        rows = self.mem.recent_highlights(5, days=7, now=1001)
        self.assertTrue(rows)
        self.assertIn("有机化学", rows[0]["summary"])

    def test_stats(self):
        self.mem.remember_turn("今天整理了一下书桌。", "整齐多了。", ts=1000)
        stats = self.mem.stats()
        self.assertTrue(stats["enabled"])
        self.assertEqual(stats["episodes"], 1)
        self.assertGreaterEqual(stats["clusters"], 1)
        self.assertGreaterEqual(stats["elements"], 1)

    def test_similar_episodes_share_cluster_but_stay_separate(self):
        """相似情景只共享簇，**不合并摘要**——这是防记忆混乱的核心。"""
        mem = ElementMemory(os.path.join(self.dir.name, "cluster.db"),
                            embed_fn=lambda text, query=False: [1.0, 0.0],
                            assistant_name="Azure")
        try:
            a = mem.remember_turn("今天去图书馆借书。", "好呀。", ts=1000)
            b = mem.remember_turn("顺便在图书馆看了会儿报。", "不错。", ts=1100)
            self.assertGreater(a, 0)
            self.assertGreater(b, 0)
            self.assertNotEqual(a, b, "两轮必须保留为两条独立情景")
            stats = mem.stats()
            self.assertEqual(stats["episodes"], 2)
            self.assertEqual(stats["clusters"], 1, "相似主题应只形成一个索引簇")
            rows = mem._db.execute(
                "SELECT summary FROM episodes ORDER BY id").fetchall()
            summaries = [str(r["summary"]) for r in rows]
            self.assertEqual(len(summaries), 2)
            self.assertIn("借书", summaries[0])
            self.assertIn("看了会儿报", summaries[1])
            self.assertNotIn("借书", summaries[1], "后一条不能被合并进前一条")
        finally:
            mem.close()

    def test_recall_does_not_cross_topics(self):
        """两条不同情景不能互相召回——防止「借书」和「火锅」串成一段。"""
        self.mem.remember_turn("今天去图书馆借了一本讲有机化学的书。", "好呀。", ts=1000)
        self.mem.remember_turn("晚上想吃火锅。", "好呀。", ts=1010)
        book = self.mem.recall("有机化学 书", now=1020)
        self.assertIn("有机化学", book)
        self.assertNotIn("火锅", book)
        hot = self.mem.recall("火锅", now=1020)
        self.assertIn("火锅", hot)
        self.assertNotIn("有机化学", hot)
        self.assertEqual(self.mem.recall("今天天气怎么样", now=1020), "")

    def test_dbscan_groups_close_emotions_and_keeps_noise(self):
        labels = _dbscan_2d([(1, 0.60, 0.40), (2, 0.62, 0.42),
                             (3, 0.58, 0.38), (4, 0.95, 0.95)], 0.12, 2)
        self.assertEqual(labels[1], labels[2])
        self.assertEqual(labels[1], labels[3])
        self.assertEqual(labels[4], -1)

    def test_emotional_chain_uses_soft_cluster(self):
        self.mem.remember_turn("今天很平静地看了会儿书。", "好呀。",
                               {"v": 0.60, "a": 0.40}, ts=1000)
        self.mem.remember_turn("整理了一下房间。", "不错。",
                               {"v": 0.62, "a": 0.42}, ts=1010)
        self.mem.remember_turn("给朋友回了消息。", "嗯。",
                               {"v": 0.58, "a": 0.38}, ts=1020)
        self.mem.remember_turn("今天特别兴奋地去跑步。", "真好。",
                               {"v": 0.95, "a": 0.95}, ts=1030)
        chain = self.mem.emotional_chain("很平静", limit=3)
        summaries = [x["summary"] for x in chain]
        self.assertGreaterEqual(len(chain), 2)
        self.assertTrue(any("书" in s for s in summaries))
        self.assertTrue(any("房间" in s or "朋友" in s for s in summaries))
        self.assertFalse(any("跑步" in s for s in summaries),
                         "情绪差很远的情景不应被轻链拉进来")

    def test_element_emotion_splits_soft_clusters(self):
        """元素自带的情绪也要参与轻度聚类：难过与开心不能被全局心情抹平。"""
        self.mem.remember_turn("今天很难过，心情很低落。", "抱抱你。",
                               {"v": 0.6, "a": 0.5}, ts=1000)
        self.mem.remember_turn("还是有点难过。", "我在。",
                               {"v": 0.6, "a": 0.5}, ts=1010)
        self.mem.remember_turn("今天特别开心，发现了一家很好吃的小店。", "真好呀。",
                               {"v": 0.6, "a": 0.5}, ts=1020)
        self.mem.remember_turn("现在心情还是很好，想起那家店就开心。", "那就好。",
                               {"v": 0.6, "a": 0.5}, ts=1030)
        rows = self.mem._db.execute(
            "SELECT emo_cluster FROM episodes WHERE emo_cluster > 0").fetchall()
        clusters = {int(r["emo_cluster"]) for r in rows}
        self.assertGreaterEqual(len(clusters), 2)
        chain = self.mem.emotional_chain("很难过", limit=3)
        self.assertTrue(chain)
        self.assertFalse(any("开心" in x["summary"] for x in chain))

    def test_different_topics_make_different_clusters(self):
        mem = ElementMemory(os.path.join(self.dir.name, "split.db"),
                            embed_fn=lambda text, query=False:
                            [1.0, 0.0] if "图书" in text else [0.0, 1.0],
                            assistant_name="Azure")
        try:
            mem.remember_turn("今天去图书馆借书。", "好呀。", ts=1000)
            mem.remember_turn("晚上想吃点火锅。", "好呀。", ts=1100)
            self.assertEqual(mem.stats()["clusters"], 2)
            self.assertEqual(mem.stats()["episodes"], 2)
        finally:
            mem.close()

    def test_graph_walk_bridges_by_recurring_entity(self):
        """同名实体（图书馆）出现在两条情景里时，图谱能把它们连起来。"""
        a = self.mem.remember_turn("今天去图书馆借了一本讲有机化学的书。", "好呀。", ts=1000)
        b = self.mem.remember_turn("下午在图书馆写完了作业。", "不错。", ts=1010)
        self.assertGreater(a, 0)
        self.assertGreater(b, 0)
        walked = self.mem._graph_walk([a], [a])
        self.assertIn(b, walked, "共享实体应把另一条情景带出来")

    def test_graph_walk_skips_person_hub(self):
        """助手名是每条情景都有的枢纽实体，不能拿来当桥（否则全库互相连通）。"""
        a = self.mem.remember_turn("今天收拾了书桌。", "整齐多了。", ts=1000)
        self.mem.remember_turn("把衣服洗了。", "辛苦啦。", ts=1010)
        self.assertEqual(self.mem._graph_walk([a], [a]), [])

    def test_force_event_writes_without_extracted_elements(self):
        eid = self.mem.remember_turn("嗯。", "", {"v": 0.6, "a": 0.5}, ts=1000,
                                     force=True, importance=0.78)
        self.assertGreater(eid, 0)
        row = self.mem._db.execute(
            "SELECT importance, element_count FROM episodes WHERE id = ?", (eid,)).fetchone()
        self.assertGreaterEqual(float(row["importance"]), 0.78)
        self.assertEqual(int(row["element_count"]), 1)

    def test_reopen_backfills_entity_edges_for_old_episodes(self):
        path = os.path.join(self.dir.name, "backfill.db")
        mem = ElementMemory(path, assistant_name="Azure")
        try:
            mem.remember_turn("今天去图书馆借了一本讲有机化学的书。", "好呀。", ts=1000)
            mem._db.execute("DELETE FROM episode_entities")
            mem._db.execute("DELETE FROM entities")
            mem._db.commit()
            self.assertEqual(
                mem._db.execute("SELECT COUNT(*) FROM episode_entities").fetchone()[0], 0)
        finally:
            mem.close()
        again = ElementMemory(path, assistant_name="Azure")
        try:
            self.assertGreater(
                again._db.execute("SELECT COUNT(*) FROM episode_entities").fetchone()[0], 0)
        finally:
            again.close()


if __name__ == "__main__":
    unittest.main()

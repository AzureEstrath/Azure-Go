"""另一位助手的近况（v4.8.0）：只读元数据 + 指纹去重 + 不泄漏明细。"""

import asyncio
import json
import os
import sqlite3
import sys
import tempfile
import time
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from app import cross_assistant as cross
from app.memory import MemoryStore


def _profile_db(path, *, games=12, interactions=30, mood=None):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    conn = sqlite3.connect(path)
    conn.execute("CREATE TABLE persona(key TEXT PRIMARY KEY, value TEXT, updated_ts REAL)")
    rows = {
        "games_total": json.dumps(games),
        "interactions_total": json.dumps(interactions),
        "last_game_ts": json.dumps(1000.0),
        "first_game_ts": json.dumps(500.0),
        "mood": json.dumps(mood or {"v": 0.68, "c": 0.55, "a": 0.40}),
    }
    for k, v in rows.items():
        conn.execute("INSERT INTO persona(key,value,updated_ts) VALUES(?,?,?)", (k, v, 1001.0))
    conn.commit()
    conn.close()


def _games_db(path, *, count=3, total_moves=540):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    conn = sqlite3.connect(path)
    conn.execute("CREATE TABLE games(id INTEGER PRIMARY KEY, ts REAL, move_count INTEGER, summary TEXT)")
    for i in range(count):
        conn.execute("INSERT INTO games(id,ts,move_count,summary) VALUES(?,?,?,?)",
                     (i + 1, 900.0 + i, total_moves // max(1, count), "SECRET_GAME_SUMMARY"))
    conn.commit()
    conn.close()


def _life_db(path, *, files=2):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    conn = sqlite3.connect(path)
    conn.execute("CREATE TABLE life_state(id INTEGER PRIMARY KEY, updated_ts REAL, state TEXT)")
    state = {"created_ts": 500.0, "last_interaction_ts": 1000.0,
             "mood": {"v": 0.68, "c": 0.55, "a": 0.40}, "mood_ts": 1000.0}
    conn.execute("INSERT INTO life_state(id,updated_ts,state) VALUES(1,?,?)",
                 (1000.0, json.dumps(state)))
    conn.execute("CREATE TABLE life_events(id INTEGER PRIMARY KEY AUTOINCREMENT, ts REAL, "
                 "kind TEXT, source TEXT, summary TEXT, meta TEXT, superseded_by INTEGER)")
    for i in range(files):
        conn.execute("INSERT INTO life_events(ts,kind,source,summary,meta,superseded_by) "
                     "VALUES(?,?,?,?,?,0)",
                     (950.0 + i, "files", "scan", "SECRET_FILE_NAME.pdf", "{}"))
    conn.commit()
    conn.close()


class ReadObservationTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = self.tmp.name
        _profile_db(os.path.join(self.root, "data", "profile.db"))
        _games_db(os.path.join(self.root, "data", "games.db"))
        _life_db(os.path.join(self.root, "data", "life.db"))

    def tearDown(self):
        self.tmp.cleanup()

    def test_reads_only_metadata_and_never_leaks_details(self):
        obs = cross.read_observation("bordeaux", self.root, now=1100.0)
        self.assertEqual(obs["other"], "azure")
        self.assertEqual(obs["games_count"], 3)
        self.assertEqual(obs["total_moves"], 540)
        self.assertEqual(obs["files_count"], 2)
        self.assertEqual(obs["interactions_total"], 30)
        text = cross.format_summary(obs)
        self.assertIn("Azure", text)
        self.assertIn("3 局", text)
        self.assertIn("2 次资料", text)
        self.assertNotIn("SECRET_FILE_NAME", text)
        self.assertNotIn("SECRET_GAME_SUMMARY", text)
        self.assertIn("不包含对方的聊天、记忆或日程细节", text)

    def test_missing_databases_degrade_to_empty(self):
        empty_root = tempfile.mkdtemp()
        try:
            self.assertEqual(cross.read_observation("bordeaux", empty_root, now=1.0), {})
        finally:
            os.rmdir(empty_root)

    def test_fingerprint_changes_with_activity_not_with_time(self):
        a = cross.read_observation("bordeaux", self.root, now=1100.0)
        b = cross.read_observation("bordeaux", self.root, now=1200.0)
        b["mood_ts"] = 1200.0                 # 只有情绪时间戳变化，不应触发重写
        self.assertEqual(cross.fingerprint(a), cross.fingerprint(b))
        games_db = os.path.join(self.root, "data", "games.db")
        conn = sqlite3.connect(games_db)
        conn.execute("INSERT INTO games(id,ts,move_count,summary) VALUES(4,1100,180,'x')")
        conn.commit()
        conn.close()
        c = cross.read_observation("bordeaux", self.root, now=1200.0)
        self.assertNotEqual(cross.fingerprint(a), cross.fingerprint(c))


class DedupeWriteTest(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.root = self.tmp.name
        _profile_db(os.path.join(self.root, "data", "profile.db"))
        _games_db(os.path.join(self.root, "data", "games.db"))
        _life_db(os.path.join(self.root, "data", "life.db"))
        self.mem_path = os.path.join(self.root, "memory.db")
        self.store = MemoryStore(self.mem_path, embed_fn=None)

    def tearDown(self):
        try:
            self.store.close()
        finally:
            self.tmp.cleanup()

    class _Mem:
        def __init__(self, store):
            self.store = store
            self.available = True
            self.cross_assistant_enabled = True

    class _Cfg:
        assistant_id = "bordeaux"
        cross_assistant_enabled = True
        cross_assistant_interval_min = 0
        cross_assistant_mood_interval_min = 0
        cross_assistant_mood_delta = 0.12

    def _service(self, clock):
        return cross.CrossAssistantService(
            self._Cfg(), self._Mem(self.store), backend_root=self.root,
            enabled=True, now_fn=lambda: clock[0])

    def test_same_fingerprint_writes_once_and_changed_activity_writes_again(self):
        clock = [1000.0]
        svc = self._service(clock)
        asyncio.run(svc.maybe_observe("idle"))
        rows = self.store.recent_by_kind("other_assistant", 10)
        self.assertEqual(len(rows), 1)

        clock[0] += 61.0
        asyncio.run(svc.maybe_observe("idle"))
        self.assertEqual(len(self.store.recent_by_kind("other_assistant", 10)), 1)

        # 新一局棋：活动指纹变化 ⇒ 写一条新的，旧条 supersede。
        conn = sqlite3.connect(os.path.join(self.root, "data", "games.db"))
        conn.execute("INSERT INTO games(id,ts,move_count,summary) VALUES(9,1100,180,'x')")
        conn.commit()
        conn.close()
        clock[0] += 61.0
        asyncio.run(svc.maybe_observe("idle"))
        rows = self.store.recent_by_kind("other_assistant", 10)
        self.assertEqual(len(rows), 1)
        self.assertNotIn("SECRET", "".join(str(r.get("text", "")) for r in rows))


class MemoryNoteTest(unittest.TestCase):
    def test_other_note_is_wrapped_and_keeps_privacy_boundary(self):
        with tempfile.TemporaryDirectory() as tmp:
            store = MemoryStore(os.path.join(tmp, "memory.db"), embed_fn=None)
            store.write("Azure 那边的近况：下过 3 局棋。",
                        kind="other_assistant", tag="other:azure",
                        meta={"other": "azure", "other_name": "Azure"})
            from app.memory_service import MemoryService

            class _Cfg:
                assistant_name = "Bordeaux"
                memory_enabled = False
                cross_assistant_enabled = True

            mem = MemoryService(_Cfg())
            mem.store = store
            mem.cross_assistant_enabled = True
            note = mem.other_note()
            self.assertIn("另一位助手", note)
            self.assertIn("Azure", note)
            self.assertIn("你看不到对方的聊天、记忆与日程细节", note)
            store.close()

    def test_other_note_names_the_other_even_without_records(self):
        """没有近况记录时也必须报出对方名字：模型不能连「另一位是谁」都不知道。"""
        with tempfile.TemporaryDirectory() as tmp:
            store = MemoryStore(os.path.join(tmp, "memory.db"), embed_fn=None)
            from app.memory_service import MemoryService

            class _Cfg:
                assistant_name = "Bordeaux"
                memory_enabled = False
                cross_assistant_enabled = True

            mem = MemoryService(_Cfg())
            mem.store = store
            mem.cross_assistant_enabled = True
            note = mem.other_note()
            self.assertIn("Azure", note)
            self.assertIn("存在", note)
            self.assertNotIn("近况", note)       # 没有记录就不编造动态
            store.close()


if __name__ == "__main__":
    unittest.main()

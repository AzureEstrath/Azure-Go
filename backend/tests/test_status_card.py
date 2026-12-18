# -*- coding: utf-8 -*-
"""对外标签：挑高亮、写卡片、给另一位助手看的提示词。"""

import os
import sys
import tempfile
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from app import status_card


class PickHighlightTest(unittest.TestCase):
    def test_prefers_positive_or_interesting(self):
        rows = [
            {"summary": "今天把日程重新排了一遍，没什么特别的。", "ts": 1000, "mood": {"v": 0.5}},
            {"summary": "今天发现了一家很好吃的小店，开心。", "ts": 900, "mood": {"v": 0.9}},
            {"summary": "晚上看了会儿棋谱。", "ts": 1100, "mood": {"v": 0.5}},
        ]
        got = status_card.pick_highlight(rows, now=1100)
        self.assertIn("小店", got)

    def test_excludes_recent(self):
        rows = [{"summary": "今天发现了一家很好吃的小店，开心。", "ts": 900, "mood": {"v": 0.9}}]
        first = status_card.pick_highlight(rows, now=1000)
        self.assertTrue(first)
        self.assertEqual(status_card.pick_highlight(rows, now=1000, exclude=[first]), "")


class CardFileTest(unittest.TestCase):
    def test_refresh_and_peers_note(self):
        with tempfile.TemporaryDirectory() as d:
            status_card.refresh(d, "bordeaux", "Bordeaux", mood={"v": 0.8, "c": 0.7, "a": 0.6},
                                episodes=[{"summary": "今天发现了一家很好吃的小店，开心。",
                                           "ts": 900, "mood": {"v": 0.9}}], now=1000)
            card = status_card.read_card(d, "bordeaux")
            self.assertEqual(card["name"], "Bordeaux")
            self.assertIn("小店", card["highlight"]["text"])
            note = status_card.peers_note("azure", d, now=1000)
            self.assertIn("Bordeaux", note)
            self.assertIn("小店", note)
            self.assertNotIn("Azure：", note)


if __name__ == "__main__":
    unittest.main()

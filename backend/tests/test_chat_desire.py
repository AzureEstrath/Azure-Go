# -*- coding: utf-8 -*-
"""语言欲望分层：话题状态、四层权重、问句预算与分寸提示。"""

import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from app import chat_desire

SAT_HIST = [
    {"role": "user", "content": "今天有机化学课讲了反应机理。"},
    {"role": "assistant", "content": "听起来挺难的，你听懂了吗？"},
    {"role": "user", "content": "有机化学的反应机理还是有点绕。"},
    {"role": "assistant", "content": "要不要从第一步慢慢捋？"},
    {"role": "user", "content": "有机化学的机理我看了两遍。"},
    {"role": "assistant", "content": "两遍已经很多了。"},
    {"role": "user", "content": "有机化学还是没搞懂。"},
    {"role": "assistant", "content": "那我们先停在这儿，别硬啃。"},
]


class DesireAnalyzeTest(unittest.TestCase):
    def test_question_prioritizes_topic(self):
        a = chat_desire.analyze([], "你觉得有机化学难吗？", {"v": 0.5, "c": 0.5, "a": 0.5})
        self.assertEqual(a["act"], "question")
        self.assertGreater(a["weights"]["topic"], a["weights"]["empty"])
        self.assertIn("先把问题答清楚", chat_desire.note(a))

    def test_short_ack_gives_space(self):
        a = chat_desire.analyze([], "嗯嗯", {"v": 0.5, "c": 0.5, "a": 0.5})
        self.assertEqual(a["act"], "ack")
        self.assertGreater(a["weights"]["empty"], a["weights"]["topic"])
        self.assertIn("不要借机展开长篇", chat_desire.note(a))
        self.assertLessEqual(chat_desire.adjust_budget(400, a), 180)

    def test_saturated_topic_opens_empty_layer(self):
        a = chat_desire.analyze(SAT_HIST, "有机化学还是没搞懂。",
                                {"v": 0.5, "c": 0.5, "a": 0.5})
        self.assertTrue(a["saturated"])
        self.assertGreaterEqual(a["topic_turns"], 3)
        self.assertGreater(a["weights"]["empty"], a["weights"]["topic"])
        self.assertIn("信息增量低", chat_desire.note(a))
        self.assertLessEqual(chat_desire.adjust_budget(400, a), 260)

    def test_emotion_is_modulation_not_topic(self):
        a = chat_desire.analyze([], "我今天特别难过。", {"v": 0.1, "c": 0.4, "a": 0.3})
        self.assertEqual(a["act"], "emotional")
        self.assertEqual(max(a["weights"], key=a["weights"].get), "emotion")
        self.assertIn("先接住", chat_desire.note(a))

    def test_memory_cue_lifts_memory_layer(self):
        a = chat_desire.analyze([], "你还记得上次说的那家店吗？",
                                {"v": 0.5, "c": 0.6, "a": 0.5},
                                memory_text="上次你说发现了一家小店。")
        self.assertTrue(a["memory_cue"])
        self.assertGreater(a["weights"]["memory"], 0.2)
        self.assertIn("最多一条", chat_desire.note(a))

    def test_question_budget_stops_interrogation(self):
        hist = [
            {"role": "assistant", "content": "你今天忙吗？"},
            {"role": "user", "content": "还行。"},
            {"role": "assistant", "content": "那晚上想吃点什么？"},
        ]
        a = chat_desire.analyze(hist, "嗯。", {"v": 0.5, "c": 0.5, "a": 0.5})
        self.assertEqual(a["ask_budget"], 0)
        self.assertIn("不要追问", chat_desire.note(a))

    def test_extreme_emotion_can_take_topic(self):
        a = chat_desire.analyze([], "陪我说说话吧", {"v": 0.05, "c": 0.4, "a": 0.95})
        self.assertTrue(a["extreme_emotion"])
        self.assertEqual(max(a["weights"], key=a["weights"].get), "emotion")
        self.assertIn("允许短暂抢话题", chat_desire.note(a))

    def test_low_curiosity_stops_questions(self):
        a = chat_desire.analyze([], "随便聊聊", {"v": 0.5, "c": 0.30, "a": 0.5})
        self.assertEqual(a["ask_budget"], 0)
        self.assertIn("好奇心不高", chat_desire.note(a))

    def test_high_curiosity_keeps_one_question(self):
        a = chat_desire.analyze([], "随便聊聊", {"v": 0.5, "c": 0.80, "a": 0.5})
        self.assertEqual(a["ask_budget"], 1)

    def test_empty_analysis_safe(self):
        self.assertEqual(chat_desire.note({}), "")
        self.assertEqual(chat_desire.adjust_budget(400, {}), 400)


if __name__ == "__main__":
    unittest.main()

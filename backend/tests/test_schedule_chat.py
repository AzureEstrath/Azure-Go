"""聊天 → 日程判断器（纯逻辑 + StubLLM，不触网）。"""

import datetime
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from app import schedule_chat
from helpers import StubLLM

NOW = datetime.datetime(2026, 10, 28, 10, 0).timestamp()


class GateTest(unittest.IsolatedAsyncioTestCase):
    def test_plain_chat_skips_llm(self):
        for text in ("有点累", "你喜欢什么颜色", "陪我聊会儿"):
            self.assertFalse(schedule_chat.looks_schedulable(text), text)

    def test_time_or_task_cue_is_a_candidate(self):
        for text in ("明天下午三点开会", "周五之前要交报告", "提醒我买牛奶",
                     "下周三答辩", "晚上八点半健身"):
            self.assertTrue(schedule_chat.looks_schedulable(text), text)

    def test_short_supplement_needs_candidates(self):
        """v4.5.3：待定条目正在细化时，「心理课」这种短补充也要放行；没有候选时不放行。"""
        self.assertFalse(schedule_chat.looks_schedulable("心理课"))
        self.assertTrue(schedule_chat.looks_schedulable("心理课", True))
        self.assertTrue(schedule_chat.looks_schedulable("参加心理课", True))
        self.assertFalse(schedule_chat.looks_schedulable("好累", True))

    async def test_extract_skips_gate_without_calling_llm(self):
        llm = StubLLM(text='{"schedule": true, "items": [{"title": "随便"}]}')
        self.assertEqual(await schedule_chat.extract(llm, "有点累", now=NOW), [])
        self.assertEqual(len(llm.calls), 0)


class ExtractTest(unittest.IsolatedAsyncioTestCase):
    async def test_schedule_false_creates_nothing(self):
        llm = StubLLM(text='{"schedule": false}')
        self.assertEqual(await schedule_chat.extract(llm, "明天好忙", now=NOW), [])
        self.assertEqual(len(llm.calls), 1)

    async def test_false_with_items_is_accepted_when_player_asked_to_record(self):
        """v5.3.2：模型列出条目却写 schedule=false 时，「帮我记一下」以条目为准。"""
        llm = StubLLM(text=(
            '{"schedule": false, "items": [{"relative_date": "明天", "day_part": "晚上", '
            '"time": "19:00", "end_time": "20:00", "title": "有一个活动"}]}'))
        items = await schedule_chat.extract(
            llm, "明天晚上19：00-20：00我有一个活动，Snowink你帮我记一下吧", now=NOW)
        self.assertEqual(len(items), 1)
        self.assertEqual(items[0]["start_time"], "19:00")
        self.assertIn("活动", items[0]["title"])

    async def test_false_with_items_stays_empty_without_record_request(self):
        llm = StubLLM(text='{"schedule": false, "items": [{"time": "19:00", "title": "好忙"}]}')
        self.assertEqual(await schedule_chat.extract(llm, "明天晚上好忙", now=NOW), [])

    async def test_prompt_requires_true_when_asked_to_record(self):
        llm = StubLLM(text='{"schedule": false}')
        await schedule_chat.extract(llm, "明天晚上七点有个活动，帮我记一下", now=NOW)
        prompt = str(llm.calls[0][0][-1].get("content", ""))
        self.assertIn("不是问你自己的事", prompt)
        self.assertIn("自相矛盾", prompt)

    async def test_prompt_asks_for_all_time_bearing_items(self):
        """v4.4.1：一句话里同时有「有活动」和「我打算去」时，不能只保留一个。"""
        llm = StubLLM(text='{"schedule": false}')
        await schedule_chat.extract(
            llm, "明天早上九点半有活动，但我打算八点先去食堂看看", now=NOW)
        prompt = str(llm.calls[0][0][-1].get("content", ""))
        self.assertIn("多个不同的日期", prompt)
        self.assertIn("固定安排", prompt)

    async def test_timed_item_is_normalized(self):
        llm = StubLLM(text=(
            '```json\n{"schedule": true, "items": ['
            '{"date": "2026-10-28", "time": "15:30", "title": "评审",'
            ' "location": "会议室", "priority": 80, "duration_min": 60}]}\n```'))
        items = await schedule_chat.extract(llm, "今天下午三点半有评审", now=NOW)
        self.assertEqual(len(items), 1)
        it = items[0]
        self.assertEqual(it["title"], "评审")
        self.assertEqual(it["start_time"], "15:30")
        self.assertEqual(it["location"], "会议室")
        self.assertEqual(it["priority"], 80)
        self.assertEqual(it["kind"], "task")
        self.assertGreater(it["start_ts"], 0.0)

    async def test_bare_array_is_accepted(self):
        llm = StubLLM(text='[{"time": "18:00", "title": "取快递"}]')
        items = await schedule_chat.extract(llm, "晚上六点取快递", now=NOW)
        self.assertEqual(len(items), 1)
        self.assertEqual(items[0]["title"], "取快递")

    async def test_schedule_list_shorthand_is_accepted(self):
        llm = StubLLM(text='{"schedule": [{"time": "18:00", "title": "取快递"}]}')
        items = await schedule_chat.extract(llm, "晚上六点取快递", now=NOW)
        self.assertEqual(len(items), 1)

    async def test_invalid_output_is_silent(self):
        for out in ("嗯~ 好的呀。", "", "```json\n{", "调用出错：HTTP 401"):
            llm = StubLLM(text=out)
            self.assertEqual(
                await schedule_chat.extract(llm, "明天下午三点开会", now=NOW), [], out)

    async def test_past_event_is_dropped(self):
        llm = StubLLM(text=(
            '{"schedule": true, "items": ['
            '{"date": "2026-10-27", "time": "15:00", "title": "昨天的会"}]}'))
        self.assertEqual(
            await schedule_chat.extract(llm, "昨天下午三点开会", now=NOW), [])

    async def test_undated_task_is_kept(self):
        llm = StubLLM(text='{"schedule": true, "items": [{"title": "买牛奶"}]}')
        items = await schedule_chat.extract(llm, "提醒我买牛奶", now=NOW)
        self.assertEqual(len(items), 1)
        self.assertEqual(items[0]["when_text"], "待定")

    async def test_undeclared_time_still_creates_placeholder(self):
        """v4.5.0：只说了「要卖个东西」、没给时间也要留下一条待定记录。"""
        llm = StubLLM(text='{"schedule": true, "items": [{"title": "卖东西"}]}')
        items = await schedule_chat.extract(llm, "我这周末要卖个东西", now=NOW)
        self.assertEqual(len(items), 1)
        self.assertEqual(items[0]["title"], "卖东西")
        self.assertEqual(items[0]["when_text"], "待定")
        self.assertEqual(items[0]["start_ts"], 0.0)
        self.assertEqual(items[0]["refine_id"], 0)

    async def test_candidates_and_context_reach_the_prompt(self):
        """细化候选（id + 标题）与最近对话都要进提示词，模型才有依据填 refine_id。"""
        llm = StubLLM(text='{"schedule": false}')
        await schedule_chat.extract(
            llm, "活动是参加心理课", now=NOW,
            context_text="欸？部署者大人有活动吗？关于什么的呢？",
            candidates=[{"id": 42, "title": "活动", "when_text": "待定",
                         "status": "planned", "kind": "task", "period": "", "start_ts": 0.0}])
        prompt = str(llm.calls[0][0][-1].get("content", ""))
        self.assertIn("id=42", prompt)
        self.assertIn("refine_id", prompt)
        self.assertIn("最近对话", prompt)
        self.assertIn("活动吗", prompt)

    async def test_refine_id_is_kept_and_dirty_values_dropped(self):
        llm = StubLLM(text=(
            '{"schedule": true, "items": ['
            '{"title": "心理课", "refine_id": 42},'
            '{"title": "摆摊", "refine_id": -3}]}'))
        items = await schedule_chat.extract(llm, "活动是参加心理课", now=NOW)
        self.assertEqual([it["title"] for it in items], ["心理课", "摆摊"])
        self.assertEqual(items[0]["refine_id"], 42)
        self.assertEqual(items[1]["refine_id"], 0)

    async def test_refine_id_is_limited_to_given_candidates(self):
        """v4.5.0 加固：只认候选里给模型看过的 id，编出来的 id 一律当新建。"""
        llm = StubLLM(text=(
            '{"schedule": true, "items": ['
            '{"title": "心理课", "refine_id": 9},'
            '{"title": "摆摊", "refine_id": 7}]}'))
        items = await schedule_chat.extract(
            llm, "活动是参加心理课，还要摆摊", now=NOW,
            candidates=[{"id": 7, "title": "卖东西", "when_text": "待定"}])
        self.assertEqual([it["refine_id"] for it in items], [0, 7])
        # 候选为空（没有可细化的条目）时也不许凭空指一个 id。
        llm2 = StubLLM(text='{"schedule": true, "items": [{"title": "心理课", "refine_id": 7}]}')
        items2 = await schedule_chat.extract(
            llm2, "活动是参加心理课", now=NOW, candidates=[])
        self.assertEqual(items2[0]["refine_id"], 0)

    async def test_short_supplement_reaches_llm_with_candidates(self):
        """v4.5.3：只回「心理课」时，有候选也要让模型看一眼并填回 refine_id。"""
        llm = StubLLM(text='{"schedule": true, "items": ['
                           '{"title": "参加心理课", "refine_id": 7}]}')
        items = await schedule_chat.extract(
            llm, "心理课", now=NOW,
            candidates=[{"id": 7, "title": "有个活动", "when_text": "待定"}])
        self.assertEqual(len(llm.calls), 1)
        self.assertEqual(len(items), 1)
        self.assertEqual(items[0]["refine_id"], 7)
        self.assertEqual(items[0]["title"], "参加心理课")

    def test_refine_candidates_skip_courses_and_closed(self):
        rows = [
            {"id": 42, "title": "活动", "when_text": "待定", "status": "planned",
             "kind": "task", "period": "", "start_ts": 0.0},
            {"id": 43, "title": "有机化学", "status": "planned", "kind": "course",
             "period": "1-2", "start_ts": NOW + 22 * 3600},
            {"id": 44, "title": "旧约定", "status": "done", "kind": "task",
             "period": "", "start_ts": NOW + 3600},
        ]
        ids = [it["id"] for it in schedule_chat.refine_candidates(rows, now=NOW)]
        self.assertEqual(ids, [42])


class CancelTest(unittest.IsolatedAsyncioTestCase):
    """v4.2.7：语言理解取消日程——规则先匹配现有标题，拿不准再让 LLM 结合上下文。"""

    ITEMS = [
        {"id": 223, "title": "去拿外卖", "when_text": "2026-10-29 周四 23:00",
         "start_ts": NOW + 13 * 3600, "status": "planned", "kind": "task",
         "source": "chat", "period": ""},
        {"id": 222, "title": "电脑线上会议", "when_text": "2026-10-30 周五 15:00",
         "start_ts": NOW + 29 * 3600, "status": "planned", "kind": "task",
         "source": "chat", "period": ""},
        {"id": 219, "title": "有机化学", "when_text": "2026-10-29 周四 第1-2节",
         "start_ts": NOW + 22 * 3600, "status": "planned", "kind": "course",
         "source": "scan", "period": "1-2"},
    ]

    def test_cancel_gate(self):
        for text in ("我不吃了，已经退掉了", "会议取消了吗", "算了别提醒我", "不去了"):
            self.assertTrue(schedule_chat.looks_cancellable(text), text)
        for text in ("外卖真好吃", "明天下午三点开会", "我有点累"):
            self.assertFalse(schedule_chat.looks_cancellable(text), text)

    async def test_question_never_cancels(self):
        llm = StubLLM(text='{"cancel_ids": [222]}')
        ids = await schedule_chat.extract_cancellations(
            llm, "会议取消了吗？", "线上会议", self.ITEMS, now=NOW)
        self.assertEqual(ids, [])
        self.assertEqual(llm.calls, [])

    async def test_rule_matches_takeout_from_recent_context(self):
        llm = StubLLM(text='{"cancel_ids": [222]}')
        context = "外卖今晚23:00才送到，提醒我去拿 / 好嘞！定好23:00的闹钟，到时候叫你"
        ids = await schedule_chat.extract_cancellations(
            llm, "我不吃了，已经退掉了", context, self.ITEMS, now=NOW)
        self.assertEqual(ids, [223])
        self.assertEqual(llm.calls, [], "规则命中时不应再调 LLM")

    def test_course_is_never_cancelled_by_chat(self):
        ids = schedule_chat.match_cancellations(
            "取消有机化学", "有机化学", self.ITEMS, now=NOW)
        self.assertEqual(ids, [])

    async def test_old_item_outside_window_is_ignored(self):
        old = [{"id": 9, "title": "去拿外卖", "when_text": "昨天 23:00",
                "start_ts": NOW - 12 * 3600, "status": "planned", "kind": "task"}]
        self.assertEqual(schedule_chat.match_cancellations(
            "外卖不要了", "外卖", old, now=NOW), [])

    async def test_llm_fallback_when_rule_is_ambiguous(self):
        llm = StubLLM(text='{"cancel_ids": [222]}')
        ids = await schedule_chat.extract_cancellations(
            llm, "那个不去了", "嗯，我们聊点别的", self.ITEMS, now=NOW)
        self.assertEqual(ids, [222])
        self.assertEqual(len(llm.calls), 1)

    async def test_invalid_or_unknown_ids_are_dropped(self):
        llm = StubLLM(text='{"cancel_ids": [999, "abc", 222]}')
        ids = await schedule_chat.extract_cancellations(
            llm, "那个不去了", "嗯，我们聊点别的", self.ITEMS, now=NOW)
        self.assertEqual(ids, [222])


class ConfirmationTest(unittest.TestCase):
    def test_timed_item_mentions_time_and_reminder(self):
        line = schedule_chat.confirmation([{
            "title": "评审", "when_text": "2026-10-28 周三 15:30-16:30"}])
        self.assertIn("评审", line)
        self.assertIn("10月28日", line)
        self.assertIn("提醒", line)
        self.assertNotIn("2026-", line)

    def test_undated_item_goes_to_todo(self):
        line = schedule_chat.confirmation([{"title": "买牛奶", "when_text": "待定"}])
        self.assertIn("买牛奶", line)
        self.assertIn("待办", line)

    def test_multiple_items_are_counted(self):
        line = schedule_chat.confirmation([
            {"title": "评审", "when_text": "2026-10-28 15:30"},
            {"title": "买牛奶", "when_text": "待定"},
        ])
        self.assertIn("2 件", line)
        self.assertIn("待办", line)

    def test_empty_items_returns_empty(self):
        self.assertEqual(schedule_chat.confirmation([]), "")
        self.assertEqual(schedule_chat.confirmation([{"title": ""}]), "")


if __name__ == "__main__":
    unittest.main()

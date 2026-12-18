# -*- coding: utf-8 -*-
"""桌游决策 / 群聊生成：解析稳健性与失败回退。"""
import os
import sys
import unittest

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from app import boardgame


class _LLM:
    def __init__(self, reply):
        self.reply = reply
        self.calls = []

    async def chat(self, messages, max_tokens=0, **kw):
        self.calls.append((messages, max_tokens, kw))
        if isinstance(self.reply, Exception):
            raise self.reply
        return self.reply


class _Agent:
    def __init__(self, reply):
        self.llm = _LLM(reply)


class ParseDecisionTest(unittest.TestCase):
    def test_json_choice_and_line(self):
        idx, line = boardgame.parse_decision(
            '{"choice": 3, "line": "我觉得先下弱光层。"}', 5)
        self.assertEqual(idx, 2)
        self.assertIn("弱光层", line)

    def test_plain_number_and_clamp(self):
        self.assertEqual(boardgame.parse_decision("选择 2", 3)[0], 1)
        self.assertEqual(boardgame.parse_decision("99", 3)[0], 2)
        self.assertEqual(boardgame.parse_decision("0", 3)[0], 0)

    def test_garbage_falls_back_to_first(self):
        idx, line = boardgame.parse_decision("嗯……都行吧", 4)
        self.assertEqual(idx, 0)
        self.assertIn("都行", line)

    def test_line_is_cleaned(self):
        _idx, line = boardgame.parse_decision(
            '{"choice": 1, "line": "[[tone:sigh]]\\n  好，听你的。  "}', 2)
        self.assertEqual(line, "好，听你的。")

    def test_decision_survives_newline_split_json(self):
        """实测模型会把 key 拆成 `"\\ntext"`；宽松解析仍要拿到 choice / line。"""
        raw = '{\n"choice":\n2,\n"line":\n"\n我先去透光层。\n"\n}'
        idx, line = boardgame.parse_decision(raw, 3)
        self.assertEqual(idx, 1)
        self.assertIn("透光层", line)


class ParseSayTest(unittest.TestCase):
    def test_json_text(self):
        self.assertEqual(boardgame.parse_say('{"text": "这局我先看你们。"}'), "这局我先看你们。")

    def test_raw_text_with_tags(self):
        self.assertEqual(boardgame.parse_say("[[mood:calm]] 别急，慢慢来。"), "别急，慢慢来。")

    def test_truncated_json_is_not_a_line(self):
        self.assertEqual(boardgame.parse_say('{"text": "棋'), "")

    def test_say_survives_newline_split_json(self):
        raw = '{\n"\ntext":\n"\n没有啊，我刚才只待命。\n"\n}'
        self.assertEqual(boardgame.parse_say(raw), "没有啊，我刚才只待命。")

    def test_failure_fallback_is_not_a_line(self):
        self.assertEqual(boardgame.parse_say('{"text": "唔...我脑子有点转不过来了"}'),
                         "唔...我脑子有点转不过来了")
        self.assertFalse(boardgame.valid_line("唔...我脑子有点转不过来了"))

    def test_fragments_are_rejected(self):
        self.assertFalse(boardgame.valid_line("棋"))
        self.assertFalse(boardgame.valid_line("还是"))
        self.assertFalse(boardgame.valid_line("这"))
        self.assertTrue(boardgame.valid_line("嗯"))
        self.assertTrue(boardgame.valid_line("我在。"))
        self.assertTrue(boardgame.valid_line("在呢。"))
        self.assertTrue(boardgame.valid_line("听着。"))
        self.assertTrue(boardgame.valid_line("在的呀。"))
        self.assertTrue(boardgame.valid_line("我去透光层找样本，你们呢？"))

    def test_prompt_has_group_context_actions_and_fact(self):
        msgs = boardgame.build_say_messages(_Agent('{"text": "你在海表右上角，行1·列6。"}'), {
            "state": "第1阶段，当前行动：你",
            "recent": "你：Azure我在哪\nAzure：等一下。\n你：我现在在哪",
            "recent_actions": "你 潜航进入 R1·C6",
            "trigger": "玩家：Azure 我现在在哪",
            "fact_hint": "你在海表·右上浅水角（行1·列6）；我也在这儿。",
            "addressed_to": "Azure",
            "assistant_name": "Azure",
        })
        user = msgs[-1]["content"]
        self.assertIn("群聊上下文", user)
        self.assertIn("你：我现在在哪", user)
        self.assertIn("最近行动", user)
        self.assertIn("行1·列6", user)
        self.assertIn("玩家点名了你", user)
        self.assertIn("不要编造地点", user)

    def test_addressed_prompt_requires_catching_the_line(self):
        """v6.0.3：被 @ 时必须接住玩家的话，不能用「我走这边」这类行动句敷衍。"""
        msgs = boardgame.build_say_messages(_Agent(""), {
            "state": "第1阶段", "recent": "你：@Snowink 他病不搭理，我懂了",
            "trigger": "玩家：@Snowink 他病不搭理，我懂了",
            "addressed_to": "Snowink", "assistant_name": "Snowink",
        })
        user = msgs[-1]["content"]
        self.assertIn("玩家点名了你", user)
        self.assertIn("先说明你在听", user)
        self.assertIn("行动句或敷衍句", user)


class PromptTest(unittest.TestCase):
    def test_decide_prompt_contains_state_and_candidates(self):
        msgs = boardgame.build_decide_messages(
            _Agent(""), {"state": "第1阶段", "candidates": "1. 下潜",
                         "count": 1, "mood": {"v": 0.8, "c": 0.2, "a": 0.6},
                         "assistant_name": "Azure"})
        text = msgs[-1]["content"]
        self.assertIn("第1阶段", text)
        self.assertIn("1. 下潜", text)
        self.assertIn("Azure", text)

    def test_say_prompt_soft_judges_real_life_topic(self):
        """v6.0.5：现实生活话题由模型软判断，不靠字表；先当朋友回应再打趣。"""
        msgs = boardgame.build_say_messages(_Agent(""), {
            "state": "第1阶段", "recent": "玩家：饿死了，有什么吃的推荐一下",
            "trigger": "玩家：饿死了，有什么吃的推荐一下",
            "assistant_name": "Snowink",
        })
        user = msgs[-1]["content"]
        self.assertIn("先软判断", user)
        self.assertIn("现实生活", user)
        self.assertIn("朋友", user)
        self.assertIn("不要把这句话翻译成局内行动", user)

    def test_say_prompt_contains_trigger(self):
        msgs = boardgame.build_say_messages(
            _Agent(""), {"state": "第1阶段", "recent": "玩家：先下哪层？",
                         "trigger": "玩家 @Azure", "assistant_name": "Azure"})
        text = msgs[-1]["content"]
        self.assertIn("先下哪层", text)
        self.assertIn("玩家 @Azure", text)

    def test_say_prompt_includes_last_self_and_no_repeat(self):
        msgs = boardgame.build_say_messages(
            _Agent(""), {"state": "第1阶段", "recent": "玩家：先下哪层？",
                         "last_self": "我去左舷看看。",
                         "trigger": "玩家 @Azure", "assistant_name": "Azure"})
        text = msgs[-1]["content"]
        self.assertIn("我去左舷看看。", text)
        self.assertIn("不要重复", text)

    def test_say_prompt_separates_own_and_table_chains(self):
        """v6.0.1：自己的聊天链 / 行动链 / 全局局势 / 聊天区聊天链分开写。"""
        msgs = boardgame.build_say_messages(_Agent(""), {
            "state": "第1阶段 · 所有玩家：Azure（你）在透光层",
            "recent": "你：先下哪层？\nAzure：我去透光层。",
            "own_lines": "我先去透光层看看。\n那我在下面等你们。",
            "action_chain": "你：潜航移动\nBordeaux：接舷掠夺",
            "own_actions": "潜航移动\n原地待命",
            "turn_now": "Azure",
            "trigger": "玩家：Azure 你在哪",
            "assistant_name": "Azure",
        })
        text = msgs[-1]["content"]
        self.assertIn("你自己的聊天链", text)
        self.assertIn("我先去透光层看看。", text)
        self.assertIn("最近行动（真实发生", text)
        self.assertIn("Bordeaux：接舷掠夺", text)
        self.assertIn("你自己最近的行动", text)
        self.assertIn("潜航移动", text)
        self.assertIn("唯一事实来源", text)
        self.assertIn("接着【你自己的聊天链】", text)
        self.assertIn("当前行动者】Azure", text)

    def test_decide_prompt_has_action_and_chat_chains(self):
        msgs = boardgame.build_decide_messages(_Agent(""), {
            "state": "第1阶段", "candidates": "1. 下潜", "count": 1,
            "recent": "你：先下哪层？", "own_lines": "我想去透光层。",
            "action_chain": "你：潜航移动", "own_actions": "潜航移动",
            "assistant_name": "Azure"})
        text = msgs[-1]["content"]
        self.assertIn("全局局势", text)
        self.assertIn("你自己的聊天链", text)
        self.assertIn("我想去透光层。", text)
        self.assertIn("最近行动（真实发生", text)
        self.assertIn("你自己最近的行动", text)
        self.assertIn("台词必须描述你这一手选中的那个行动", text)

    def test_say_prompt_has_denial_and_location_guard(self):
        """真实对话实测：模型会顺着「你是不是刚抢了样本」承认；这里加硬门卫。"""
        msgs = boardgame.build_say_messages(_Agent(""), {
            "state": "第1阶段", "recent": "你：你是不是刚抢了样本？",
            "trigger": "玩家：你是不是刚抢了样本？", "assistant_name": "Azure"})
        text = msgs[-1]["content"]
        self.assertIn("绝不顺着承认", text)
        self.assertIn("别把自己说成还没到或已经离开", text)

    def test_jealous_prompt_forbids_leaving_threat(self):
        msgs = boardgame.build_say_messages(_Agent(""), {
            "state": "第1阶段", "recent": "你：Bordeaux 真厉害。",
            "trigger": "玩家：Bordeaux 真厉害。", "intent": "jealous",
            "affinity": 0.9, "assistant_name": "Snowink"})
        text = msgs[-1]["content"]
        self.assertIn("我先走了", text)
        self.assertIn("别扯到抢样本", text)

    def test_say_prompt_has_persona_and_friend_tone(self):
        """v5.4.2：台词像朋友聊天，不靠禁词；意见题不许报坐标。"""
        msgs = boardgame.build_say_messages(
            _Agent(""), {"state": "第1阶段", "recent": "玩家：谁会赢？",
                         "trigger": "玩家：@Bordeaux 你们觉得哪个阵营会赢",
                         "intent": "win", "assistant_name": "Bordeaux"})
        system, user = msgs[0]["content"], msgs[-1]["content"]
        self.assertIn("不是客服", system)
        self.assertIn("朋友", system)
        self.assertIn("好胜", user)
        self.assertIn("看法题", user)
        self.assertIn("别报坐标", user)
        self.assertIn("不要照抄", user)

    def test_say_prompt_has_teammate_rally_note(self):
        """队友接话由 LLM 按上下文判断，不靠关键词检测。"""
        msgs = boardgame.build_say_messages(
            _Agent(""), {"state": "第1阶段",
                         "recent": "Snowink：科考队配合默契，赢面大。",
                         "trigger": "队友 Snowink 刚说：科考队配合默契，赢面大。",
                         "intent": "teammate", "assistant_name": "Bordeaux"})
        text = msgs[-1]["content"]
        self.assertIn("队友之间的接话", text)
        self.assertIn("别说丧气话", text)
        self.assertIn("给劲", text)
        self.assertIn("情绪", text)

    def test_say_prompt_has_quote_and_continue_notes(self):
        """QQ 式引用与「接着自己刚说的补一句」都要进提示词。"""
        msgs = boardgame.build_say_messages(
            _Agent(""), {"state": "第1阶段", "recent": "你：我在哪",
                         "trigger": "玩家：我在哪",
                         "reply_to": {"name": "你", "text": "我在哪"},
                         "assistant_name": "Azure"})
        text = msgs[-1]["content"]
        self.assertIn("你正在回复", text)
        self.assertIn("你：我在哪", text)

        msgs2 = boardgame.build_say_messages(
            _Agent(""), {"state": "第1阶段",
                         "recent": "你：我在哪\nAzure：你在 R1·C6。",
                         "last_self": "你在 R1·C6。",
                         "trigger": "接着你刚才那句「你在 R1·C6。」往下想一句",
                         "intent": "continue", "assistant_name": "Azure"})
        text2 = msgs2[-1]["content"]
        self.assertIn("你接在自己刚才那句话后面", text2)
        self.assertIn("不要重新回答玩家", text2)

    def test_faction_note_asks_teammates_to_rally(self):
        note = boardgame.faction_note({
            "faction": "pirate", "faction_name": "海盗团", "role": "船长",
            "players": [
                {"name": "你", "faction": "sci", "role": "首席科学家"},
                {"name": "Azure", "faction": "sci", "role": "深潜工程师"},
                {"name": "Bordeaux", "faction": "pirate", "role": "船长"},
                {"name": "Snowink", "faction": "pirate", "role": "潜航员"},
            ]})
        self.assertIn("Snowink", note)
        self.assertIn("同阵营是队友", note)
        self.assertIn("打气", note)

    def test_say_prompt_without_fact_does_not_push_location(self):
        msgs = boardgame.build_say_messages(
            _Agent(""), {"state": "第1阶段", "recent": "玩家：随便聊聊",
                         "trigger": "玩家：你们在干嘛", "assistant_name": "Azure"})
        text = msgs[-1]["content"]
        self.assertIn("别主动报坐标", text)


class SayDedupTest(unittest.IsolatedAsyncioTestCase):
    async def test_same_as_last_self_is_skipped(self):
        agent = _Agent('{"text": "我去左舷看看。"}')
        res = await boardgame.say(agent, {
            "state": "第1阶段", "trigger": "玩家：走哪边？",
            "last_self": "我去左舷看看。", "assistant_name": "Azure"})
        self.assertFalse(res["ok"])
        self.assertEqual(res["text"], "")

    async def test_failure_text_is_skipped(self):
        agent = _Agent('{"text": "唔...我脑子有点转不过来了"}')
        res = await boardgame.say(agent, {
            "state": "第1阶段", "trigger": "玩家：走哪边？",
            "assistant_name": "Azure"})
        self.assertFalse(res["ok"])
        self.assertEqual(res["text"], "")

    async def test_fragment_text_is_skipped(self):
        agent = _Agent('{"text": "还是"}')
        res = await boardgame.say(agent, {
            "state": "第1阶段", "trigger": "玩家：走哪边？",
            "assistant_name": "Azure"})
        self.assertFalse(res["ok"])
        self.assertEqual(res["text"], "")


class MoodLogicTest(unittest.TestCase):
    def test_mood_advice_translates_dimensions(self):
        self.assertIn("好奇心", boardgame.mood_advice({"v": 0.5, "c": 0.9, "a": 0.5}))
        self.assertIn("心情偏低", boardgame.mood_advice({"v": 0.2, "c": 0.5, "a": 0.5}))
        self.assertIn("精神很足", boardgame.mood_advice({"v": 0.5, "c": 0.5, "a": 0.9}))

    def test_rank_actions_low_mood_prefers_return(self):
        acts = [{"kind": "seize", "score": 3.0}, {"kind": "outside_return", "score": 5.0}]
        ranked = boardgame.rank_actions(acts, {"v": 0.2, "c": 0.5, "a": 0.5})
        self.assertEqual(ranked[0][1], 1)

    def test_rank_actions_high_arousal_prefers_seize(self):
        acts = [{"kind": "sub_stay", "score": 5.0}, {"kind": "seize", "score": 4.8}]
        ranked = boardgame.rank_actions(acts, {"v": 0.6, "c": 0.5, "a": 0.9})
        self.assertEqual(ranked[0][1], 1)

    def test_rank_actions_curiosity_prefers_explore(self):
        acts = [{"kind": "end_turn", "score": 5.0}, {"kind": "sub_move", "score": 4.8}]
        ranked = boardgame.rank_actions(acts, {"v": 0.6, "c": 0.9, "a": 0.5})
        self.assertEqual(ranked[0][1], 1)

    def test_mood_delay_is_bounded(self):
        for mood in ({}, {"v": 0.1, "c": 0.1, "a": 0.1}, {"v": 0.9, "c": 0.9, "a": 0.9}):
            d = boardgame.mood_delay(mood)
            self.assertGreaterEqual(d, 0.65)
            self.assertLessEqual(d, 2.2)

    def test_faction_note_lists_mates_and_foes(self):
        note = boardgame.faction_note({
            "faction": "sci", "faction_name": "科考队", "role": "首席科学家",
            "players": [
                {"name": "你", "faction": "sci", "role": "首席科学家"},
                {"name": "Azure", "faction": "sci", "role": "深潜工程师"},
                {"name": "Bordeaux", "faction": "pirate", "role": "船长"},
            ]})
        self.assertIn("科考队", note)
        self.assertIn("Azure", note)
        self.assertIn("Bordeaux", note)
        self.assertIn("桌游", note)

    def test_faction_bias_pirate_prefers_seize(self):
        acts = [{"kind": "outside_return", "score": 5.0}, {"kind": "seize", "score": 4.9}]
        ranked = boardgame.rank_actions(acts, {"v": 0.5, "c": 0.5, "a": 0.5}, "pirate")
        self.assertEqual(ranked[0][1], 1)

    def test_faction_bias_sci_prefers_return(self):
        acts = [{"kind": "seize", "score": 5.0}, {"kind": "outside_return", "score": 4.9}]
        ranked = boardgame.rank_actions(acts, {"v": 0.5, "c": 0.5, "a": 0.5}, "sci")
        self.assertEqual(ranked[0][1], 1)


class _Mem:
    def __init__(self):
        self.available = True
        self.calls = []

    def remember_chat(self, user_text, reply_text="", mode="game", mood=None):
        self.calls.append((user_text, reply_text, mode, mood))


class _MoodAgent(_Agent):
    def __init__(self, reply, memory=None, long_term=""):
        super().__init__(reply)
        self.memory = memory
        self._long_term_text = long_term

    def _mood_axis(self):
        return {"v": 0.6, "c": 0.7, "a": 0.5}

    def _long_term(self, query):
        return self._long_term_text


class _MoodTwin:
    def __init__(self):
        self.events = []

    def apply_event(self, ev):
        self.events.append(ev)

    def apply_delta(self, dv, dc, da):
        self.events.append((dv, dc, da))


class _MoodfulAgent(_Agent):
    def __init__(self, reply):
        super().__init__(reply)
        self.mood = _MoodTwin()
        self.synced = 0

    def sync_mood(self, force=False):
        self.synced += 1


class AsyncMoodDecisionTest(unittest.IsolatedAsyncioTestCase):
    async def test_fallback_uses_mood_ranked_action(self):
        agent = _MoodAgent(RuntimeError("boom"))
        acts = [{"kind": "seize", "score": 3.0},
                {"kind": "outside_return", "score": 5.0}]
        got = await boardgame.decide(agent, {
            "state": "s", "candidates": "c", "actions": acts, "count": 2,
            "mood": {"v": 0.2, "c": 0.5, "a": 0.5}})
        self.assertEqual(got["choice"], 1)
        self.assertTrue(got["fallback"])
        self.assertIn("delay", got)

    async def test_say_injects_memory_and_free_chat_wording(self):
        agent = _MoodAgent('{"text": "那就先去透光层。"}', long_term="上次你说想去透光层。")
        got = await boardgame.say(agent, {"state": "s", "trigger": "玩家：去哪层？"})
        self.assertEqual(got["text"], "那就先去透光层。")
        prompt = agent.llm.calls[-1][0][-1]["content"]
        self.assertIn("上次你说想去透光层", prompt)
        self.assertIn("自由聊天室", prompt)

    async def test_say_moves_teammate_mood_forward(self):
        """桌游台词也推进情绪线：队友接话给一个小幅正向增量。"""
        agent = _MoodfulAgent('{"text": "喂，别说丧气话，我们一起上。"}')
        got = await boardgame.say(agent, {
            "state": "第1阶段", "trigger": "队友 Snowink 刚说：科考队赢面大",
            "intent": "teammate", "assistant_name": "Bordeaux"})
        self.assertTrue(got["ok"])
        self.assertEqual(len(agent.mood.events), 1)
        self.assertEqual(len(agent.mood.events[0]), 3)
        self.assertEqual(agent.synced, 1)

    async def test_say_normal_chat_moves_mood(self):
        agent = _MoodfulAgent('{"text": "这局有点安静啊。"}')
        await boardgame.say(agent, {"state": "第1阶段", "trigger": "玩家：随便聊聊",
                                    "assistant_name": "Azure"})
        self.assertEqual(agent.mood.events, ["chat_normal"])

    async def test_finish_writes_memory(self):
        mem = _Mem()
        agent = _MoodAgent("", memory=mem)
        got = await boardgame.finish(agent, {"summary": "第5阶段结束，科考队获胜。"})
        self.assertTrue(got["ok"])
        self.assertEqual(len(mem.calls), 1)
        self.assertIn("桌游记录", mem.calls[0][0])
        self.assertEqual(mem.calls[0][2], "boardgame")

    async def test_finish_prefers_episode_writer(self):
        class _BoardMem(_Mem):
            def remember_boardgame(self, summary, faction="", role="", mood=None):
                self.calls.append((summary, faction, role, mood))
                return 42

        mem = _BoardMem()
        agent = _MoodAgent("", memory=mem)
        got = await boardgame.finish(agent, {
            "summary": "科考队 82% 对 海盗团 74%。",
            "faction_name": "科考队", "role": "首席科学家"})
        self.assertTrue(got["ok"])
        self.assertEqual(got["episode"], 42)
        self.assertEqual(mem.calls[0][1], "科考队")
        self.assertEqual(mem.calls[0][2], "首席科学家")


class AsyncDecisionTest(unittest.IsolatedAsyncioTestCase):
    async def test_decide_uses_llm_choice(self):
        agent = _Agent('{"choice": 2, "line": "我想去弱光层。"}')
        got = await boardgame.decide(agent, {"state": "s", "candidates": "c", "count": 3})
        self.assertEqual(got["choice"], 1)
        self.assertIn("弱光层", got["line"])
        self.assertFalse(got["fallback"])

    async def test_decide_falls_back_on_error(self):
        agent = _Agent(RuntimeError("boom"))
        got = await boardgame.decide(agent, {"state": "s", "candidates": "c", "count": 3})
        self.assertEqual(got["choice"], 0)
        self.assertTrue(got["fallback"])

    async def test_say_returns_empty_on_error(self):
        agent = _Agent(RuntimeError("boom"))
        got = await boardgame.say(agent, {"state": "s"})
        self.assertEqual(got["text"], "")
        self.assertTrue(got["fallback"])


if __name__ == "__main__":
    unittest.main()

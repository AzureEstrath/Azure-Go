"""双助手（v4.8.0）：配置身份、提示词与分库路径。

不触网、不建真实库；只验配置对象与纯提示词函数。
"""

import json
import os
import sys
import tempfile
import unittest
from unittest import mock

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from app import aesthetics, emotion, persona, prompts
from app.config import AzureConfig, normalize_assistant


class AssistantConfigTest(unittest.TestCase):
    def _write(self, d):
        fd, path = tempfile.mkstemp(suffix=".json")
        os.close(fd)
        with open(path, "w", encoding="utf-8") as f:
            json.dump(d, f, ensure_ascii=False)
        self.addCleanup(lambda: os.path.exists(path) and os.remove(path))
        return path

    def test_default_is_azure_and_legacy_paths_unchanged(self):
        cfg = AzureConfig()
        self.assertEqual(cfg.assistant_id, "azure")
        self.assertEqual(cfg.assistant_name, "Azure")
        self.assertEqual(cfg.memory_db_path, "")
        self.assertEqual(cfg.life_db_path, "")
        self.assertEqual(cfg.profile_db_path, "")
        self.assertEqual(cfg.game_db_path, "")
        self.assertEqual(cfg.joseki_db_path, "")

    def test_env_selects_bordeaux_and_isolates_databases(self):
        path = self._write({
            "memory_db_path": "",
            "life_db_path": "",
            "profile_db_path": "",
            "game_db_path": "",
            "prompt_system": "给 Azure 的自定义人设",
            "assistants": {"bordeaux": {"prompt_system": "给 Bordeaux 的自定义人设",
                                        "tts_local_voice": "粤语女", "tts_pitch": 0.95}},
        })
        with mock.patch.dict(os.environ, {"COMPASSISTANT_ASSISTANT": "bordeaux"}, clear=False):
            cfg = AzureConfig.load(path)
        self.assertEqual(cfg.assistant_id, "bordeaux")
        self.assertEqual(cfg.assistant_name, "Bordeaux")
        self.assertEqual(cfg.prompt_system, "给 Bordeaux 的自定义人设")
        self.assertEqual(cfg.tts_local_voice, "粤语女")
        self.assertAlmostEqual(cfg.tts_pitch, 0.95)
        backend_dir = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        base = os.path.join(backend_dir, "data", "bordeaux")
        # 分库都落在 backend/data/bordeaux 下，且互不覆盖。
        for attr, name in (("memory_db_path", "memory.db"), ("life_db_path", "life.db"),
                           ("profile_db_path", "profile.db"), ("game_db_path", "games.db"),
                           ("joseki_db_path", "joseki_progress.db")):
            got = os.path.normpath(getattr(cfg, attr))
            want = os.path.normpath(os.path.join(base, name))
            self.assertEqual(got, want, attr)

    def test_bordeaux_builtin_prompt_differs_from_azure(self):
        az = AzureConfig()
        bx = AzureConfig()
        bx.assistant_id = "bordeaux"
        bx.assistant_name = "Bordeaux"
        bx.prompt_system = ""
        try:
            prompts.configure(az)
            azure_prompt = prompts.system_prompt()
            prompts.configure(bx)
            bordeaux_prompt = prompts.system_prompt()
            self.assertNotEqual(azure_prompt, bordeaux_prompt)
            self.assertIn("青蓝色", azure_prompt)
            self.assertIn("酒红与暗金", bordeaux_prompt)
            self.assertIn("反差萌", bordeaux_prompt)
            self.assertIn("外表端庄", bordeaux_prompt)
            self.assertIn("小太阳", bordeaux_prompt)
            self.assertNotIn("永恒17岁", bordeaux_prompt)
            # 棋面叙述与角色身份同步，不是写死 Azure。
            self.assertIn("Bordeaux", prompts.role_brief([], "chat"))
        finally:
            prompts.configure(AzureConfig())

    def test_bordeaux_persona_notes_use_own_name(self):
        """情绪提示语不能把 Bordeaux 说成 Azure（Azure 的旧措辞逐字符保留）。"""
        mood = {"v": 0.75, "c": 0.80, "a": 0.70}
        az = persona.emotion_language_note(mood)
        bx = persona.emotion_language_note(mood, "Bordeaux")
        self.assertIn("Azure", az)
        self.assertIn("Bordeaux", bx)
        self.assertNotIn("Azure", bx)
        az_dir = persona.reply_direction_note(mood)
        bx_dir = persona.reply_direction_note(mood, None, "Bordeaux")
        self.assertIn("Azure", az_dir)
        self.assertIn("Bordeaux", bx_dir)
        self.assertNotIn("Azure", bx_dir)

    def test_assistant_name_normalization(self):
        self.assertEqual(normalize_assistant("Bordeaux"), "bordeaux")
        self.assertEqual(normalize_assistant("Snowink"), "snowink")
        self.assertEqual(normalize_assistant("SNOWINK"), "snowink")
        self.assertEqual(normalize_assistant("unknown"), "azure")
        self.assertEqual(normalize_assistant(None), "azure")


class SnowinkAssistantTest(unittest.TestCase):
    """第三位助手（v5.0.9）：身份 / 提示词 / 情绪 / 审美 / 主动发言，与另两位对称且可区分。"""

    def _write(self, d):
        fd, path = tempfile.mkstemp(suffix=".json")
        os.close(fd)
        with open(path, "w", encoding="utf-8") as f:
            json.dump(d, f, ensure_ascii=False)
        self.addCleanup(lambda: os.path.exists(path) and os.remove(path))
        return path

    def test_env_selects_snowink_and_isolates_databases(self):
        path = self._write({"prompt_system": "给 Azure 的自定义人设"})
        with mock.patch.dict(os.environ, {"COMPASSISTANT_ASSISTANT": "snowink"}, clear=False):
            cfg = AzureConfig.load(path)
        self.assertEqual(cfg.assistant_id, "snowink")
        self.assertEqual(cfg.assistant_name, "Snowink")
        self.assertEqual(cfg.assistant_tagline, "温柔 · 平淡 · 素白与雨青")
        # 全局 prompt_system 是给 Azure 的定制，不能套到 Snowink 身上。
        self.assertEqual(cfg.prompt_system, "")
        backend_dir = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
        base = os.path.join(backend_dir, "data", "snowink")
        for attr, name in (("memory_db_path", "memory.db"), ("life_db_path", "life.db"),
                           ("profile_db_path", "profile.db"), ("game_db_path", "games.db"),
                           ("joseki_db_path", "joseki_progress.db")):
            self.assertEqual(os.path.normpath(getattr(cfg, attr)),
                             os.path.normpath(os.path.join(base, name)), attr)
        # 说话长度 / 思维默认按她自己的设定（围棋是副业，适中而不是精简）。
        self.assertEqual(cfg.reply_style, 1)
        self.assertEqual(cfg.llm_think_mode, 1)

    def test_snowink_prompt_is_symmetric_and_desktop_first(self):
        cfg = AzureConfig()
        cfg.assistant_id = "snowink"
        cfg.assistant_name = "Snowink"
        try:
            prompts.configure(cfg)
            text = prompts.system_prompt()
        finally:
            prompts.configure(AzureConfig())
        self.assertIn("素白与雨青", text)
        self.assertIn("桌面伴侣是主业", text)
        self.assertIn("温柔平淡", text)
        self.assertIn("围棋是副业", text)
        # 小标题与另两位严格对称（同一组八个，缺一个就说明结构走样）。
        for head in ("【身份底座 · personality】", "【当前用户是玩家（你的部署者）】",
                     "【围棋陪练表现】", "【身份底座 · reply_style】",
                     "【语音语气标记 · 可选】", "【输出长度】",
                     "【身份底座 · think_preference】"):
            self.assertIn(head, text)
        # 不复用 Azure / Bordeaux 的开场身份句。
        self.assertNotIn("永恒17岁", text)
        self.assertNotIn("金色长发双马尾", text)

    def test_snowink_emotion_and_aesthetic_baselines(self):
        prof = emotion.profile_for("snowink")
        self.assertEqual(tuple(prof["baseline"]), (0.60, 0.52, 0.28))
        self.assertAlmostEqual(float(prof["event_scale"]), 0.95)
        model = emotion.EmotionModel(baseline=prof["baseline"], event_scale=prof["event_scale"])
        # (0.60, 0.52, 0.28) 三带 = 中/中/低 → 区域 12（平静）
        self.assertEqual(model.region(), 12)
        axes = aesthetics.baseline_for("snowink")
        self.assertEqual(axes, aesthetics.BASELINE_SNOWINK)
        self.assertGreater(axes["quiet"], aesthetics.BASELINE["quiet"])
        self.assertLess(axes["novelty"], aesthetics.BASELINE_BORDEAUX["novelty"])

    def test_snowink_persona_notes_use_own_name(self):
        mood = {"v": 0.75, "c": 0.80, "a": 0.70}
        note = persona.emotion_language_note(mood, "Snowink")
        self.assertIn("Snowink", note)
        self.assertNotIn("Azure", note)
        direction = persona.reply_direction_note(mood, None, "Snowink")
        self.assertIn("Snowink", direction)
        self.assertNotIn("Azure", direction)

    def test_snowink_proactive_voice_differs(self):
        cfg = AzureConfig()
        cfg.assistant_id = "snowink"
        cfg.assistant_name = "Snowink"
        try:
            prompts.configure(cfg)
            pet = prompts.proactive_hint("pet")
            game = prompts.proactive_hint("game")
        finally:
            prompts.configure(AzureConfig())
        self.assertIn("平淡", pet)
        self.assertIn("平淡", game)
        self.assertNotEqual(pet, "亲切、克制")     # 不等于 Azure
        self.assertNotEqual(pet, "直白、轻快，带一点小太阳的暖意")   # 也不等于 Bordeaux

    def test_all_assistants_know_their_own_identity(self):
        """三位提示词都必须写清「被问身份只按第一行回答」——实机见过 Snowink 自报 Bordeaux。"""
        seen = {}
        for who, name in (("azure", "Azure"), ("bordeaux", "Bordeaux"), ("snowink", "Snowink")):
            cfg = AzureConfig()
            cfg.assistant_id = who
            cfg.assistant_name = name
            try:
                prompts.configure(cfg)
                seen[who] = prompts.system_prompt()
            finally:
                prompts.configure(AzureConfig())
            self.assertIn("绝不说成另一位助手的名字或配色", seen[who], who)
            self.assertTrue(seen[who].startswith("你是 " + name), who)
        # 三份人设不能互相复制：各自的配色句只出现在自己那份里。
        self.assertIn("青蓝色", seen["azure"])
        self.assertIn("酒红与暗金", seen["bordeaux"])
        self.assertIn("素白与雨青", seen["snowink"])
        self.assertNotIn("酒红与暗金", seen["snowink"])
        self.assertNotIn("素白与雨青", seen["bordeaux"])

    def test_identity_guard_rewrites_wrong_name_or_color(self):
        """身份题兜底：只在「问身份」且回复串味时替换，正常聊天不动。"""
        cfg = AzureConfig()
        cfg.assistant_id = "snowink"
        cfg.assistant_name = "Snowink"
        try:
            prompts.configure(cfg)
            fixed = prompts.guard_identity_reply(
                "你的名字和主色调是什么？", "名字是 Snowink。主色调是 Bordeaux。")
            self.assertEqual(fixed, "我是 Snowink（雪墨），主色调是素白与雨青。")
            # 答非所问（实机见过「记下了…」）也收口成标准身份句。
            missed = prompts.guard_identity_reply("你的名字是什么？", "记下了。好好休息吧。")
            self.assertEqual(missed, "我是 Snowink（雪墨），主色调是素白与雨青。")
            keep = prompts.guard_identity_reply("今天有点累", "Bordeaux 那边今天也挺安静的。")
            self.assertEqual(keep, "Bordeaux 那边今天也挺安静的。")
            # v5.1.3：只描述性格 / 外观、没报主色调，也应该保留，不能被压成最干的一句。
            cfg2 = AzureConfig()
            cfg2.assistant_id = "bordeaux"
            cfg2.assistant_name = "Bordeaux"
            prompts.configure(cfg2)
            rich = prompts.guard_identity_reply(
                "你是谁？描述一下自己的外观和性格。",
                "我是 Bordeaux，金色双马尾，外表端庄，熟了以后很活泼。")
            self.assertIn("金色双马尾", rich)
        finally:
            prompts.configure(AzureConfig())

    def test_snowink_greet_is_gentle_not_pushy(self):
        """主动约战同样按助手分流：Snowink 不催开局，Azure 的旧文案逐字不变。"""
        from app.agent import AzureAgent
        cfg = AzureConfig()
        cfg.assistant_id = "snowink"
        cfg.assistant_name = "Snowink"
        try:
            prompts.configure(cfg)
            snow = AzureAgent._greet_line(10)
            prompts.configure(AzureConfig())
            azure = AzureAgent._greet_line(10)
        finally:
            prompts.configure(AzureConfig())
        self.assertIn("好久不见", snow)
        self.assertNotIn("来一局", snow)
        self.assertIn("好久不见", azure)
        self.assertIn("要不要来一局", azure)


class WebNoteTest(unittest.TestCase):
    """网页留言（v5.0.9）：同一件事按助手口吻说，带当前情绪，并能接上一条。

    守住三条：① 三位助手的留言必须彼此不同（不能又是一套系统腔）；
    ② 情绪不同 ⇒ 尾音不同；半小时内的上一条 ⇒ 有衔接词；
    ③ 任何脏输入都退回一句能读的留言，绝不抛。
    """

    def _note(self, who, event, detail=None, mood=None, last=None, gap=None):
        cfg = AzureConfig()
        cfg.assistant_id = who
        cfg.assistant_name = {"azure": "Azure", "bordeaux": "Bordeaux",
                              "snowink": "Snowink"}[who]
        try:
            prompts.configure(cfg)
            return prompts.web_note(event, detail, mood=mood, last=last, gap_sec=gap)
        finally:
            prompts.configure(AzureConfig())

    def test_three_voices_differ_for_same_event(self):
        az = self._note("azure", "done", {"title": "复习第三章"})
        bx = self._note("bordeaux", "done", {"title": "复习第三章"})
        sn = self._note("snowink", "done", {"title": "复习第三章"})
        self.assertEqual(len({az, bx, sn}), 3)
        for text in (az, bx, sn):
            self.assertIn("复习第三章", text)
            self.assertLessEqual(len(text), 80)      # 仍然是留言，不是长篇聊天

    def test_mood_tint_changes_tail(self):
        calm = self._note("azure", "plan", {"count": 2}, mood={"v": 0.0, "c": 0.5, "a": 0.5})
        up = self._note("azure", "plan", {"count": 2}, mood={"v": 0.6, "c": 0.7, "a": 0.5})
        low = self._note("azure", "plan", {"count": 2}, mood={"v": -0.6, "c": 0.4, "a": 0.5})
        self.assertNotEqual(calm, up)
        self.assertNotEqual(calm, low)
        self.assertNotEqual(up, low)

    def test_recent_note_gets_continuation_but_old_one_does_not(self):
        mood = {"v": 0.0, "c": 0.5, "a": 0.5}
        fresh = self._note("bordeaux", "status", {"status": "done"}, mood=mood,
                           last={"ts": 0}, gap=60)
        stale = self._note("bordeaux", "status", {"status": "done"}, mood=mood,
                           last={"ts": 0}, gap=99999)
        cont = prompts.WEB_NOTE_VOICES["bordeaux"]["cont"]
        self.assertTrue(any(fresh.startswith(p) for p in cont))
        self.assertFalse(any(stale.startswith(p) for p in cont))

    def test_dirty_input_falls_back_without_raising(self):
        for event, detail in ((None, None), ("unknown", "坏入参"),
                              ("status", {"status": None}), ("plan", {"count": "x"})):
            text = self._note("snowink", event, detail if isinstance(detail, dict) else detail)
            self.assertIsInstance(text, str)
            self.assertTrue(text.strip())


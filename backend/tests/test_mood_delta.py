"""情绪增量：纯文本解析（v5.0.3 起不再使用 function_calling）。

本地 llama-server 单槽位复用「强制 tool_choice」的语法约束后，下一轮聊天会把
``<tool_call><function=MoodDelta>…`` 原样写进气泡；因此情绪小调用与聊天共用同一条
纯文本链：提示词要 ``[[mood:…]]``，解析失败再宽容认一次 ``<parameter=dv>`` 残形。

langchain-openai 1.x 的异步路径（``ainvoke``）只认 ``http_async_client``：同步/异步两个假
客户端（各挂一个 MockTransport）都必须注入，否则测试会真的去连 api.example.com。
"""

import asyncio
import json
import os
import sys
import unittest

import httpx

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from app import events
from app.llm import LLMClient


class _StubEngine:
    """假引擎：情绪小调用根本不碰引擎，这里只为把 AzureAgent 装配起来。"""

    async def analyze(self, moves, max_visits=None):
        return {"rootInfo": {"winrate": 0.5, "scoreLead": 0.0}, "moveInfos": [], "ownership": []}


def _text_reply(content):
    return {"id": "x", "object": "chat.completion", "created": 0, "model": "m",
            "choices": [{"index": 0, "finish_reason": "stop",
                         "message": {"role": "assistant", "content": content}}]}


def _client(handler):
    """全程不触网的 LLMClient：同步/异步两条路径都注入 MockTransport（异步路径只认 http_async_client）。"""
    return LLMClient(base_url="https://api.example.com/v1", model="m", api_key="k",
                     http_client=httpx.Client(transport=httpx.MockTransport(handler)),
                     http_async_client=httpx.AsyncClient(transport=httpx.MockTransport(handler)))


class MoodDeltaTest(unittest.TestCase):
    def test_plain_text_parse_success(self):
        seen = []

        def handler(req):
            seen.append(json.loads(req.content.decode("utf-8")))
            return httpx.Response(200, json=_text_reply("[[mood:+0.10,-0.05,+0.20]]"))

        c = _client(handler)
        out = asyncio.run(c.mood_delta((0.5, 0.5, 0.5), "平静", "他夸我了"))
        self.assertAlmostEqual(out[0], 0.1, places=6)
        self.assertAlmostEqual(out[1], -0.05, places=6)
        self.assertAlmostEqual(out[2], 0.2, places=6)
        # v5.0.3：绝不能再带 tools / tool_choice（会在本地单槽位模型上残留语法约束）
        self.assertNotIn("tools", seen[0])
        self.assertNotIn("tool_choice", seen[0])
        # 问的是情绪增量：当前值、区域与刚刚发生的事都要在提示词里
        prompt = seen[0]["messages"][-1]["content"]
        self.assertIn("0.50", prompt)
        self.assertIn("平静", prompt)
        self.assertIn("他夸我了", prompt)

    def test_tool_call_shape_tolerated(self):
        """模型仍写成工具调用残形时也要认（不让整次情绪更新白丢）。"""
        raw = ("<tool_call>\n<function=MoodDelta>\n<parameter=dv>\n0.10\n</parameter>\n"
               "<parameter=dc>\n-0.05\n</parameter>\n<parameter=da>\n0.20\n</function>\n</tool_call>")
        c = _client(lambda req: httpx.Response(200, json=_text_reply(raw)))
        out = asyncio.run(c.mood_delta((0.5, 0.5, 0.5), "平静", "x"))
        self.assertEqual([round(x, 4) for x in out], [0.1, -0.05, 0.2])

    def test_unparsable_returns_none(self):
        c = _client(lambda req: httpx.Response(200, json=_text_reply("我不知道")))
        self.assertIsNone(asyncio.run(c.mood_delta((0.5, 0.5, 0.5), "平静", "他夸我了")))

    def test_clamped_to_range(self):
        c = _client(lambda req: httpx.Response(200, json=_text_reply("[[mood:+5.0,-9.0,+0.0]]")))
        out = asyncio.run(c.mood_delta((0.5, 0.5, 0.5), "平静", "x"))
        self.assertEqual(out, [0.4, -0.4, 0.0])

    def test_nan_treated_as_zero(self):
        """非严格服务商回 ``NaN``：必须当 0，绝不许把情绪 NaN 掉。

        比较式（``x < -DELTA_MAX`` 等）对 ``NaN`` 全为 False，漏进去会永久污染三维情绪，
        ``mood`` 事件还会发出非法的 ``NaN`` JSON。
        """
        raw = ("<parameter=dv>NaN</parameter><parameter=dc>0.1</parameter>"
               "<parameter=da>0.2</parameter>")
        c = _client(lambda req: httpx.Response(200, json=_text_reply(raw)))
        out = asyncio.run(c.mood_delta((0.5, 0.5, 0.5), "平静", "x"))
        self.assertEqual(out, [0.0, 0.1, 0.2])

    def test_missing_field_returns_none(self):
        """模型漏字段（缺 dc / da）也算拿不到：静默返回 None，绝不抛给上层。"""
        c = _client(lambda req: httpx.Response(200, json=_text_reply("[[mood:+0.10]]")))
        self.assertIsNone(asyncio.run(c.mood_delta((0.5, 0.5, 0.5), "平静", "x")))

    def test_unconfigured_base_url_never_reaches_network(self):
        """未配置地址（config.json 可能留空）：一个请求都不许发（openai 客户端会静默退回 api.openai.com）。"""
        def handler(req):
            raise AssertionError("不该发出请求：" + str(req.url))

        c = _client(handler)
        c.base_url = ""
        self.assertIsNone(asyncio.run(c.mood_delta((0.5, 0.5, 0.5), "平静", "x")))


class AgentFallbackTest(unittest.TestCase):
    """调用方语义：结构化能拿到就用它；拿不到才回落正则（旧的 ``chat`` 路径，v2 行为不变）。"""

    class _LLM:
        """假 LLM：``chat`` 一被调用就记账，用来分辨走的是哪条路。"""

        think_mode = 0
        base_url = "https://api.example.com/v1"

        def __init__(self, structured, text=""):
            self.structured = structured
            self.text = text
            self.calls = []

        async def mood_delta(self, cur, region_name, desc):
            self.calls.append("mood_delta")
            return self.structured

        async def chat(self, messages, max_tokens=300, no_think=False):
            self.calls.append("chat")
            return self.text

    def _agent(self, llm):
        from app.agent import AzureAgent
        a = AzureAgent(_StubEngine(), llm, events.RecordingBus())
        a._mood_desc = "他夸了你"
        return a

    def test_structured_delta_applied_without_regex_call(self):
        llm = self._LLM([0.2, -0.1, 0.1])
        a = self._agent(llm)
        v0, c0, a0 = a.mood.v, a.mood.c, a.mood.a
        asyncio.run(a._mood_llm_refine())
        self.assertAlmostEqual(a.mood.v, v0 + 0.2, places=3)
        self.assertAlmostEqual(a.mood.c, c0 - 0.1, places=3)
        self.assertAlmostEqual(a.mood.a, a0 + 0.1, places=3)
        self.assertEqual(llm.calls, ["mood_delta"])       # 拿到结构化结果就不再问第二次

    def test_structured_none_falls_back_to_regex(self):
        llm = self._LLM(None, text="[[mood:+0.10,-0.05,+0.20]]")
        a = self._agent(llm)
        v0 = a.mood.v
        asyncio.run(a._mood_llm_refine())
        self.assertAlmostEqual(a.mood.v, v0 + 0.1, places=3)
        self.assertEqual(llm.calls, ["mood_delta", "chat"])

    def test_llm_without_mood_delta_keeps_old_path(self):
        """鸭子类型：只实现 ``chat()`` 的 LLM（既有 stub 的形状）必须照旧走正则路径。"""

        class ChatOnly:
            think_mode = 0
            base_url = "https://api.example.com/v1"

            def __init__(self):
                self.calls = []

            async def chat(self, messages, max_tokens=300, no_think=False):
                self.calls.append("chat")
                return "[[mood:+0.10,-0.05,+0.20]]"

        llm = ChatOnly()
        a = self._agent(llm)
        v0 = a.mood.v
        asyncio.run(a._mood_llm_refine())
        self.assertAlmostEqual(a.mood.v, v0 + 0.1, places=3)
        self.assertEqual(llm.calls, ["chat"])

    def test_malformed_structured_shape_falls_back(self):
        """脏返回值（形状不对）不得抛异常：当作没拿到，回落正则。"""
        llm = self._LLM({"dv": 0.1}, text="[[mood:+0.10,-0.05,+0.20]]")
        a = self._agent(llm)
        v0 = a.mood.v
        asyncio.run(a._mood_llm_refine())
        self.assertAlmostEqual(a.mood.v, v0 + 0.1, places=3)
        self.assertEqual(llm.calls, ["mood_delta", "chat"])

    def test_both_paths_failed_is_silent(self):
        """两条路都拿不到：静默返回，不抛异常、不改情绪（情绪小调用绝不打扰主流程）。"""
        llm = self._LLM(None, text="调用出错：HTTP 401（检查 llm_api_key 是否正确）")
        a = self._agent(llm)
        v0, c0, a0 = a.mood.v, a.mood.c, a.mood.a
        asyncio.run(a._mood_llm_refine())
        self.assertEqual((a.mood.v, a.mood.c, a.mood.a), (v0, c0, a0))


if __name__ == "__main__":
    unittest.main()

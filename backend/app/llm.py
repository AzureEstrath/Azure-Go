"""LLM 调用：LangChain ``ChatOpenAI`` 的薄适配器（保留旧 ``chat()`` 契约）。

链的装配（模型参数、扩展字段合并）全在 ``llm_chain.py``；本模块只负责四件事（都在 ``chat()`` 这条线上）：
- 把 ``LLMClient`` 的参数映射成链（``extra_body`` 被外部改写时重建）；
- 每次调用的输出上限（**推理余量 `REASON_HEADROOM_DEFAULT` 打底，思考档位 1/2 再各叠 +160 / +800**）：
  以线上键 ``max_tokens`` 顶层发出（按调用 ``bind(extra_body=...)`` 合并，用户配置打底、显式写死上限则让位）
  ——``ChatOpenAI`` 自己的 ``max_tokens`` 会被改名成 ``max_completion_tokens``，而 DeepSeek 等目标服务端
  认的是前者；工具轮 / 流式通道在 ``agent._bind_tools`` / ``_bind_stream`` 里走同一个公开入口 ``budget_for``；
- 把链抛出的异常映射成「调用出错：…」可读中文（绝不抛给上层）；
- 两条**不同的**恢复：服务端拒绝参数（HTTP 400/422）时去掉扩展字段重试一次（``_strip_on_reject``，本会话
  内不再加料）；空内容且 ``finish_reason=length``（推理段吃光上限）时去掉全部扩展字段重试**一次**。

推理段永不显示给玩家：台词一律经 ``llm_chain.content_of``（只取 ``content``）。

对外接口：``chat(messages, max_tokens, no_think) -> str``（失败返回可读错误说明）；``mood_delta``
（情绪增量，结构化输出，拿不到返回 ``None``）；``chain``（``ChatOpenAI``）供 ``bind_tools`` /
``astream`` / ``with_structured_output`` 复用——它**没有** ``chat()`` 的地址快拦（见 ``_url_ok``），
直接用它发请求前必须自备同样的判断。
"""
# 【跨文件】上游：— ｜ 下游：emotion.py、prompts.py ｜ 总览：docs/PROJECT_MAP.md



import asyncio
import math
import re
from types import SimpleNamespace

import openai
from pydantic import BaseModel, Field

from . import emotion, prompts
from .emotion import DELTA_MAX
from .llm_chain import FAIL_TEXT, build_chat_model, content_of

REASON_BUDGET_MED = 160         # 思考档位 1（中等）：推理段的追加预算
REASON_BUDGET_STRONG = 800      # 思考档位 2（强思考）：推理段的追加预算
# 推理型模型（推理 token 也计入 max_tokens）的**常态余量**：实测 deepseek-v4.1-flash 一次回答的推理量
# 在 500~4000 token 之间，远大于台词预算本身。预算里没有这块余量时，服务端在推理段就把上限烧光，
# 直接返回 finish_reason=length + 空 content（台词退化成兜底句，v3.9.1 修复）。长尾由 chat() 的
# 「去掉上限重试一次」兜底。
REASON_HEADROOM_DEFAULT = 4096
# v4.4.1：强思考（档位 2）在本地 35B 模型上实测一次可超过 45 秒；普通请求超时会把整句
# 变成「思路断了」。给强思考单独一条更长超时的链（只在档位 2 使用），普通快问快答不受影响。
STRONG_TIMEOUT_FLOOR = 90.0


class MoodDelta(BaseModel):
    """情绪增量（结构化输出的形状）：愉悦度 / 好奇度 / 唤醒度三项。

    每项限定在 ``-0.40 ~ 0.40``（``EmotionModel.DELTA_MAX``）：单次情绪不许跳变。字段故意不加
    pydantic 的 ``ge/le`` 约束——模型报超界时我们要的是「裁剪后照样用」，不是整次校验失败。
    """

    dv: float = Field(description="愉悦度增量，-0.40 ~ 0.40（负数=心情变差）")
    dc: float = Field(description="好奇度增量，-0.40 ~ 0.40（负数=没兴致）")
    da: float = Field(description="唤醒度增量，-0.40 ~ 0.40（负数=平静下来）")


def _clamp_delta(x) -> float:
    """裁剪到 ±``DELTA_MAX``：模型报多大都只许动这么多（与 ``EmotionModel.apply_delta`` 同界）。

    ``NaN`` / ``±inf`` 一律当 0：比较式（``x < -DELTA_MAX`` 等）对 ``NaN`` 全为 False，放进去会把
    情绪永久 NaN 掉（``apply_delta`` 的 ``_clampf`` 也拦不住），``mood`` 事件还会发出非法的
    ``NaN`` JSON。
    """
    x = float(x)
    if not math.isfinite(x):
        return 0.0
    return -DELTA_MAX if x < -DELTA_MAX else (DELTA_MAX if x > DELTA_MAX else x)


# 宽容解析：模型可能把三项写成工具调用参数（``<parameter=dv>0.10</parameter>``）。
# 也认 ``NaN`` / ``inf``：非严格服务商真会回这种值，交给 ``_clamp_delta`` 归零。
_DELTA_PARAM_RE = re.compile(
    r"<parameter\s*=\s*([a-zA-Z]+)\s*>\s*([-+]?(?:\d+(?:\.\d+)?|nan|inf))", re.I)


def _delta_of(text) -> list | None:
    """情绪小调用的回复 → ``[dv, dc, da]``；两种形态都认不出就返回 ``None``。

    ① 提示词要求的 ``[[mood:+0.10,-0.05,+0.20]]``（走 ``EmotionModel.parse_delta``）；
    ② 模型自作主张写成 ``<parameter=dv>…`` 的工具调用残形（不再强制工具，但残形仍可能偶发）。
    """
    ok, delta = emotion.EmotionModel.parse_delta(str(text or ""))
    if ok:
        return [_clamp_delta(delta[0]), _clamp_delta(delta[1]), _clamp_delta(delta[2])]
    got = {}
    for name, raw in _DELTA_PARAM_RE.findall(str(text or "")):
        try:
            got[name.lower()] = float(raw)
        except ValueError:
            continue
    if {"dv", "dc", "da"} <= set(got):
        return [_clamp_delta(got["dv"]), _clamp_delta(got["dc"]), _clamp_delta(got["da"])]
    return None


def clean_content(text) -> str:
    """台词清洗（旧引用兼容）：唯一实现在 ``llm_chain.content_of``，这里只把纯文本包成消息。"""
    return content_of(SimpleNamespace(content=text))


class _ChainCfg:
    """``build_chat_model`` 需要的 cfg 形状：扩展字段已由调用方合并好，故 think 档位不再叠加。"""

    def __init__(self, cli, extra_body):
        """把「已合并好的扩展字段」包装成 ``build_chat_model`` 认的 cfg 形状。

        ``llm.py`` 在运行期改思考档位时会自行重算扩展字段（``_merged_extra_body``），
        所以这里把 ``llm_think_mode`` 固定为 0、``llm_think_extra_body`` 置空——避免叠加两次。
        """
        self.llm_base_url = cli.base_url
        self.llm_model = cli.model
        self.llm_api_key = cli.api_key
        self.llm_think_mode = 0
        self.llm_extra_body = dict(extra_body or {})
        self.llm_think_extra_body = {}


class LLMClient:
    # 默认值是云端示例（与 game/config.json 模板、backend/app/config.py 一致）；实际运行时由 main.py 传入 cfg 的值
    def __init__(self, base_url="https://api.deepseek.com/v1", model="deepseek-chat", api_key="", timeout_sec=120.0,
                 think_mode=0, http_client=None, http_async_client=None, extra_body=None,
                 base_extra_body=None, think_extra_body=None):
        """装配唯一会真正发请求的 LLM 客户端（LangChain ``ChatOpenAI`` 的薄适配器）。

        **关键字段**：``base_url`` / ``model`` / ``api_key`` 来自后端配置；``think_mode`` 0/1/2
        决定推理预算与是否并入思考扩展字段；``base_extra_body`` + ``think_extra_body`` 是
        **两份原料**（运行期改档位要能重算，不能拿旧合并结果再叠）；``http_client`` 给同步
        ``invoke``、``http_async_client`` 给 ``ainvoke``（langchain-openai 1.x 分开认）。
        **硬约束**：① 所有真正发请求的台词路径必须走 ``chat()``（它先 ``_url_ok()`` 快拦；
        直接调 ``chain`` 会在未配置 ``llm_base_url`` 时静默退回 api.openai.com，真连外网且卡几十秒）；
        ② ``_gen_lock`` 把**所有**发请求的路径排成一队——本机 llama-server 只有单生成槽位，
        并发会把槽位状态搅在一起（实测聊天拿到日程 JSON）。
        """
        self.base_url = base_url
        self.model = model
        self.api_key = api_key
        self.timeout_sec = timeout_sec
        self.think_mode = think_mode
        # 扩展字段的两份**原料**（v3.11.1）：思考档位可以在运行时改（`/api/config` 的 think_mode），
        # 改完要能重新算出「基础字段 +（档位 > 0 时的思考字段）」。不传原料时退回旧的单份 extra_body，
        # `set_think_mode` 就只改现场、不重算（行为与没有这个功能时一致）。
        self._base_extra_body = dict(base_extra_body) if base_extra_body is not None else dict(extra_body or {})
        self._think_extra_body = dict(think_extra_body or {})
        self.extra_body = (self._merged_extra_body() if base_extra_body is not None
                           else dict(extra_body or {}))    # 可写：被服务端拒绝后清空（见 _strip_on_reject）
        self._extra_body_unsupported = False
        self._http = http_client                    # 同步路径（invoke）：langchain-openai 1.x 只认它
        self._http_async = http_async_client        # 异步路径（ainvoke）：只认它，测试注入假客户端用
        self._built_extra_body = None
        # 强思考专用链（v4.4.1）：同样的扩展字段，更长的请求超时；只在 think_mode>=2 使用。
        self._long_chain = None
        self._built_long_extra_body = None
        # 本机 llama-server 常常只有一个生成槽位（`-np 1`）。资料扫描的日程提取与聊天 / 情绪
        # 小调用共用同一个客户端时，两条请求并发会把槽位状态搅在一起（实测聊天拿到日程 JSON）。
        # 所有真正发请求的路径排成一队：单次最长约几十秒，宁可让聊天多等一会儿，也不串台。
        self._gen_lock = asyncio.Lock()
        # chain 只供 bind_tools / astream / with_structured_output 复用（Task 4/5）。一切真的发请求的
        # 台词路径必须走 chat()：它会先过 _url_ok() 快拦，而未配置 llm_base_url 时 openai 客户端会
        # 静默退回 api.openai.com，真连外网且单次卡几十秒。
        self.chain = None
        self._sync_chain()

    # ================= 链 =================

    def _merged_extra_body(self) -> dict:
        """按当前 ``think_mode`` 重新合并扩展字段：基础字段打底，档位 > 0 时并入思考字段。

        与 ``llm_chain.merge_extra_body`` 同一条口径（那边是启动期一次性合并），区别只在
        **可重复计算**——运行期改档位要立刻生效，又不能用旧合并结果再叠一次（会残留上一档的键）。
        """
        body = dict(self._base_extra_body or {})
        if int(self.think_mode or 0) > 0:
            body.update(self._think_extra_body or {})
        return body

    def set_think_mode(self, mode) -> int:
        """运行期切换思考档位（v3.11.1）：夹到 ``0..2``，改完下一次调用即生效。

        两件事：① ``think_mode`` 本身（``_budget`` 每次读它 ⇒ 推理预算立刻变）；② 扩展字段重新合并
        （思考档专属的 ``reasoning_effort`` 这类键要跟着进 / 出）。服务端已经拒过扩展字段
        （``_extra_body_unsupported``）时**不再加料**——那是设计好的降级，不是故障。
        返回真正生效的档位（脏值按整数截断，不抛）。
        """
        try:
            mode = max(0, min(2, int(float(mode))))
        except (TypeError, ValueError):
            return int(self.think_mode or 0)
        if mode == int(self.think_mode or 0):
            return mode
        self.think_mode = mode
        if not self._extra_body_unsupported:
            self.extra_body = self._merged_extra_body()   # `_sync_chain` 下次调用发现变化会重建链
        return mode

    def _sync_chain(self):
        """按当前 ``extra_body`` 装配/重建链：外部改写 ``extra_body`` 后下次调用即生效。"""
        want = dict(self.extra_body or {})
        if self.chain is not None and self._built_extra_body == want:
            return self.chain
        self.chain = build_chat_model(_ChainCfg(self, want), http_client=self._http,
                                      http_async_client=self._http_async, timeout=self.timeout_sec)
        self._built_extra_body = want
        return self.chain

    def _sync_long_chain(self):
        """强思考专用链：字段与普通链相同，只把请求超时抬到 ``STRONG_TIMEOUT_FLOOR`` 以上。"""
        want = dict(self.extra_body or {})
        if self._long_chain is not None and self._built_long_extra_body == want:
            return self._long_chain
        try:
            base = float(self.timeout_sec)
        except (TypeError, ValueError):
            base = 0.0
        timeout = max(base, STRONG_TIMEOUT_FLOOR)
        self._long_chain = build_chat_model(_ChainCfg(self, want), http_client=self._http,
                                            http_async_client=self._http_async, timeout=timeout)
        self._built_long_extra_body = want
        return self._long_chain

    async def close(self):
        """关闭链持有的异步连接（与旧实现的 ``close()`` 对应）；失败一律忽略。"""
        for chain in (self.chain, self._long_chain):
            client = getattr(chain, "root_async_client", None)
            if client is None:
                continue
            try:
                await client.close()
            except Exception:                           # noqa: BLE001
                pass

    # ================= 文本清洗 =================

    def clean_content(self, text) -> str:
        """历史 API 兼容（旧调用点与测试）：实现只有 ``llm_chain.content_of`` 一处。"""
        return clean_content(text)

    # ================= 主调用 =================

    def _url_ok(self) -> bool:
        """地址必须带 http(s)://：``base_url`` 为空时 openai 客户端会静默退回 api.openai.com，
        那样「没配地址」就会变成真连外网并卡住整个回合，必须在发请求前拦下。"""
        u = str(self.base_url or "").strip().lower()
        return u.startswith("http://") or u.startswith("https://")

    def _budget(self, max_tokens, no_think, think_mode=None) -> int:
        """思考档位的输出上限：推理段与正文共用，按档位追加一段预算。

        ``no_think`` 是调用方明确的「这次不要推理」⇒ 一个 token 都不多给；其余情况**永远**带上
        ``REASON_HEADROOM_DEFAULT``（推理型模型不看档位也会推理，档位只是「再多想一点」）。档位
        1/2 的追加量**叠在余量之上**——否则提高档位反而会把上限压到比档位 0 更低。

        ``think_mode``（v3.11.5）：**按调用**覆盖档位（全盘复盘固定用强思考），``None`` 沿用实例档位。
        """
        if no_think:
            return max_tokens
        try:
            mode = self.think_mode if think_mode is None else int(think_mode)
        except (TypeError, ValueError):
            mode = int(self.think_mode or 0)
        mode = max(0, min(2, mode))
        if mode == 2:
            return max_tokens + REASON_HEADROOM_DEFAULT + REASON_BUDGET_STRONG
        if mode == 1:
            return max_tokens + REASON_HEADROOM_DEFAULT + REASON_BUDGET_MED
        return max_tokens + REASON_HEADROOM_DEFAULT

    def budget_for(self, max_tokens) -> int:
        """公开的预算入口（含推理余量）：工具轮 / 流式通道与 ``chat()`` 必须用同一套上限。

        ``no_think`` 是「不给余量」，**不是**「关掉推理」——推理型模型照样会想，只是我们不再为
        它预留空间；那条路径的调用方（情绪小调用）本就只接受极短输出。
        """
        return self._budget(max_tokens, False)

    @staticmethod
    def _pins_budget(body) -> bool:
        """用户在 ``extra_body`` 里显式写死了输出上限：注入的预算必须让位（尊重配置）。"""
        return "max_tokens" in body or "max_completion_tokens" in body

    def _extra_for(self, budget, think_mode=None, no_think=False) -> dict:
        """本次调用要绑定的扩展字段：用户配置打底，未被写死时补上输出上限。

        输出上限走 ``max_tokens``（``bind`` 到请求体顶层）而不是 ``ainvoke(max_tokens=...)``：
        后者会被 langchain-openai 改名成 ``max_completion_tokens``，目标服务端不认。

        v4.2.8：**按调用重算思考扩展字段**。全局档位是 1（棋评中等）时，聊天 / 情绪小调用
        显式传 ``think_mode=0`` 或 ``no_think=True``，必须改用基础 extra_body（例如
        ``enable_thinking:false``）；否则模型仍会开思考，前端就会一直等（单槽位本地模型实测 >20 秒）。
        """
        if self._extra_body_unsupported:
            return {}
        # v4.2.8 的两种底稿：
        # · 快速档（mode<=0）用基础 extra_body（含 enable_thinking:false），**不是**把
        #   `chat_template_kwargs` 整块删掉——删掉会让服务端回到默认模板，反而继续思考；
        # · 思考档（mode>0）用全局已合并的 extra_body（基础 + 思考字段）。
        # 外部对 `extra_body` 的写入（测试 / 运行期调试）若不属于思考字段，也并回基础底稿。
        base = dict(self._base_extra_body or {})
        global_eff = dict(self.extra_body or {})
        think_keys = {str(k) for k in (self._think_extra_body or {})}
        for key, val in global_eff.items():
            if key not in base and key not in think_keys:
                base[key] = val
        try:
            mode = 0 if no_think else int(self.think_mode if think_mode is None else think_mode)
        except (TypeError, ValueError):
            mode = int(self.think_mode or 0)
        body = dict(global_eff) if mode > 0 else base
        if not self._pins_budget(body):
            body["max_tokens"] = budget
        return body

    def _mode_of(self, think_mode=None, no_think=False) -> int:
        """本次调用真正生效的档位（0~2）；``no_think`` 恒为 0。"""
        if no_think:
            return 0
        try:
            mode = int(self.think_mode if think_mode is None else think_mode)
        except (TypeError, ValueError):
            mode = int(self.think_mode or 0)
        return max(0, min(2, mode))

    async def _call(self, messages, budget, think_mode=None, no_think=False):
        """发一次请求：按调用把扩展字段与输出上限合并后 bind 到链上（不重建模型）。

        档位 2（强思考）走专用长超时链（v4.4.1）；其余仍走普通链，行为不变。
        """
        chain = self._sync_long_chain() if self._mode_of(think_mode, no_think) >= 2 else self._sync_chain()
        return await chain.bind(
            extra_body=self._extra_for(budget, think_mode, no_think)).ainvoke(messages)

    def _strip_on_reject(self, e) -> bool:
        """服务端明确拒绝参数（HTTP 400/422）时去掉扩展字段与注入的输出上限，重试一次。

        请求体里总有我们注入的 ``max_tokens``，所以 400/422 一律给一次「什么都不加」的机会
        （有的服务端只认 ``max_completion_tokens``，会直接拒绝 ``max_tokens``）；连接失败、超时
        这类传输层问题不算数，不许乱扣帽子。置位后永久不再加料。
        """
        if e.status_code not in (400, 422) or self._extra_body_unsupported:
            return False
        self._extra_body_unsupported = True
        self.extra_body = {}
        print("[LLM] 服务端拒绝参数（HTTP %d），去掉扩展字段与输出上限重试" % e.status_code)
        return True

    @staticmethod
    def _finish_reason(ai) -> str:
        """``AIMessage.response_metadata["finish_reason"]`` 的安全读取（取不到返空串）。"""
        md = getattr(ai, "response_metadata", None) or {}
        try:
            return str(md.get("finish_reason") or "")
        except Exception:                           # noqa: BLE001 —— 脏替身也不许把回合打挂
            return ""

    def _reason_of(self, e) -> str:
        """把链抛出的异常映射成可读中文（不含任何凭据）。"""
        if isinstance(e, openai.APIStatusError):
            code = e.status_code
            if code in (401, 403):
                return "HTTP %d（检查 llm_api_key 是否正确）" % code
            if code == 429:
                return "HTTP 429（触发限流），稍等再试"
            if code == 503:
                return "服务端暂时不可用（HTTP 503），稍后再试"
            return "HTTP %d（检查模型名是否为 %s）" % (code, self.model)
        if isinstance(e, openai.APITimeoutError):
            return "请求超时（%.0f 秒），稍后再试" % self.timeout_sec
        if isinstance(e, openai.APIConnectionError):
            return "无法连接 LLM（%s），请确认服务地址与网络" % self.base_url
        return "LLM 调用失败（%s）" % type(e).__name__

    async def chat(self, messages, max_tokens=300, no_think=False, think_mode=None) -> str:
        """对外唯一的发请求入口：快拦未配置地址 → 拿生成锁 → 交给 ``_chat_locked``。

        **输入**：``messages`` 是 OpenAI 形状的消息列表；``max_tokens`` 是**台词预算**（推理余量
        另加）；``no_think=True`` 表示这一次不留推理预算；``think_mode`` 为 ``None`` 时用实例档位。
        **输出**：永远是字符串——正常台词，或以 ``CALL_FAIL_PREFIX``（「调用出错：」）开头的失败文案；
        **本方法不抛异常**。
        **硬约束**：① ``_gen_lock`` 必须包住整次调用（单槽位服务不许并发）；② 不许绕过
        ``_url_ok()``——未配置时 openai 客户端会静默连 api.openai.com。
        """
        if not self._url_ok():
            return "调用出错：未配置 LLM 地址（llm_base_url），请在 config.json 里填写"
        async with self._gen_lock:              # 单槽位服务上串行生成：资料扫描与聊天绝不并发
            return await self._chat_locked(messages, max_tokens, no_think, think_mode)

    def call_lock(self):
        """给直接使用 ``chain.astream`` 的流式路径复用同一把生成锁（默认关闭的通道也要串行）。"""
        return self._gen_lock

    async def _chat_locked(self, messages, max_tokens, no_think, think_mode) -> str:
        """真正发一次请求（调用方已持有生成锁），并把所有「可重试的失败」处理完。

        四道降级（顺序固定，改动前先读 `AGENTS.md` 的「重试矩阵」）：
          1. **服务商拒绝参数**（400/422，`_strip_on_reject`）→ 去掉扩展字段重试一次；
          2. **空 content + `finish_reason=length`** → 推理段把上限吃光，**保留**基础扩展字段、
             只把上限翻倍重试（v5.0.5：不能清空扩展字段，否则丢掉 `enable_thinking:false`）；
          3. **超时 / 连接异常** → 直接返回「调用出错：…」，由 `agent_graph._speak_chat` 做
             跨进程退让重试（v5.0.5，双后端抢单槽位时的正解）；
          4. 其余异常一律转成可读文案，**绝不上抛**——上抛会把整回合打挂、`busy` 卡死。

        返回值永远是字符串：正常台词，或 `CALL_FAIL_PREFIX` 开头的失败文案。
        预算计算在 `_budget()`：台词预算 + `REASON_HEADROOM`，`no_think=True` 时不留推理余量。
        """
        budget = self._budget(max_tokens, no_think, think_mode)
        try:
            ai = await self._call(messages, budget, think_mode=think_mode, no_think=no_think)
        except openai.APIStatusError as e:
            print("[LLM] HTTP %d：%s" % (e.status_code, str(e)[:200]))
            if not self._strip_on_reject(e):
                return "调用出错：" + self._reason_of(e)
            try:
                ai = await self._call(messages, budget, think_mode=think_mode, no_think=no_think)
            except Exception as e2:                 # noqa: BLE001
                print("[LLM] 调用失败：%s" % e2)
                return "调用出错：" + self._reason_of(e2)
        except Exception as e:                      # noqa: BLE001
            print("[LLM] 调用失败：%s" % e)
            return "调用出错：" + self._reason_of(e)

        text = content_of(ai)
        if text == "" and self._finish_reason(ai) == "length" and not self._extra_body_unsupported:
            # 推理型模型把推理 token 也计入 max_tokens：上限被推理段吃光时 content 恒为空。
            # v5.0.5：重试**保留基础扩展字段**（里面有 `enable_thinking:false` 这类「关思考」开关），
            # 只把输出上限翻倍。原来这里发的是空扩展字段 ⇒ 既没有上限、又丢掉了关思考开关，
            # 本地「默认就会思考」的模型会一路想到上下文尽头，最后吐出 `9 # This : |6 ! l!` 这类乱码。
            # 已经因 400/422 去过一次扩展字段（_extra_body_unsupported）就不再重试。
            print("[LLM] 输出上限被推理段吃光（finish_reason=length），保留基础扩展字段、上限翻倍重试一次")
            retry_extra = dict(self._base_extra_body or {})
            retry_extra["max_tokens"] = max(int(budget or 0), 512) * 2
            try:
                ai = await self._sync_chain().bind(extra_body=retry_extra).ainvoke(messages)
            except Exception as e:                  # noqa: BLE001
                print("[LLM] 重试失败：%s" % e)
                return "调用出错：" + self._reason_of(e)
            text = content_of(ai)
        if text == "":
            print("[LLM] 空回复（finish_reason=%s），返回兜底台词" % (self._finish_reason(ai) or "?"))
            return FAIL_TEXT
        return text

    # ================= 情绪增量（纯文本，不走工具调用） =================

    async def mood_delta(self, cur, region_name, desc):
        """问一次「情绪变化」，要一份结构化增量：``[dv, dc, da]``；拿不到一律 ``None``。

        调用方（``AzureAgent._mood_llm_refine``）是静默小调用：这里**绝不抛异常**，也不把失败
        包装成台词——返回 ``None`` 只表示「这次没拿到」，由调用方回落到正则解析。

        v5.0.3：**不再用 function_calling / 强制 tool_choice**。本地 llama-server 只有一个槽位，
        强制工具语法的约束会在下一个普通聊天请求里残留，模型于是把
        ``<tool_call><function=MoodDelta>…`` 整段 XML 写进聊天气泡（实机截图确认）。
        现在与聊天共用同一条纯文本链：提示词本来就要 ``[[mood:…]]``，解析失败再宽容地
        认一次 ``<parameter=dv>`` 形态，两条都拿不到就返回 ``None``。
        """
        if not self._url_ok():                      # 未配置地址：一个请求都不许发（同 chat()）
            return None
        async with self._gen_lock:                  # 与 chat() 同一条队列：单槽位服务不许并发
            try:
                ai = await self._sync_chain().ainvoke([{
                    "role": "user",
                    "content": prompts.mood_delta_prompt(cur, region_name, desc),
                }])
                # 先看原文：模型若把三项写成工具调用残形，content_of 会把整段当工具调用丢掉。
                out = _delta_of(getattr(ai, "content", ""))
                return out if out is not None else _delta_of(content_of(ai))
            except Exception as e:                  # noqa: BLE001
                print("[LLM] 情绪小调用失败：%s" % e)
                return None

# -*- coding: utf-8 -*-
"""Azure 窥屏（游戏侧一次性进程）：前台窗口信息 → 截图 → OCR 文字 + Qwen2.5-VL 画面描述 → 写 JSON

由游戏（Main.gd 长时间无操作时）拉起：
    python azure_peek.py --out <result.json> --game-pid <游戏进程 pid> [--vlm-url http://127.0.0.1:8090/v1]

前台窗口就是游戏本身（pid 相同或标题含 azure）时立即返回 is_game=true，不跑 OCR/VLM。
OCR 用 RapidOCR（缺失时回退 PaddleOCR），VLM 优先走 GPU 常驻 llama-server（--vlm-url），
调用失败回退本地 llama_cpp（CPU）；模型与截图都在本机，不联网。只跑一次就退出。
结果 JSON：ok/is_game/fg_title/fg_pid/ocr/vlm/vlm_via/ms[/ocr_error/vlm_error/error]，
旁边会留一份 <result>.log 便于排查。
"""
# 【跨文件】上游：— ｜ 下游：— ｜ 总览：docs/PROJECT_MAP.md


import argparse
import ctypes
import io
import json
import os
import sys
import time
import traceback
from pathlib import Path

def _find_root(start: Path) -> Path:
    """从本脚本所在目录向上找含 models/ 的根（仓库内 models 通常在外层 D:\\CompassistantGo，而非 AzureGo-Creative）。"""
    for p in [start, *start.parents]:
        if (p / "models").is_dir():
            return p
    return start.parent


ROOT = _find_root(Path(__file__).resolve().parent)     # 开发机 = D:\CompassistantGo
OCR_DIR = ROOT / "models" / "OCR"
VLM_GGUF = ROOT / "models" / "Qwen2.5-VL-3B-Instruct-IQ4_NL.gguf"
MMPROJ_CANDIDATES = [
    ROOT / "models" / "mmproj-BF16.gguf",
    Path(r"E:\AI_Omni\models\mmproj-BF16.gguf"),
]


def _hide_console() -> None:
    """由游戏用 python.exe 拉起时，Windows 会给控制台程序分配一个可见窗口；
    第一行就把它藏掉（用 pythonw 时本来就没有窗口，这里是兜底）。
    """
    try:
        hwnd = ctypes.windll.kernel32.GetConsoleWindow()
        if hwnd:
            ctypes.windll.user32.ShowWindow(hwnd, 0)      # SW_HIDE
    except Exception:                                      # noqa: BLE001
        pass


def _log(*args, **kwargs) -> None:
    """pythonw 下 sys.stdout 是 None，print 会抛；日志可有可无，绝不能因此崩。"""
    try:
        print(*args, **kwargs)
    except Exception:                                      # noqa: BLE001
        pass


def parse_args():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", required=True, help="结果 JSON 输出路径")
    ap.add_argument("--game-pid", type=int, default=0, help="游戏进程 pid：前台就是它则只回 is_game")
    ap.add_argument("--shot", default="", help="调试：把截到的窗口图存成 png")
    ap.add_argument("--max-side", type=int, default=768, help="送 VLM 的图最长边（越小越快）")
    ap.add_argument("--vlm-url", default="",
                    help="VLM 服务地址（OpenAI 兼容，形如 http://127.0.0.1:8090/v1）；"
                         "为空或调用失败时回退到本地 llama_cpp（CPU）")
    ap.add_argument("--vlm-key", default="", help="云端 VLM API Key（留空=不带 Authorization）")
    ap.add_argument("--vlm-model", default="", help="云端 VLM 模型 id（本机 llama-server 留空）")
    ap.add_argument("--ocr-mode", choices=["local", "api", "off"], default="local",
                    help="屏幕文字识别方式：local=本地 RapidOCR/PaddleOCR；"
                         "api=云端 VLM API 读屏文字（不加载本地 OCR 模型）；off=不识别文字")
    ap.add_argument("--no-local-fallback", action="store_true",
                    help="API 版：VLM API 失败时不再回退本地 llama_cpp（保证不碰任何本地模型）")
    ap.add_argument("--peek-behind", action="store_true",
                    help="前台是桌宠进程时，改为窥探 Z 序后一个非桌宠窗口（桌宠右键手动窥屏用）")
    ap.add_argument("--fast", action="store_true",
                    help="陪伴模式（v6.0.0）：最长边 512、OCR 文本够用就跳过 VLM、VLM 只给 64 tokens")
    return ap.parse_args()


def ensure_dpi():
    """先声明 DPI 感知，否则截图坐标会被系统缩放错位（进程内只有首次有效，重复调用无害）"""
    try:
        ctypes.windll.shcore.SetProcessDpiAwareness(2)
    except Exception:                              # noqa: BLE001
        try:
            ctypes.windll.user32.SetProcessDPIAware()
        except Exception:                          # noqa: BLE001
            pass


def foreground_window():
    """返回 (标题, pid, (l, t, r, b))；失败时抛异常"""
    from ctypes import wintypes

    user32 = ctypes.windll.user32
    hwnd = user32.GetForegroundWindow()
    if not hwnd:
        raise RuntimeError("GetForegroundWindow 返回空")
    n = user32.GetWindowTextLengthW(hwnd)
    buf = ctypes.create_unicode_buffer(n + 1)
    user32.GetWindowTextW(hwnd, buf, n + 1)
    pid = wintypes.DWORD()
    user32.GetWindowThreadProcessId(hwnd, ctypes.byref(pid))
    rect = wintypes.RECT()
    user32.GetWindowRect(hwnd, ctypes.byref(rect))
    return buf.value, int(pid.value), (rect.left, rect.top, rect.right, rect.bottom)


def grab_window(rect):
    """按窗口矩形截图（覆盖全屏时就是整屏）；矩形不可用时退回整屏"""
    from PIL import ImageGrab

    l, t, r, b = rect
    if r - l < 120 or b - t < 120:
        img = ImageGrab.grab(all_screens=True)
    else:
        img = ImageGrab.grab(bbox=(l, t, r, b), all_screens=True)
    return img.convert("RGB")


def find_behind_window(game_pid):
    """从当前前台窗口往后（Z 序）找第一个可见、非本进程、标题非空且有可用矩形的窗口。

    桌宠是小置顶窗：右键时它自己在前台，直接截它只会看到桌宠。只在 `--peek-behind`
    时使用；找到后把窗口信息当作「前台」交给 OCR / VLM。
    """
    from ctypes import wintypes

    user32 = ctypes.windll.user32
    user32.GetForegroundWindow.restype = wintypes.HWND
    user32.GetWindow.restype = wintypes.HWND
    user32.GetWindow.argtypes = (wintypes.HWND, wintypes.UINT)
    user32.IsWindowVisible.argtypes = (wintypes.HWND,)
    user32.GetWindowTextLengthW.argtypes = (wintypes.HWND,)
    user32.GetWindowTextW.argtypes = (wintypes.HWND, wintypes.LPWSTR, ctypes.c_int)
    user32.GetWindowThreadProcessId.argtypes = (wintypes.HWND, ctypes.POINTER(wintypes.DWORD))
    user32.GetWindowRect.argtypes = (wintypes.HWND, ctypes.POINTER(wintypes.RECT))
    user32.GetWindowLongW.restype = ctypes.c_long
    user32.GetWindowLongW.argtypes = (wintypes.HWND, ctypes.c_int)

    # 系统级全屏覆盖层 / 控制台不是「正在用的窗口」：按标题与工具窗样式跳过。
    deny = ("单击以执行", "Windows 输入体验", "Program Manager", "Godot Engine (Console)",
            "Microsoft Text Input Application", "Realtek Audio Console")
    hwnd = user32.GetForegroundWindow()
    cur = user32.GetWindow(hwnd, 2)          # GW_HWNDNEXT = 2：Z 序下一个窗口
    for _ in range(64):
        if not cur:
            break
        if user32.IsWindowVisible(cur):
            n = user32.GetWindowTextLengthW(cur)
            buf = ctypes.create_unicode_buffer(n + 1)
            user32.GetWindowTextW(cur, buf, n + 1)
            title = buf.value.strip()
            exstyle = int(user32.GetWindowLongW(cur, -20))      # GWL_EXSTYLE
            if (title and not any(d in title for d in deny)
                    and not (exstyle & 0x00000080)):              # WS_EX_TOOLWINDOW
                pid = wintypes.DWORD()
                user32.GetWindowThreadProcessId(cur, ctypes.byref(pid))
                rect = wintypes.RECT()
                user32.GetWindowRect(cur, ctypes.byref(rect))
                r = (rect.left, rect.top, rect.right, rect.bottom)
                if (int(pid.value) != int(game_pid)
                        and r[2] - r[0] >= 200 and r[3] - r[1] >= 120):
                    return title, int(pid.value), r
        cur = user32.GetWindow(cur, 2)
    return None


def load_ocr():
    """优先 RapidOCR（onnxruntime，实测比 PaddleOCR 快 ~4 倍、质量相当）；缺失则回退 PaddleOCR。"""
    try:
        from rapidocr_onnxruntime import RapidOCR

        t0 = time.time()
        engine = RapidOCR()
        _log("[peek] OCR 引擎：RapidOCR（初始化 %.2fs）" % (time.time() - t0), flush=True)
        return ("rapid", engine)
    except Exception as e:                         # noqa: BLE001
        _log("[peek] RapidOCR 不可用（%r），回退 PaddleOCR" % e, flush=True)
    return ("paddle", load_paddle_ocr())


def load_paddle_ocr():
    os.environ.setdefault("PADDLE_PDX_DISABLE_MODEL_SOURCE_CHECK", "True")
    # Paddle 3.3.1 的 PIR 新执行器 + oneDNN 在这几个 OCR 模型上会抛
    # NotImplementedError(... onednn_instruction.cc:118)；而 PaddleX 默认给它们选的就是 mkldnn 模式。
    # 这里把 run_mode 强制成 "paddle"（纯 CPU kernel）绕开该 bug。
    import paddlex.inference.models.runners.paddle_static.runner as R

    _orig = R.resolve_paddle_static_engine_config

    def _patched(model_name, engine_config):
        cfg = _orig(model_name, engine_config)
        cfg["run_mode"] = "paddle"
        return cfg

    R.resolve_paddle_static_engine_config = _patched
    from paddleocr import PaddleOCR

    return PaddleOCR(
        text_detection_model_name="PP-OCRv6_small_det",
        text_detection_model_dir=str(OCR_DIR / "det" / "PP-OCRv6_small_det_infer"),
        text_recognition_model_name="PP-OCRv6_tiny_rec",
        text_recognition_model_dir=str(OCR_DIR / "rec" / "PP-OCRv6_tiny_rec_infer"),
        textline_orientation_model_name="PP-LCNet_x1_0_textline_ori",
        textline_orientation_model_dir=str(OCR_DIR / "cls" / "PP-LCNet_x1_0_textline_ori_infer"),
        use_doc_orientation_classify=False,
        use_doc_unwarping=False,
        use_textline_orientation=False,
        device="cpu",
    )


def run_ocr_items(engine, img, max_side=2048):
    """截图 / 资料图 → OCR 文本框列表（带坐标），供表格还原使用。

    返回 ``[{"text", "score", "x", "y", "x0", "x1", "y0", "y1"}]``（按识别顺序）。
    PaddleOCR 回包没有统一坐标字段时坐标一律为 0——调用方必须能接受「只有文本」。
    """
    import numpy as np

    if max(img.size) > max_side:
        s = max_side / max(img.size)
        img = img.resize((int(img.width * s), int(img.height * s)))
    arr = np.ascontiguousarray(np.asarray(img)[:, :, ::-1])   # PIL RGB → BGR
    kind, ocr = engine
    items = []
    if kind == "rapid":
        res, _ = ocr(arr)
        for r in res or []:
            try:
                text = str(r[1]).strip()
            except (IndexError, TypeError):
                continue
            if not text:
                continue
            try:
                score = float(r[2])
            except (IndexError, TypeError, ValueError):
                score = 0.0
            box = r[0] if len(r) > 0 else []
            xs = [float(p[0]) for p in box] if box else [0.0]
            ys = [float(p[1]) for p in box] if box else [0.0]
            items.append({
                "text": text, "score": score,
                "x": round(sum(xs) / len(xs), 1), "y": round(sum(ys) / len(ys), 1),
                "x0": round(min(xs), 1), "x1": round(max(xs), 1),
                "y0": round(min(ys), 1), "y1": round(max(ys), 1),
            })
    else:
        for r in ocr.predict(arr):
            d = r if isinstance(r, dict) else {}
            texts = [str(t) for t in (d.get("rec_texts") or [])]
            polys = d.get("rec_polys") or d.get("dt_polys") or []
            for i, text in enumerate(texts):
                text = text.strip()
                if not text:
                    continue
                box = polys[i] if i < len(polys) else []
                try:
                    xs = [float(p[0]) for p in box]
                    ys = [float(p[1]) for p in box]
                except (TypeError, ValueError, IndexError):
                    xs, ys = [0.0], [0.0]
                items.append({
                    "text": text, "score": 0.0,
                    "x": round(sum(xs) / len(xs), 1) if xs else 0.0,
                    "y": round(sum(ys) / len(ys), 1) if ys else 0.0,
                    "x0": round(min(xs), 1) if xs else 0.0,
                    "x1": round(max(xs), 1) if xs else 0.0,
                    "y0": round(min(ys), 1) if ys else 0.0,
                    "y1": round(max(ys), 1) if ys else 0.0,
                })
    return items


def run_ocr(engine, img, max_chars=400, max_side=2048):
    """截图 → 识别出的文字（按行拼接，限制长度）；engine 为 load_ocr() 的 (kind, ocr)。

    ``max_chars`` / ``max_side`` 可覆盖：窥屏只要前 400 字（够判断屏幕内容），
    资料扫描要完整读表格（传更大的上限）。
    """
    items = run_ocr_items(engine, img, max_side=max_side)
    items.sort(key=lambda d: (round(d.get("y", 0.0) / 12.0), d.get("x", 0.0)))
    texts = []
    for it in items:
        t = str(it.get("text", "")).strip()
        if t and (not texts or texts[-1] != t):
            texts.append(t)
    return " | ".join(texts)[:max(1, int(max_chars))]


VLM_PROMPT = ("这是一张电脑屏幕截图。用一两句简短的中文描述屏幕上正在做什么"
              "（什么软件、显示的是什么内容）。不要描述聊天内容、账号、密码、金额、姓名等隐私信息；"
              "如果画面以聊天 / 支付 / 账号为主，只说「他在处理私人的事情」。"
              "别猜人物身份，不超过50字。")

# API 版 OCR（v6.0.5）：云端视觉模型读屏文字，替代本地 RapidOCR/PaddleOCR。
OCR_PROMPT = ("请逐行读出这张电脑屏幕截图上的所有可见文字（按从上到下、从左到右），"
              "用「 | 」分隔，不要总结、不要描述画面、不要编造；没有文字就只回答「无」。")
OCR_SYSTEM = "你是屏幕文字提取助手，只输出图片里真实可见的文字。"


def _img_to_b64(img, max_side):
    """缩到 max_side 长边并按生产参数编码 JPEG，返回 (base64, 缩放后图)"""
    import base64

    if img.width > max_side:
        img = img.resize((max_side, max(1, int(img.height * max_side / img.width))))
    buf = io.BytesIO()
    img.save(buf, format="JPEG", quality=82)
    return base64.b64encode(buf.getvalue()).decode(), img


def run_vlm_api(img, max_side, url, timeout=120.0, prompt=VLM_PROMPT, max_tokens=80,
                system="你是一个简短的画面描述助手，始终用简体中文回答。",
                api_key="", model=""):
    """截图 → OpenAI 兼容视觉接口（本机 llama-server 或云端 VLM API）的中文回答。

    ``prompt`` / ``max_tokens`` / ``system`` 可覆盖：资料文件扫描会用更长、更结构化的
    提取提示词；默认值与窥屏路径完全一致。
    v6.0.5：支持云端 API —— ``api_key`` 非空时带 ``Authorization: Bearer``，
    ``model`` 非空时用真实模型 id（本机 llama-server 不校验 model，仍可用 "vlm"）。
    """
    import urllib.request

    b64, _ = _img_to_b64(img, max_side)
    payload = {
        "model": str(model or "").strip() or "vlm",
        "messages": [
            {"role": "system", "content": system},
            {"role": "user", "content": [
                {"type": "text", "text": prompt},
                {"type": "image_url", "image_url": {"url": "data:image/jpeg;base64," + b64}},
            ]},
        ],
        "max_tokens": max(1, int(max_tokens)),
        "temperature": 0.3,
    }
    headers = {"Content-Type": "application/json"}
    key = str(api_key or "").strip()
    if key:
        headers["Authorization"] = "Bearer " + key
    req = urllib.request.Request(
        url.rstrip("/") + "/chat/completions",
        data=json.dumps(payload).encode("utf-8"),
        headers=headers,
    )
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        data = json.loads(resp.read().decode("utf-8"))
    return str(data["choices"][0]["message"]["content"]).strip()


def run_vlm_cpu(img, max_side, prompt=VLM_PROMPT, max_tokens=100):
    """截图 → Qwen2.5-VL 的中文描述（本地 llama_cpp，CPU，兜底路径）。"""
    b64, _ = _img_to_b64(img, max_side)
    from llama_cpp import Llama
    from llama_cpp.llama_chat_format import Qwen25VLChatHandler

    mmproj = next((p for p in MMPROJ_CANDIDATES if p.exists()), None)
    if mmproj is None:
        raise RuntimeError("找不到 mmproj（视觉编码器）")
    handler = Qwen25VLChatHandler(clip_model_path=str(mmproj), verbose=False)
    llm = Llama(model_path=str(VLM_GGUF), chat_handler=handler, n_ctx=4096, n_threads=12, verbose=False)
    out = llm.create_chat_completion(
        messages=[{
            "role": "user",
            "content": [
                {"type": "text", "text": prompt},
                {"type": "image_url", "image_url": {"url": "data:image/jpeg;base64," + b64}},
            ],
        }],
        max_tokens=max(1, int(max_tokens)),
        temperature=0.3,
    )
    return out["choices"][0]["message"]["content"].strip()


def main() -> int:
    _hide_console()
    args = parse_args()
    fast = bool(args.fast)
    # 陪伴模式：更小的图 = 更快的 OCR / VLM；长边 512 对「在玩什么」已经够用。
    max_side = 512 if fast else max(120, int(args.max_side or 768))
    vlm_tokens = 64 if fast else 80
    t0 = time.time()
    logf = open(str(args.out) + ".log", "w", encoding="utf-8")

    def log(msg):
        line = "[%.1fs] %s" % (time.time() - t0, msg)
        _log(line, flush=True)
        logf.write(line + "\n")
        logf.flush()

    ensure_dpi()
    result = {"ok": False, "is_game": False, "fg_title": "", "fg_pid": 0,
              "ocr": "", "vlm": "", "fast": fast, "ocr_ms": 0, "vlm_ms": 0, "ms": {}}
    try:
        title, pid, rect = foreground_window()
        is_game = (args.game_pid > 0 and pid == args.game_pid) or "azure" in title.lower()
        if is_game and args.peek_behind:
            behind = find_behind_window(args.game_pid)
            if behind is not None:
                title, pid, rect = behind
                is_game = False
                log("前台是桌宠，改为窥探其后窗口：%r pid=%d rect=%s" % (title, pid, rect))
            else:
                log("前台是桌宠，且身后没有可用窗口：本次不窥屏")
        result.update(fg_title=title, fg_pid=pid, is_game=is_game, ok=True)
        log("前台窗口：%r pid=%d rect=%s is_game=%s" % (title, pid, rect, is_game))
        if not is_game:
            t = time.time()
            img = grab_window(rect)
            result["ms"]["grab"] = int((time.time() - t) * 1000)
            log("截图 %dx%d" % img.size)
            if args.shot:
                img.save(args.shot)
            ocr_mode = str(getattr(args, "ocr_mode", "local") or "local")
            if ocr_mode == "api":
                # API 版（v6.0.5）：不加载任何本地 OCR 模型，用云端 VLM 读屏文字。
                if not args.vlm_url:
                    log("OCR API 模式缺少 --vlm-url：跳过文字识别")
                else:
                    t = time.time()
                    try:
                        result["ocr"] = run_vlm_api(
                            img, max_side, args.vlm_url, timeout=60.0,
                            prompt=OCR_PROMPT, max_tokens=400, system=OCR_SYSTEM,
                            api_key=args.vlm_key, model=args.vlm_model).replace("\n", " ")[:600]
                        result["ocr_via"] = "api"
                        result["ms"]["ocr"] = int((time.time() - t) * 1000)
                        result["ocr_ms"] = result["ms"]["ocr"]
                        log("OCR-API(%dms)：%s" % (result["ms"]["ocr"], result["ocr"][:120]))
                    except Exception as e:         # noqa: BLE001
                        result["ocr_error"] = repr(e)
                        log("OCR-API 失败：%r" % e)
            elif ocr_mode == "off":
                log("OCR 已关闭（ocr_mode=off）")
            elif OCR_DIR.exists():
                t = time.time()
                try:
                    result["ocr"] = run_ocr(load_ocr(), img, max_side=max_side)
                    result["ms"]["ocr"] = int((time.time() - t) * 1000)
                    result["ocr_ms"] = result["ms"]["ocr"]
                    log("OCR(%dms)：%s" % (result["ms"]["ocr"], result["ocr"][:120]))
                except Exception as e:             # noqa: BLE001
                    result["ocr_error"] = repr(e)
                    log("OCR 失败：%r" % e)
                    traceback.print_exc()
            else:
                log("OCR 模型目录缺失：%s" % OCR_DIR)
            # 陪伴模式：OCR 已读到足够文字就跳过 VLM（VLM 是主要耗时）；隐私过滤在游戏侧照旧。
            skip_vlm = fast and len(str(result["ocr"]).strip()) >= 24
            if skip_vlm:
                log("陪伴模式：OCR 文本已够用，跳过 VLM")
            elif VLM_GGUF.exists() or args.vlm_url:
                t = time.time()
                try:
                    if args.vlm_url:
                        try:
                            text = run_vlm_api(img, max_side, args.vlm_url, max_tokens=vlm_tokens,
                                               api_key=args.vlm_key, model=args.vlm_model)
                            via = "api"
                        except Exception as e:     # noqa: BLE001
                            if fast or args.no_local_fallback:
                                raise                  # 陪伴模式 / API 版不做 CPU 慢回退，直接放弃这次 VLM
                            log("[peek] VLM API 调用失败（%r），回退 CPU 本地推理" % e)
                            text = run_vlm_cpu(img, max_side)
                            via = "cpu"
                    else:
                        text = run_vlm_cpu(img, max_side, max_tokens=48 if fast else 100)
                        via = "cpu"
                    result["vlm"] = text
                    result["vlm_via"] = via
                    result["ms"]["vlm"] = int((time.time() - t) * 1000)
                    result["vlm_ms"] = result["ms"]["vlm"]
                    log("VLM(%dms, %s)：%s" % (result["ms"]["vlm"], via, text))
                except Exception as e:             # noqa: BLE001
                    result["vlm_error"] = repr(e)
                    result["ms"]["vlm"] = int((time.time() - t) * 1000)
                    result["vlm_ms"] = result["ms"]["vlm"]
                    log("VLM 失败：%r" % e)
                    traceback.print_exc()
            else:
                log("VLM 模型缺失：%s" % VLM_GGUF)
    except Exception as e:                         # noqa: BLE001
        result["ok"] = False
        result["error"] = repr(e)
        log("整体失败：%r" % e)
        traceback.print_exc()
    finally:
        result["ms"]["total"] = int((time.time() - t0) * 1000)
        tmp = str(args.out) + ".tmp"
        with open(tmp, "w", encoding="utf-8") as f:
            json.dump(result, f, ensure_ascii=False)
        os.replace(tmp, args.out)                  # 原子落盘：游戏侧读到的永远是完整 JSON
        log("完成：%s" % json.dumps(result, ensure_ascii=False)[:300])
        logf.close()
    return 0


if __name__ == "__main__":
    sys.exit(main())
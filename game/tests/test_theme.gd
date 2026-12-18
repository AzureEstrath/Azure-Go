extends SceneTree
## 主题 / 配色门卫（v5.0.0；v5.0.9 起六套预设）：每套都要过 WCAG 对比度，不只靠肉眼。
## 运行：godot --headless --path game --script res://tests/test_theme.gd

var _total := 0
var _fail := 0

const REQUIRED_KEYS := [
	"paper", "paper_warm", "paper_tone", "ink", "ink_soft", "accent", "danger",
	"warn", "deep", "on_accent", "panel", "panel_soft", "panel_dark", "border",
	"bubble_user", "hover", "world", "ambient", "energy", "label", "label_outline",
	"shadow", "serif", "header_bg", "header_fg", "header_muted",
]

func _initialize() -> void:
	_run()
	quit(0 if _fail == 0 else 1)

func _check(name: String, ok: bool) -> void:
	_total += 1
	if ok:
		print("  PASS  ", name)
	else:
		_fail += 1
		print("  FAIL  ", name)

func _run() -> void:
	print("[theme] 主题自检（调色板完整性 / WCAG 对比度 / 字体缓存）")
	for id in ["warm", "classic", "mist", "dark", "bordeaux", "snowink_rain"]:
		_test_preset(id)
	GufengTheme.apply_preset("mist")
	if _fail == 0:
		print("[theme] PASS：", _total, " 项断言全部通过")
	else:
		print("[theme] FAIL：", _total, " 项断言中 ", _fail, " 项失败")

func _test_preset(id: String) -> void:
	GufengTheme.apply_preset(id)
	var p: Dictionary = GufengTheme.PALETTES[id]
	var keys_ok := true
	for k in REQUIRED_KEYS:
		if not p.has(k):
			keys_ok = false
	_check("%s：语义 token 完整" % id, keys_ok)
	_check("%s：正文 / 纸面对比 ≥ 7:1" % id,
		GufengTheme.contrast_ratio(GufengTheme.INK, GufengTheme.PAPER) >= 7.0)
	_check("%s：次级文字 / 纸面对比 ≥ 4.5:1" % id,
		GufengTheme.contrast_ratio(GufengTheme.INK_SOFT, GufengTheme.PAPER) >= 4.5)
	_check("%s：强调按钮文字 / 底色对比 ≥ 4.5:1" % id,
		GufengTheme.contrast_ratio(GufengTheme.ON_ACCENT, GufengTheme.ACCENT) >= 4.5)
	_check("%s：标题条文字 / 底色对比 ≥ 4.5:1" % id,
		GufengTheme.contrast_ratio(GufengTheme.HEADER_FG, GufengTheme.HEADER_BG) >= 4.5)
	_check("%s：聊天标题条随主题明暗（INK 仍可读）" % id,
		GufengTheme.contrast_ratio(GufengTheme.INK, GufengTheme.PANEL_BG) >= 4.5)
	_check("%s：输入框文字 / 浅底对比 ≥ 4.5:1" % id,
		GufengTheme.contrast_ratio(GufengTheme.DEEP, GufengTheme.PAPER_WARM) >= 4.5)
	_check("%s：危险按钮文字 / 雾面对比 ≥ 4.5:1" % id,
		GufengTheme.contrast_ratio(GufengTheme.CINNABAR, GufengTheme.PANEL_SOFT) >= 4.5)

	# 字体缓存：同一主题内复用，换主题后失效重建。
	var f1 := GufengTheme.font()
	var f2 := GufengTheme.font()
	_check("%s：正文 SystemFont 复用缓存" % id, f1 == f2)
	GufengTheme.apply_preset(id)
	var f3 := GufengTheme.font()
	_check("%s：换主题后字体缓存失效" % id, f3 != f1)

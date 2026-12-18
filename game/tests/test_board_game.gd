extends SceneTree
## 桌游引擎 + 参考层自检（headless，无外部依赖）
## 覆盖：阵营选择、候选行动、状态摘要、连续对局不崩、群聊调度。
## 运行：godot --headless --path game --script res://tests/test_board_game.gd

var _total := 0
var _fail := 0


func _initialize() -> void:
	_test_faction_choice()
	_test_free_teams()
	_test_candidates_and_summary()
	_test_table_summary_and_chains()
	_test_action_claims()
	_test_simulation()
	_test_chat()
	_test_chat_two_rounds()
	_test_chat_priority()
	_test_talk_lines()
	_test_state_answers()
	print("\n%d checks, %d failed" % [_total, _fail])
	quit(1 if _fail > 0 else 0)


func _check(name: String, ok: bool) -> void:
	_total += 1
	if ok:
		print("  PASS  ", name)
	else:
		_fail += 1
		print("  FAIL  ", name)


func _test_faction_choice() -> void:
	var sci := GameState.new(2, 1, 1, 123, "sci")
	_check("2人局玩家可选科考", String(sci.players[0]["faction"]) == "sci")
	var pirate := GameState.new(2, 1, 1, 123, "pirate")
	_check("2人局玩家可选海盗", String(pirate.players[0]["faction"]) == "pirate")
	var four := GameState.new(4, 1, 1, 123, "pirate")
	var sci_n := 0
	var pirate_n := 0
	for p in four.players:
		if String(p["faction"]) == "sci":
			sci_n += 1
		else:
			pirate_n += 1
	_check("4人局阵营人数仍为 2/2", sci_n == 2 and pirate_n == 2)
	_check("玩家仍在 0 号位", int(four.players[0]["id"]) == 0)


func _test_free_teams() -> void:
	var one_three := GameState.new(4, 1, 1, 321, "sci",
		["sci", "pirate", "pirate", "pirate"])
	var sci_n := 0
	for p in one_three.players:
		if String(p["faction"]) == "sci":
			sci_n += 1
	_check("自由组队 1v3 生效", sci_n == 1)
	var three_one := GameState.new(4, 1, 1, 322, "pirate",
		["pirate", "sci", "sci", "sci"])
	var pir_n := 0
	for p in three_one.players:
		if String(p["faction"]) == "pirate":
			pir_n += 1
	_check("自由组队 3v1 生效", pir_n == 1)
	_check("自由组队不改玩家座位", String(three_one.players[0]["faction"]) == "pirate")
	var invalid := GameState.new(4, 1, 1, 323, "sci",
		["sci", "sci", "sci", "sci"])
	var fallback := 0
	for p in invalid.players:
		if String(p["faction"]) == "sci":
			fallback += 1
	_check("非法全同阵营回退 2/2", fallback == 2)


func _test_candidates_and_summary() -> void:
	var st := GameState.new(3, 1, 5, 456, "sci")
	var text := BoardGameBrain.state_summary(st)
	_check("摘要含阶段", "阶段" in text)
	_check("摘要含 AP", "AP" in text)
	var cands := BoardGameBrain.candidates(st)
	_check("候选非空", cands.size() > 0)
	_check("候选按分数降序", cands.size() < 2 or float(cands[0]["score"]) >= float(cands[-1]["score"]))
	var top := BoardGameBrain.recommended(st)
	_check("推荐行动有 kind", String(top.get("kind", "")) != "")
	_check("候选文本可读", BoardGameBrain.candidates_text(st).length() > 0)
	_check("同一行动者连续 8 次强制结束", BoardGameView.needs_force_end_turn(8, 0))
	_check("连续免费动作 3 次强制结束", BoardGameView.needs_force_end_turn(1, 3))
	_check("正常 3 次行动不强制结束", not BoardGameView.needs_force_end_turn(3, 1))


## v6.0.1：群聊用的全局局势必须列所有人，自己的聊天链只收自己说过的话。
func _test_table_summary_and_chains() -> void:
	var st := GameState.new(4, 1, 1, 456, "sci")
	var table := BoardGameBrain.table_summary(st, 1)
	_check("全局局势列出所有玩家", table.contains("所有玩家") and table.contains("（你）"))
	_check("全局局势含当前行动", table.contains("当前行动"))
	_check("全局局势含我的阵营任务", table.contains("我的阵营任务"))
	var all_named := true
	for p in st.players:
		if not table.contains(String(p.get("name", "?"))):
			all_named = false
	_check("全局局势不遗漏任何玩家", all_named)

	var chat := BoardGameChat.new()
	chat.add("assistant", "azure", "Azure", "我先去看看。")
	chat.add("assistant", "bordeaux", "Bordeaux", "别抢我的样本。")
	chat.add("assistant", "azure", "Azure", "那我等你回来。")
	var own := chat.recent_by("azure", 3)
	_check("自己的聊天链只含自己", own.contains("我先去看看") and own.contains("那我等你回来"))
	_check("自己的聊天链不串别人", not own.contains("别抢我的样本"))


## v6.0.1：行动幻觉门卫——没发生过的「我刚…」不能当成台词。
func _test_action_claims() -> void:
	var v := BoardGameView.new()
	_check("没行动过时不能认领行动", v._claims_unreal_action("我刚把样本送回舱了。", "azure"))
	v._action_history = [{"aid": "azure", "name": "Azure", "label": "潜航移动", "kind": "sub_move"}]
	_check("真实做过的行动可以认领", not v._claims_unreal_action("我刚潜航到透光层。", "azure"))
	_check("编造别的行动仍被挡", v._claims_unreal_action("我刚把样本送回舱了。", "azure"))
	_check("决定台词禁止过去时", v._claims_past_action("我刚抢了他们的样本。"))
	_check("普通打算不算过去时", not v._claims_past_action("我去透光层看看。"))
	v.free()


func _test_simulation() -> void:
	var st := GameState.new(4, 0, 5, 789, "sci")
	var steps := 0
	while not st.finished and steps < 1200:
		if st.phase_over:
			st.end_phase_and_continue()
			continue
		if not st.question_pending.is_empty():
			st.answer_question(true)
			steps += 1
			continue
		var cands := BoardGameBrain.candidates(st)
		var acted := false
		for a in cands:
			if BoardGameBrain.apply(st, a):
				acted = true
				break
		if not acted:
			st.act_end_turn()
		steps += 1
	_check("连续对局不卡死（%d 步）" % steps, steps < 1200)
	_check("对局有推进（阶段/回合）", st.phase >= 2 or st.round_num >= 2 or st.finished)


func _test_chat() -> void:
	var rng := RandomNumberGenerator.new()
	var c := BoardGameChat.new()
	c.add("player", "player", "你", "@Bordeaux 你先下哪层？")
	var mentioned := c.mention_targets(c.messages[0]["text"], ["azure", "bordeaux", "snowink"])
	_check("@ 能识别到 Bordeaux", mentioned.has("bordeaux"))
	var responders := c.choose_responders(c.messages[0]["text"], ["azure", "bordeaux", "snowink"])
	_check("@ 提及优先回复", responders.has("bordeaux"))
	c.mark_spoke("bordeaux")
	_check("冷却期内不再抢话", not c.choose_responders("嗯，我先看看。", ["bordeaux"]).has("bordeaux"))
	_check("最近消息可读", "Bordeaux" in c.recent(4) or "你：" in c.recent(4))
	var dup := BoardGameChat.new()
	_check("首次台词写入", dup.add("assistant", "bordeaux", "Bordeaux", "去右上，那里光线好。"))
	_check("复读台词被丢弃", not dup.add("assistant", "bordeaux", "Bordeaux", "去右上，那里光线好。"))
	_check("首位开场白可写入",
		dup.add("assistant", "snowink", "Snowink", "人齐了，开局吧——我先坐这儿。"))
	_check("另一位助手不重复同一个开头",
		not dup.add("assistant", "azure", "Azure", "人齐了，开局吧。"))
	_check("单字碎片被丢弃", not BoardGameChat.is_meaningful("棋"))
	_check("两字碎片被丢弃", not BoardGameChat.is_meaningful("还是"))
	_check("故障兜底台词被丢弃", not BoardGameChat.is_meaningful("唔...我脑子有点转不过来了"))
	_check("正常短反应保留", BoardGameChat.is_meaningful("嗯"))
	_check("短回复「我在」保留", BoardGameChat.is_meaningful("我在。"))
	_check("短回复「在呢」保留", BoardGameChat.is_meaningful("在呢。"))
	_check("短回复「听着」保留", BoardGameChat.is_meaningful("听着。"))
	_check("三个字的自然短句保留", BoardGameChat.is_meaningful("在的呀。"))
	_check("正常台词保留", BoardGameChat.is_meaningful("我去透光层找样本，你们呢？"))
	_check("碎片写不进聊天", not dup.add("assistant", "azure", "Azure", "这"))
	var last := BoardGameChat.new()
	last.add("assistant", "azure", "Azure", "我先下透光层看看。")
	_check("能识别最近发言人", last.last_speaker() == "azure")
	var ids := ["azure", "bordeaux", "snowink"]
	var target := BoardGameChat.new()
	_check("叫名字也算点名（Azure）", target.mention_targets("Azure帮我看看", ids) == ["azure"])
	_check("叫名字也算点名（Snowink）", target.mention_targets("Snowink 你觉得呢", ids) == ["snowink"])
	var picked := target.choose_responders("Azure帮我看看怎么走", ids, rng)
	_check("点名只让被点名者接", picked == ["azure"])
	var hist := BoardGameChat.new()
	hist.add("player", "player", "你", "我在哪？")
	hist.add("assistant", "azure", "Azure", "你在海表右上角。")
	_check("群聊上下文带说话者和内容",
		("你：我在哪？" in hist.recent(5)) and ("Azure：你在海表右上角。" in hist.recent(5)))
	var quoted := BoardGameChat.new()
	quoted.add("assistant", "azure", "Azure", "你在海表右上角。",
		{"name": "你", "text": "我在哪？"})
	_check("QQ 式引用写进消息",
		String((quoted.messages[0]["reply_to"] as Dictionary).get("text", "")) == "我在哪？")
	_check("上下文带引用信息", "回复 你：我在哪？" in quoted.recent(3))


func _test_chat_two_rounds() -> void:
	var c := BoardGameChat.new()
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261109
	var ids := ["azure", "bordeaux", "snowink"]
	c.add("player", "player", "你", "这局怎么分工？我想去透光层。")
	var r1 := c.choose_responders("这局怎么分工？我想去透光层。", ids, rng)
	_check("两轮-第一轮有 0~2 人回应", r1.size() >= 0 and r1.size() <= 2)
	for id in r1:
		c.mark_spoke(String(id))
	var r2 := c.choose_responders("@Azure 你跟我走？", ids, rng)
	_check("两轮-@ 指定必答", r2.has("azure"))
	var r3 := c.choose_responders("那就这么定。", ids, rng)
	var blocked := true
	for id in r1:
		if r3.has(id):
			blocked = false
	_check("两轮-冷却内不连续抢话", blocked)
	# v5.4.0：普通陈述也保证有一位接话，并按「最久没说话」轮换（B 助手不再插不上嘴）。
	var fresh := BoardGameChat.new()
	var total := 0
	var seen := {"azure": 0, "bordeaux": 0, "snowink": 0}
	for i in 30:
		var r4 := fresh.choose_responders("随便聊聊，今天有点累。", ids, rng)
		total += r4.size()
		for id4 in r4:
			seen[String(id4)] += 1
			# 用递增序号模拟「刚刚说过」：同一毫秒内连续调用不会把时间戳写成相同值。
			fresh._spoke_at[String(id4)] = i + 1
	_check("普通陈述每句至少一位接话（30 句共 %d 人）" % total, total >= 30)
	_check("三位助手轮换发言（%d/%d/%d）" % [seen["azure"], seen["bordeaux"], seen["snowink"]],
		seen["azure"] >= 8 and seen["bordeaux"] >= 8 and seen["snowink"] >= 8)
	# 问句更容易有第二位接话（不再只有一个人理玩家）。
	var fresh2 := BoardGameChat.new()
	var two := 0
	for i in 20:
		if fresh2.choose_responders("你们觉得下一步怎么走？", ids, rng).size() == 2:
			two += 1
	_check("问句会有第二位接话（20 次中 %d 次）" % two, two >= 1)


## v6.0.3：玩家 @ 必须排在最前，且不会被后来的普通消息挤掉。
func _test_chat_priority() -> void:
	var v := BoardGameView.new()
	v._enqueue_chat({"text": "普通一"}, false)
	v._enqueue_chat({"text": "普通二"}, false)
	v._enqueue_chat({"text": "@Azure 你在吗"}, true)
	_check("@ 插到普通消息前面", String(v._chat_queue[0]["text"]) == "@Azure 你在吗")
	v._enqueue_chat({"text": "@Snowink 我懂了"}, true)
	_check("多个 @ 仍按发送顺序",
		String(v._chat_queue[0]["text"]) == "@Azure 你在吗"
		and String(v._chat_queue[1]["text"]) == "@Snowink 我懂了")
	for i in 10:
		v._enqueue_chat({"text": "普通 %d" % i}, false)
	_check("队列有上限", v._chat_queue.size() == BoardGameView.CHAT_QUEUE_MAX)
	_check("普通消息挤不掉 @",
		String(v._chat_queue[0]["text"]) == "@Azure 你在吗"
		and String(v._chat_queue[1]["text"]) == "@Snowink 我懂了")
	v._chat_queue.clear()
	for i in 8:
		v._enqueue_chat({"text": "@Azure %d" % i}, true)
	_check("全是 @ 时只丢最旧的一条",
		String(v._chat_queue[0]["text"]) == "@Azure %d" % (8 - BoardGameView.CHAT_QUEUE_MAX))
	v.free()


func _test_talk_lines() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 20261110
	var ids := ["azure", "bordeaux", "snowink"]
	var ok_all := true
	for aid in ids:
		var line: String = BoardGameTalk.pick("before", aid, "", "", rng)
		if line == "" or not BoardGameChat.is_meaningful(line):
			ok_all = false
	_check("行动前有本地台词", ok_all)
	var kinds := ["sub_move", "dock_out", "outside_move", "outside_return",
		"seize", "jam", "marker", "switch_sub", "use_item", "end_turn"]
	var kinds_ok := true
	for kind in kinds:
		var line2: String = BoardGameTalk.pick("during", "azure", kind, "", rng)
		if line2 == "" or not BoardGameChat.is_meaningful(line2):
			kinds_ok = false
	_check("行动中按行动类型都有本地台词", kinds_ok)
	var avoid := BoardGameTalk.pick("during", "bordeaux", "seize", "这件归我了。", rng)
	_check("本地台词会避开上一句", avoid != "这件归我了。" and avoid != "")
	# v6.0.3：聊天回复已取消通用池；剩余本地池只服务真实行动。
	_check("本地池不再包含聊天回复阶段",
		BoardGameTalk.pick("reply", "azure", "", "", rng) == ""
		and BoardGameTalk.pick("tease", "azure", "", "", rng) == ""
		and BoardGameTalk.pick("idle", "azure", "", "", rng) == "")


func _test_state_answers() -> void:
	var st := GameState.new(4, 1, 1, 777, "sci")
	var rng := RandomNumberGenerator.new()
	rng.seed = 777
	var where: String = BoardGameTalk.answer(st, "我现在在哪？", 1, rng)
	_check("局面问答回答位置", ("你在" in where) and ("海表" in where or "层" in where))
	var next: String = BoardGameTalk.answer(st, "下一步怎么走？", 1, rng)
	_check("局面问答给出建议或当前行动者", ("建议" in next) or ("先" in next) or ("轮到" in next))
	var task: String = BoardGameTalk.answer(st, "任务是什么", 1, rng)
	_check("局面问答返回任务", "任务" in task)
	var you: String = BoardGameTalk.answer(st, "你在哪", 1, rng)
	_check("局面问答区分你/我", ("我在" in you) or ("我也在这儿" in you))
	var win: String = BoardGameTalk.answer(st, "你觉得谁会赢？", 1, rng)
	_check("胜负问题不塞事实块", win == "")
	var camp: String = BoardGameTalk.answer(st, "你们觉得哪个阵营会赢", 1, rng)
	_check("阵营胜负题不误判成位置", camp == "")
	_check("意图识别区分位置与胜负",
		BoardGameTalk.intent("我在哪") == "where"
		and BoardGameTalk.intent("哪个阵营会赢") == "win"
		and BoardGameTalk.intent("你的发言特长") == "")

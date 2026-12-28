extends RefCounted
## 六人双地主，首个农民走完后保留终手。用实际模拟器推进过牌与接牌。
const Third = preload("res://scripts/ai/third_policy.gd")
const Fourth = preload("res://scripts/ai/fourth_policy.gd")
const Agent = preload("res://scripts/ai/agent.gd")
const Advanced = preload("res://scripts/ai/advanced_policy.gd")
const Simulator = preload("res://scripts/ai/simulator.gd")
const Combo = preload("res://scripts/core/combo.gd")


static func title() -> String:
	return "六人对局终手与领出权"


static func _deal(t, landlords: Array, last_rank: int = 4) -> Dictionary:
	var state := Simulator.deal_mode(1, "six3")
	state.landlordSeats = landlords
	state.farmerSeats = []
	state.landlordWinNeed = 1
	state.farmerWinNeed = 2
	state.turnSeat = 0
	for seat in 6:
		var landlord := landlords.has(seat)
		state.roles[seat] = "landlord" if landlord else "farmer"
		state.entitlements[seat] = 1 if landlord else 0
		if not landlord:
			state.farmerSeats.append(seat)
		state.hands[seat] = t.cards([[5, 1], [8, 1], [11, 1], [14, 1]])
	state.hands[0] = [t.card(last_rank)]
	var move: Dictionary = Simulator.legal_moves(state, 0)[0]
	Simulator.apply_move(state, 0, move)
	return state


static func _choose(state: Dictionary, known: Dictionary = {}) -> Dictionary:
	var obs := Simulator.observe(state, state.turnSeat)
	obs["knownHands"] = known
	return Advanced.new(Agent.get_policy("six3")).choose_action(obs, state.rng)


static func _test_farmer_guard(t) -> void:
	var state := _deal(t, [1, 4])
	state.hands[1] = t.cards([[7,4],[8,5],[9,5],[10,6]])
	state.hands[2] = t.cards([[3,5],[9,4],[11,1],[12,1],[13,1],[14,1]])
	for move in Simulator.legal_moves(state, 1):
		if move.combo.type == "bomb" and move.combo.mainRank == 7:
			Simulator.apply_move(state, 1, move)
			break
	var obs := Simulator.observe(state, 2)
	for search in [false, true]:
		var fourth := Fourth.new(Agent.get_policy("six3"), search)
		obs.players[3].finished = false
		obs.players[1].count = 16
		t.eq(fourth.choose_action(obs).action, "pass", "下一家农民仍能跟牌")
		obs.players[3].finished = true
		var reply := fourth.choose_action(obs)
		t.eq(reply.get("move", {}).get("cards", []), state.hands[2].slice(5, 9), "越过走完队友，以整组四个9拦地主，保留五星炸")
		obs.players[1].count = fourth.farmer_guard_limit + 1
		t.eq(fourth.choose_action(obs).action, "pass", "地主剩牌较多时保留整炸")


static func _test_solo_support(t) -> void:
	var state := _deal(t, [1])
	state.farmerWinNeed = 3
	state.entitlements[1] = 2
	state.hands[1] = t.cards([[7,4],[8,5],[9,5],[10,6],[11,4]])
	for move in Simulator.legal_moves(state, 1):
		if move.combo.type == "bomb" and move.combo.mainRank == 7:
			Simulator.apply_move(state, 1, move)
			break
	for search in [false, true]:
		var fourth := Fourth.new(Agent.get_policy("six3"), search)
		state.hands[2] = t.cards([[3,1],[5,1],[8,1],[9,4],[12,1],[15,1]])
		var obs := Simulator.observe(state, 2)
		var reply := fourth.choose_action(obs)
		t.eq(reply.get("move", {}).get("cards", []), state.hands[2].slice(3, 7), "独龙局散手农民提前用整炸辅助短手队友")
		obs.players[1].count = 21
		t.eq(fourth.choose_action(obs).action, "pass", "地主超过二十张时保留控制牌")
		obs.players[1].count = 20
		for seat in [3, 4, 5]:
			obs.players[seat].count = 14
		t.eq(fourth.choose_action(obs).action, "pass", "队友长手且仅有一炸时保留控制牌")
		state.hands[2] = t.cards([[3,4],[5,1],[8,1],[9,4],[12,1],[15,1]])
		obs = Simulator.observe(state, 2)
		for seat in [3, 4, 5]:
			obs.players[seat].count = 14
		t.eq(fourth.choose_action(obs).action, "play", "队友长手但自己仍有备用炸时可以兑炸")
		state.hands[2] = t.cards([[3,1],[4,1],[5,1],[6,1],[7,1],[9,4]])
		obs = Simulator.observe(state, 2)
		t.eq(fourth.choose_action(obs).action, "play", "整炸接回可用顺子收尾，保留原有冲刺选择")


static func run(t) -> bool:
	_test_farmer_guard(t)
	_test_solo_support(t)
	var state := _deal(t, [1, 4])
	t.eq(state.farmerFinishedCount, 1, "首家农民走完，仍差一名")
	t.eq(state.winnerCamp, null, "未达到农民胜利门槛")
	t.eq(state.lastPlaySeat, 0, "保留终手出牌人")
	t.eq(state.currentCards.size(), 1, "模拟器保留农民最后一张牌")
	t.eq(_choose(state).action, "pass", "下家地主全过即领出，不浪费压牌")
	state.hands[1] = [t.card(7)]
	t.eq(_choose(state).action, "play", "地主能直接取胜时仍接完")
	state.hands[1] = t.cards([[6, 1], [10, 1]])
	Simulator.apply_pass(state, 1)
	t.eq(_choose(state).action, "play", "农民可接已走队友牌，阻止地主领出")
	for seat in range(2, 5):
		Simulator.apply_pass(state, seat)
	t.eq(state.turnSeat, 5, "所有未出完者均需表态")
	t.ok(state.currentCombo != null, "剩最后一名时仍保留终手")
	Simulator.apply_pass(state, 5)
	t.eq(state.turnSeat, 1, "五家全过，由出完者之后首个活跃座位领出")
	t.eq(state.currentCombo, null, "全过后清桌")

	state = _deal(t, [3, 4])
	t.eq(_choose(state).action, "pass", "下一名农民可继承领出，不抢队友牌")
	Simulator.apply_pass(state, 1)
	Simulator.apply_pass(state, 2)
	var take := _choose(state)
	t.eq(take.action, "play", "终手之后是农民，地主有普通牌就争取领出")
	if take.action == "play":
		t.ok(Combo.can_beat(take.move.combo, state.currentCombo), "争领出的牌能压过桌面")
		Simulator.apply_move(state, 3, take.move)
		t.eq(state.lastPlaySeat, 3, "接牌后原终手退出，牌权归新出牌人")
		t.eq(state.passCount, 0, "接牌后重新计过牌家数")

	state = _deal(t, [3, 4])
	Simulator.apply_pass(state, 1)
	Simulator.apply_pass(state, 2)
	state.hands[3] = t.cards([[3, 4], [4, 1]])
	t.eq(_choose(state).action, "pass", "农民仍有四张时不为夺权轻易交炸")
	state.hands[1] = [t.card(9)]
	t.eq(_choose(state).action, "play", "再放行就可能输，地主可用炸弹夺权")

	state = _deal(t, [3, 4])
	Simulator.apply_pass(state, 1)
	state.hands[3] = [t.card(10)]
	t.eq(_choose(state, { 3: state.hands[3] }).action, "play", "农民拦截下一家能接完的明牌地主")
	state.hands[3] = [t.card(3)]
	t.eq(_choose(state, { 3: state.hands[3] }).action, "pass", "对手接不住时保留队友牌权")
	state.hands[2] = [t.card(8)]
	var win := _choose(state)
	if win.action == "play":
		Simulator.apply_move(state, 2, win.move)
	t.eq(state.winnerCamp, "farmer", "第二名农民直接接完结束对局")

	state = _deal(t, [2, 5])
	state.hands[1] = []
	state.finished[1] = true
	state.turnSeat = 2
	t.eq(_choose(state).action, "pass", "出完者之后还有已走席位时跳过")

	# 0 号农民出 A 走完，1 号地主过，3 号明牌 2 可以接完，仍须拦截。
	state = _deal(t, [1, 2], 14)
	Simulator.apply_pass(state, 1)
	state.hands[2] = t.cards([[6, 4], [8, 1]])
	state.hands[3] = [t.card(15)]
	var third := Third.new(Agent.get_policy("six3"))
	var obs := Simulator.observe(state, 2)
	obs.knownHands = { 3: state.hands[3] }
	t.ok(not obs.legalMoves.is_empty(), "有炸弹可以压 A")
	t.eq(third.choose_action(obs).action, "play", "单 A 拦不住明牌 2，允许炸弹救场")
	t.eq(third._six_search_limit(obs), 10, "六人地主十张")
	t.eq(third._six_search_limit(Simulator.observe(state, 3)), 8, "六人农民八张")
	state.hands[2] = t.cards([[6, 4]])
	t.eq(third.choose_action(Simulator.observe(state, 2)).action, "play", "炸完即胜时直接结束")
	state = _deal(t, [3, 4], 14)
	Simulator.apply_pass(state, 1)
	Simulator.apply_pass(state, 2)
	state.hands[1] = [t.card(9)]
	state.hands[3] = t.cards([[6, 4], [8, 1]])
	t.eq(third.choose_action(Simulator.observe(state, 3)).action, "play", "敌方即将领出时保留紧急夺权")

	state = _deal(t, [1, 2])
	Simulator.apply_pass(state, 1)
	state.landlordWinNeed = 2
	state.hands[2] = t.cards([[10, 7]])
	for spec in [[[5, 6]], [[4, 3], [5, 3], [6, 3]], [[9, 4], [3, 1], [4, 1]], [[9, 4], [3, 2], [4, 2]]]:
		state.currentCards = t.cards(spec)
		state.currentCombo = Combo.analyze_combo(state.currentCards)
		obs = Simulator.observe(state, 2)
		obs.knownHands = { 3: state.hands[3], 4: state.hands[4], 5: state.hands[5] }
		t.eq(_choose(state, obs.knownHands).action, "play", "原策略出炸 " + t.show(spec))
		t.eq(third.choose_action(obs).action, "pass", "难接终手留给队友 " + t.show(spec))
		obs.landlordWinNeed = 1
		t.eq(third.choose_action(obs).action, "play", "可直接赢则出炸")
	state.hands[5] = t.cards([[12, 7]])
	obs = Simulator.observe(state, 2)
	obs.knownHands = { 3: state.hands[3], 4: state.hands[4], 5: state.hands[5] }
	t.eq(third.choose_action(obs).action, "play", "后位明牌七星炸能接完，取消让牌")

	state = _deal(t, [1, 4])
	state.hands[1] = t.cards([[7, 4], [3, 3], [6, 3], [9, 2]])
	state.hands[2] = t.cards([[8, 4], [10, 4], [11, 1], [12, 1], [14, 1]])
	for move in Simulator.legal_moves(state, 1):
		if move.combo.type == "bomb":
			Simulator.apply_move(state, 1, move)
			break
	obs = Simulator.observe(state, 2)
	var fourth := Fourth.new(Agent.get_policy("six3"))
	t.eq(third.choose_action(obs).action, "pass", "第三版放过余八张的地主")
	var reply := fourth.choose_action(obs)
	t.eq(reply.get("move", {}).get("cards", []), state.hands[2].slice(0, 4), "第四版以最小炸弹拦截")
	obs.landlordWinNeed = 2
	t.eq(fourth.choose_action(obs).action, "pass", "地主走完仍差一人时沿用原判断")
	return true

extends RefCounted
## 六人双地主，首个农民走完后保留终手。用实际模拟器推进过牌与接牌。
const Agent = preload("res://scripts/ai/agent.gd")
const Advanced = preload("res://scripts/ai/advanced_policy.gd")
const Simulator = preload("res://scripts/ai/simulator.gd")
const Combo = preload("res://scripts/core/combo.gd")


static func title() -> String:
	return "六人对局终手与领出权"


static func _deal(t, landlords: Array) -> Dictionary:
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
	state.hands[0] = [t.card(4)]
	var move: Dictionary = Simulator.legal_moves(state, 0)[0]
	Simulator.apply_move(state, 0, move)
	return state


static func _choose(state: Dictionary, known: Dictionary = {}) -> Dictionary:
	var obs := Simulator.observe(state, state.turnSeat)
	obs["knownHands"] = known
	return Advanced.new(Agent.get_policy("six3")).choose_action(obs, state.rng)


static func run(t) -> bool:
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
	return true

extends RefCounted
## 固定局面验证战术，不依赖洗牌顺序或随机胜率。
const Third = preload("res://scripts/ai/third_policy.gd")
const ShapeCandidate = preload("res://tests/fourth_shape_candidate.gd")
const PlanCandidate = preload("res://tests/fourth_plan_candidate.gd")
const MidgamePlan = preload("res://scripts/ai/midgame_plan.gd")
const LeadReply = preload("res://scripts/ai/lead_reply.gd")
const Evaluate = preload("res://scripts/ai/evaluate.gd")
const Distance = preload("res://scripts/ai/hand_distance.gd")
const Pimc = preload("res://scripts/ai/pimc.gd")
const Simulator = preload("res://scripts/ai/simulator.gd")
const Room = preload("res://scripts/room/room.gd")
const LeadPlanner = preload("res://scripts/ai/advanced_lead_planner.gd")
const Agent = preload("res://scripts/ai/agent.gd")
const Combo = preload("res://scripts/core/combo.gd")
const Actions = preload("res://scripts/room/actions.gd")
const BotActionPlanner = preload("res://scripts/server/bot_action_planner.gd")


static func title() -> String:
	return "战术AI 接牌与让牌"


static func _plan(room: Room) -> Dictionary:
	return BotActionPlanner.plan(room, room.players[room.seats[0]])


static func _test_fourth_lead(t) -> void:
	# 4300074，原先领出 3 到 10 的顺子，把五个对子拆成单张。
	var state := Simulator.deal_mode(1, "six3")
	var seat: int = state.farmerSeats[0]
	state.turnSeat = seat
	state.hands[seat] = t.cards([[3,2],[4,1],[5,2],[6,2],[7,2],[8,4],[9,2],[10,1],[11,2],[12,3],[13,2]])
	var obs := Simulator.observe(state, seat)
	var fourth := ShapeCandidate.new(Agent.get_policy("six3"))
	var action := fourth.choose_action(obs, state.rng)
	t.eq(action.move.cards.map(func(card): return card.rank), [8,8,8,8,4,10], "四带两单保留五对")


static func _test_landlord_low_lead(t) -> void:
	# 5500014，先处理 4，留下 A、2 和整炸用于跟牌。
	var state := Simulator.deal_mode(5500014, "six3")
	var seat: int = 3
	state.turnSeat = seat
	state.hands[seat] = t.cards([[4,1],[13,4],[14,1],[15,1]])
	var obs := Simulator.observe(state, seat)
	for search in [false, true]:
		var fourth := Agent.make_advanced_policy("fourth", Agent.get_policy("six3"), search)
		var action: Dictionary = fourth.choose_action(obs, state.rng)
		t.eq(action.move.cards.map(func(card): return card.rank), [4], "地主先出难跟的 4，保留控场牌")
	state.hands[seat] = t.cards([[4,1],[5,1],[13,4]])
	obs = Simulator.observe(state, seat)
	var policy := Agent.make_advanced_policy("fourth", Agent.get_policy("six3"), true)
	t.eq(policy.choose_action(obs).move.cards.size(), 6, "四带两单可以直接走完")


static func _test_contest_finish(t) -> void:
	# 5900032，独龙用 Q 炸夺权，顺子需要领出，对 2 和小王可跟出。
	var state := Simulator.deal_mode(5900032, "six3")
	state.turnSeat = 0
	state.hands[0] = t.cards([[3,4],[4,4],[5,4],[9,2],[15,3]])
	state.hands[3] = t.cards([[5,1],[6,1],[7,1],[8,1],[9,1],[12,4],[15,2],[16,1]])
	for move in Simulator.legal_moves(state, 0):
		if move.combo.mainRank == 15 and move.cards.size() == 5 and move.cards.has(state.hands[0][12]):
			Simulator.apply_move(state, 0, move)
			break
	Simulator.apply_pass(state, 1)
	Simulator.apply_pass(state, 2)
	var obs := Simulator.observe(state, 3)
	for search in [false, true]:
		var fourth := Agent.make_advanced_policy("fourth", Agent.get_policy("six3"), search)
		var action: Dictionary = fourth.choose_action(obs, state.rng)
		t.eq(action.get("move", {}).get("cards", []), state.hands[3].slice(5, 9), "普通牌只需一次领出，用整炸冲刺")
		var loose := Evaluate.counts_from_cards(t.cards([[3,1],[7,1],[15,2]]))
		t.eq(fourth._can_close_after_bomb(loose), false, "没有备用炸时，两个小单需要额外牌权")


static func _test_bomb_finish(t) -> void:
	# 6400330，农民再走一人即胜，地主需要拦截顺子。
	var state := Simulator.deal_mode(6400330, "six3")
	state.turnSeat = 0
	state.hands[0] = t.cards([[5,2],[8,1],[9,1],[10,1],[11,1],[12,2],[14,4],[15,1]])
	state.hands[5] = t.cards([[7,4],[12,2],[13,2],[16,1],[17,1]])
	for move in Simulator.legal_moves(state, 0):
		if move.combo.type == "straight":
			Simulator.apply_move(state, 0, move)
			break
	for seat in range(1, 5):
		Simulator.apply_pass(state, seat)
	var obs := Simulator.observe(state, 5)
	obs.farmerFinishedCount = obs.farmerWinNeed - 1
	for search in [false, true]:
		var fourth := Agent.make_advanced_policy("fourth", Agent.get_policy("six3"), search)
		var action: Dictionary = fourth.choose_action(obs, state.rng)
		t.eq(action.get("move", {}).get("combo", {}).get("key"), "king:2:1", "地主用王炸抢权，留四带两对")


static func _test_midgame_plan(t) -> void:
	var counts := Evaluate.counts_from_cards(t.cards([[3,3],[5,1],[6,3],[8,1]]))
	t.eq(MidgamePlan.estimate(counts).x, 2, "两组三带各消化一张散单")
	counts = Evaluate.counts_from_cards(t.cards([[3,3],[4,3],[8,1],[10,2]]))
	t.eq(MidgamePlan.estimate(counts).x, 2, "飞机不能混带一单一对")
	counts = Evaluate.counts_from_cards(t.cards([[3,3],[4,3],[8,2],[10,2]]))
	t.eq(MidgamePlan.estimate(counts).x, 1, "飞机带两对一次走完")
	counts = Evaluate.counts_from_cards(t.cards([[10,2],[11,2],[12,4]]))
	t.eq(MidgamePlan.estimate(counts), Vector2i(1, 17), "四带两对一手走完，计入用炸成本")
	# 4600016，裸出三个 K 可以把两对留给四个 Q。
	var state := Simulator.deal_mode(1, "six3")
	var seat: int = state.landlordSeats[0]
	state.turnSeat = seat
	state.hands[seat] = t.cards([[10,2],[11,2],[12,4],[13,3]])
	var obs := Simulator.observe(state, seat)
	var candidate := PlanCandidate.new(Agent.get_policy("six3"))
	var action := candidate.choose_action(obs, state.rng)
	t.eq(action.move.cards.map(func(card): return card.rank), [13,13,13], "留四带两对收尾")


static func _test_ordinary_reply(t) -> void:
	# 4800051 首手，飞机带 3、5，留下 66 和 TT。
	var state := Simulator.deal_mode(4800051, "six3")
	var obs := Simulator.observe(state, state.turnSeat)
	for search in [false, true]:
		var fourth := Agent.make_advanced_policy("fourth", Agent.get_policy("six3"), search)
		var action: Dictionary = fourth.choose_action(obs, state.rng)
		var ranks: Array = action.move.cards.map(func(card): return card.rank)
		ranks.sort()
		t.eq(ranks, [3,5,7,7,7,8,8,8], "第四版地主飞机保留两对")

	var cards: Array = t.cards([[3,3],[4,3],[8,2],[9,2]])
	var plane: Dictionary = Combo.list_combos(cards).filter(func(c): return c.type == "plane" and c.attachType == "pair")[0]
	var counts := Evaluate.counts_from_cards(t.cards([[5,3],[6,3],[8,2],[9,1],[10,1]]))
	t.eq(LeadReply._ordinary(counts, 10, plane), false, "大飞机只有一对，不能接飞机带两对")
	counts = Evaluate.counts_from_cards(t.cards([[5,3],[6,3],[8,2],[9,2]]))
	t.eq(LeadReply._ordinary(counts, 10, plane), true, "大飞机带齐两对可接牌")
	var straight: Dictionary = Combo.list_combos(t.cards([[10,1],[11,1],[12,1],[13,1],[14,1]]))[0]
	counts = Evaluate.counts_from_cards(t.cards([[11,1],[12,1],[13,1],[14,1],[15,4]]))
	t.eq(LeadReply._ordinary(counts, 8, straight), false, "同型接牌不计炸弹，顺子不能接到 2")


static func _test_landlord_high_cards(t) -> void:
	# 7300035 第 19 手，地主可以用三张 9 带小单，保留三张 2。
	var state := Simulator.deal_mode(7300035, "six3")
	state.turnSeat = 4
	state.hands[4] = t.cards([[5,4],[6,2],[7,1],[8,1],[9,3],[10,2],[11,4],[15,3],[16,1]])
	var obs := Simulator.observe(state, 4)
	var base := Agent.get_policy("six3")
	for search in [false, true]:
		var fourth := Agent.make_advanced_policy("fourth", base, search)
		var action: Dictionary = fourth.choose_action(obs, state.rng)
		t.eq(action.move.combo.mainRank, 9, "地主优先领出三张 9")
		t.eq(fourth._base, base, "地主决策后恢复共享策略")
		t.eq(base.weights.landlord.highUsed, 1.5, "共享的地主评分权重保持独立")
		t.eq(fourth._landlord_base.weights.farmer.highUsed, 1.5, "推演农民按原权重评分")


static func _test_partner_cover(t) -> void:
	var state := Simulator.deal_mode(6900730, "six3")
	state.turnSeat = 0
	state.hands[0] = t.cards([[7,1],[8,2],[9,2],[10,2]])
	state.hands[4] = t.cards([[3,3],[4,3],[5,1],[15,2]])
	for move in Simulator.legal_moves(state, 0):
		if move.combo.mainRank == 7 and move.cards.size() == 1:
			Simulator.apply_move(state, 0, move)
			break
	for seat in range(1, 4):
		Simulator.apply_pass(state, seat)
	var obs := Simulator.observe(state, 4)
	for search in [false, true]:
		var fourth := Agent.make_advanced_policy("fourth", Agent.get_policy("six3"), search)
		t.eq(fourth.choose_action(obs).action, "pass", "下一位是地主，保留对 2")
		fourth.partner_cover = false
		t.eq(fourth.choose_action(obs).action, "play", "关闭让牌时拆对 2 接单张")


static func _test_rollout_move_cache(t) -> void:
	var state := Simulator.deal_mode(1, "six3")
	state.hands[0] = t.cards([[4,1],[6,1]])
	state.moveCache = {}
	state.rngSeed = 1
	var leads := Simulator.legal_moves(state, 0)
	t.eq(leads.size(), 2, "领出时枚举两张单牌")
	var branch := Pimc.clone_world(state)
	branch.lastPlaySeat = 1
	branch.currentCombo = Combo.list_combos(t.cards([[5,1]]))[0]
	var replies := Simulator.legal_moves(branch, 0)
	t.eq(replies.size(), 1, "复用手牌时按分支桌面过滤")
	t.eq(replies[0].combo.mainRank, 6, "只能用 6 接 5")
	t.eq(branch.moveCache.size(), 1, "候选分支共用同一手牌的枚举")
	branch.hands[0] = t.cards([[3,1],[4,1]])
	t.eq(Simulator.legal_moves(branch, 0).size(), 0, "手牌变化后重新枚举")
	t.eq(Simulator.legal_moves(state, 0).size(), 2, "跟牌过滤不影响原分支领出")


static func run(t) -> bool:
	_test_landlord_high_cards(t)
	_test_partner_cover(t)
	_test_rollout_move_cache(t)
	_test_ordinary_reply(t)
	_test_midgame_plan(t)
	_test_fourth_lead(t)
	_test_landlord_low_lead(t)
	_test_contest_finish(t)
	_test_bomb_finish(t)
	var small := Distance.new(t.cards([[3,1],[4,1],[5,1],[6,1],[7,1],[8,2]]))
	t.eq(small.after([]), 2, "顺子加对子只需要两手")
	t.eq(small.after(t.cards([[8,2]])), 1, "出对后完整保留顺子")
	t.eq(small.after([t.card(5)]), 5, "拆顺子会增加收尾手数")
	t.eq(Distance.new(t.cards([[7,9],[12,1]])).after([t.card(12)]), 1, "多副牌支持同点数超过七张")
	var state := Simulator.deal_mode(1, "six3")
	var observer: int = state.farmerSeats[0]
	var obs := Simulator.observe(state, observer)
	t.eq(obs.knownHands.size(), 2, "公开底牌按两名地主的实际选组分开")
	var pool := Pimc.unseen_cards(obs)
	var play_obs := Simulator.observe(state, state.turnSeat)
	var expired = Pimc.evaluate_candidates({ "observation": play_obs, "candidates": play_obs.legalMoves.slice(0, 2),
		"rolloutPolicy": Agent.get_policy("six3"), "deadline": Time.get_ticks_msec() })
	t.eq(expired, null, "推演到期时没有完整样本，保留快速评分")
	for seed_value in 4:
		var world = Pimc.build_world(obs, pool, seed_value, obs.knownHands)
		var ids := {}
		for index in 6:
			for card in world.hands[index]:
				ids[card.id] = index
		t.eq(ids.size(), 162, "六人推演不重复、不漏牌")
		for landlord in obs.knownHands:
			for card in obs.knownHands[landlord]:
				t.eq(ids[card.id], landlord, "推演固定底牌归属")
	state.landlordCardsVisible = false
	t.eq(Simulator.observe(state, observer).knownHands, {}, "隐藏底牌不会进入推演观测")
	var room := Room.new("TACTIC", "classic3")
	room.hostId = "host"
	room.seats[0] = "host"
	room.players["host"] = { "id": "host", "name": "房主", "seat": 0, "isBot": false,
		"connected": true, "score": 100 }
	var invalid := Actions.handle(room, "host", { "action": "addBots", "aiLevel": "invalid" })
	t.eq(invalid["ok"], false, "拒绝未知 AI 等级")
	var added := Actions.handle(room, "host", { "action": "addBots", "aiLevel": "advanced" })
	t.eq(added.get("added"), 2, "战术AI 可补齐空位")
	var first_bot: Dictionary = room.players[room.seats[1]]
	var second_bot: Dictionary = room.players[room.seats[2]]
	t.ok(not str(first_bot.name).strip_edges().is_empty(), "机器人随机昵称非空")
	t.ok(str(first_bot.name) != str(second_bot.name), "同一房间机器人昵称不重复")
	t.eq(first_bot.aiLevel, "advanced", "等级保存在机器人身上")
	t.eq(second_bot.aiLevel, "advanced", "补位机器人保存对应等级")
	var third_room := Room.new("THIRD", "classic3")
	third_room.hostId = "host"
	third_room.seats[0] = "host"
	third_room.players["host"] = room.players["host"].duplicate()
	var third_added := Actions.handle(third_room, "host", { "action": "addBots", "aiLevel": "third" })
	t.eq(third_added.get("added"), 2, "第三版补齐空位")
	t.eq(third_room.players[third_room.seats[1]].aiLevel, "third", "第三版等级持久化")
	var original := Room.new("BASIC", "classic3")
	original.add_simulated_users()
	t.ok(not str(original.players[original.seats[0]].name).is_empty(), "经典 AI 同样使用随机昵称")
	t.eq(original.players[original.seats[0]].name == original.players[original.seats[1]].name, false,
		"经典 AI 同房间昵称不重复")
	t.eq(original.players[original.seats[0]].aiLevel, "classic", "原补位入口仍用经典 AI")

	room = Room.new("TACTIC", "classic3")
	room.add_simulated_users("advanced")
	room.phase = "playing"
	room.turnSeat = 0
	room.set_landlord_seats([1])
	room.landlordEntitlements = [0, 1, 0]
	room.landlordWinNeed = 1
	room.farmerWinNeed = 1
	room.hands = [t.cards([[4,1],[6,1],[9,1],[12,1],[15,1]]), t.cards([[11,1]]), t.cards([[3,3],[8,1]])]
	room.currentCards = [t.card(3)]
	room.playedCards = room.currentCards.duplicate()
	room.currentCombo = Combo.analyze_combo(room.currentCards)
	room.lastPlaySeat = 2
	var block := _plan(room)
	t.eq(block.action, "play", "上家是队友但下家对手报单，主动接管小单")
	t.eq(block.get("combo", {}).get("mainRank"), 15, "压牌时选择手里最有把握的 2")
	room.hands[1] = [t.card(5)]
	t.eq(_plan(room).get("combo", {}).get("mainRank"), 15, "更换未公开的对手牌不改变决策")
	room.openHandSeats[1] = true
	t.eq(_plan(room).get("combo", {}).get("mainRank"), 6, "明牌可见时用足够大的最小单张拦截")
	room.hands[1] = [t.card(3)]
	t.eq(_plan(room).action, "pass", "对手明牌压不住时不抢队友牌权")

	room.set_landlord_seats([2])
	room.landlordEntitlements = [0, 0, 1]
	room.hands[1] = [t.card(9)]
	t.eq(_plan(room).action, "pass", "队友下家可以直接接完，主动让牌")
	room.hands[1] = [t.card(3)]
	room.hands[2] = [t.card(8)]
	t.eq(_plan(room).action, "play", "队友接不住且敌方即将领出时不盲目放行")
	room.hands[0] = [t.card(7)]
	t.eq(_plan(room).action, "play", "能走完时自己直接出完")
	room.hands[0] = t.cards([[4,1],[8,1],[12,1],[15,1]])
	room.hands[1] = [t.card(7)]
	room.hands[2] = t.cards([[8,2],[9,1]])
	room.currentCombo = null
	room.lastPlaySeat = null
	t.eq(_plan(room).combo.mainRank, 4, "主动送出小牌帮下家队友收尾")
	room.set_landlord_seats([1])
	room.hands[0] = t.cards([[4,2],[8,1],[12,1]])
	t.eq(_plan(room).combo.type, "pair", "对手报单优先领出对子")

	room.hands[0] = t.cards([[3,1],[4,1],[5,1],[6,1],[7,1],[9,4],[17,1]])
	var lead := LeadPlanner.new().choose(Agent.build_observation(room, 0))
	t.eq(lead.get("combo", {}).get("type"), "straight", "起手规划保留炸弹和大王，先走完整顺子")
	room.openHandSeats.clear()
	room.landlordGroups = [{ "id": "g", "claimedBy": 1, "cards": room.hands[1].duplicate() }]
	t.eq(Agent.known_hands(room, 0).get(1, []).size(), 1, "仅计入已认领的公开底牌")
	room.roundMode = { "landlordCardsVisible": false }
	t.eq(Agent.known_hands(room, 0), {}, "不可见的底牌不进入战术AI 观测")
	room.roundMode = null
	room.playedCards.append(room.hands[1][0])
	t.eq(Agent.known_hands(room, 0), {}, "已打出的底牌不重复计入公开手牌")

	var multi := Room.new("MULTI", "four2")
	multi.add_simulated_users("advanced")
	multi.phase = "playing"
	multi.turnSeat = 0
	multi.set_landlord_seats([0, 2])
	multi.landlordEntitlements = [1, 0, 1, 0]
	multi.hands = [t.cards([[5,1],[8,1],[11,1],[14,1]]), [], [t.card(9)], t.cards([[4,2],[7,1]])]
	multi.finishedSeats = [1]
	multi.openHandSeats[2] = true
	multi.currentCombo = Combo.analyze_combo([t.card(4)])
	multi.lastPlaySeat = 3
	t.eq(_plan(multi).action, "pass", "多人桌跳过已出完者，给下一位同阵营地主让牌")

	var middle := Simulator.observe(state, observer)
	middle.hand = t.cards([[3,4],[8,4],[15,3]])
	middle.lastPlaySeat = state.landlordSeats[0]
	if Third.Policy.next_active_seat(middle, observer) == middle.lastPlaySeat:
		middle.lastPlaySeat = state.landlordSeats[1]
	var pair_cards: Array = t.cards([[15,2]])
	var twos := {"combo": Combo.analyze_combo(pair_cards), "cards": pair_cards}
	t.ok(Third._prefer_passing_pair(middle, twos), "中盘过对保留三张二")
	middle.players[middle.lastPlaySeat].count = 12
	t.ok(not Third._prefer_passing_pair(middle, twos), "对手只剩十二张时主动跟对")

	var third := Third.new(Agent.get_policy("six3"))
	var deal := Simulator.deal_mode(940455, "six3")
	var seat: int = deal.landlordSeats[0]
	deal.turnSeat = seat
	deal.hands[seat] = t.cards([[3,3],[9,3],[16,2],[17,1]])
	var opening := third.choose_action(Simulator.observe(deal, seat))
	t.ok(opening.move.cards.all(func(card): return card.rank < 16), "保留三王炸，不为无法生成的收尾带王")
	deal.hands[seat] = t.cards([[3,2],[4,2],[7,5],[11,1]])
	opening = third.choose_action(Simulator.observe(deal, seat))
	t.eq(opening.move.cards.size(), 9, "地主两手走完先出五带两对")
	var farmer: int = deal.farmerSeats[0]
	deal.turnSeat = farmer
	deal.hands[farmer] = t.cards([[3,1],[6,1],[8,4],[15,2]])
	opening = third.choose_action(Simulator.observe(deal, farmer))
	t.eq(opening.move.combo.type, "pair", "农民先出对二，保留四张八")
	t.eq(opening.move.combo.mainRank, 15, "农民不拆八炸")
	deal.turnSeat = seat
	deal.hands[seat] = t.cards([[7,4],[15,3],[16,1]])
	opening = third.choose_action(Simulator.observe(deal, seat))
	t.eq(opening.move.combo.mainRank, 15, "三带一和四带都能两手走完时留整炸")
	t.eq(opening.move.cards.size(), 4, "先走三张二带小王")
	return true

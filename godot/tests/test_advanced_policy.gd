extends RefCounted
## 固定局面验证战术，不依赖洗牌顺序或随机胜率。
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


static func run(t) -> bool:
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
	return true

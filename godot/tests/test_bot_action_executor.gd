extends RefCounted
## 机器人动作执行器测试：合法计划写入 Room，过期或非法计划安全拒绝。

const BotActionExecutor = preload("res://scripts/server/bot_action_executor.gd")
const Room = preload("res://scripts/room/room.gd")
const Combo = preload("res://scripts/core/combo.gd")


static func title() -> String:
	return "机器人动作执行器"


static func run(t) -> bool:
	_reject_invalid(t)
	_landlord_phases(t)
	_bidding(t)
	_play_and_pass(t)
	return true


static func _room() -> Room:
	var room := Room.new("BOTEXEC", "classic3")
	room.seats = ["p0", "p1", "p2"]
	room.players = {
		"p0": { "id": "p0", "name": "机器人0", "seat": 0, "connected": true, "isBot": true, "score": 100 },
		"p1": { "id": "p1", "name": "机器人1", "seat": 1, "connected": true, "isBot": true, "score": 100 },
		"p2": { "id": "p2", "name": "机器人2", "seat": 2, "connected": true, "isBot": true, "score": 100 },
	}
	room.hands = [[], [], []]
	room.landlordEntitlements = [1, 0, 0]
	room.landlordSeats = [0]
	room.bids = [null, null, null]
	room.cardsPlayed = [0, 0, 0]
	room.bombsPlayed = [0, 0, 0]
	room.lowCardCounts = [null, null, null]
	return room


static func _reject_invalid(t) -> void:
	var room := _room()
	var player: Dictionary = room.players["p0"]
	t.eq(BotActionExecutor.execute(room, player, null), { "handled": false }, "空计划拒绝执行")
	t.eq(
		BotActionExecutor.execute(room, player, { "action": "unknown", "seat": 0 }),
		{ "handled": false },
		"未知动作拒绝执行"
	)
	t.eq(
		BotActionExecutor.execute(room, player, { "action": "bid", "seat": 1, "score": 1 }),
		{ "handled": false },
		"计划座位与玩家不一致时拒绝执行"
	)
	var wrong_phase := _room()
	wrong_phase.phase = "playing"
	wrong_phase.turnSeat = 1
	t.eq(
		BotActionExecutor.execute(wrong_phase, player, { "action": "pass", "seat": 0 }),
		{ "handled": false },
		"非当前行动座位拒绝执行"
	)


static func _landlord_phases(t) -> void:
	var room := _room()
	var player: Dictionary = room.players["p0"]
	room.phase = "landlordAssignment"
	room.pendingAssignmentSeat = 0
	var result := BotActionExecutor.execute(room, player, {
		"action": "keepLandlordAssignment", "seat": 0,
	})
	t.eq(result, { "handled": true }, "地主指定阶段执行保留名额")
	t.eq(room.phase, "landlordCardSelection", "保留名额后进入选组阶段")

	room = _room()
	player = room.players["p0"]
	room.phase = "landlordCardSelection"
	room.landlordSeats = [0]
	room.landlordGroups = [
		{ "id": "group-1", "cards": [], "claimedBy": null },
		{ "id": "group-2", "cards": [], "claimedBy": null },
	]
	result = BotActionExecutor.execute(room, player, {
		"action": "claimGroup", "seat": 0, "groupId": "group-2",
	})
	t.eq(result, { "handled": true }, "选组阶段执行合法牌组")
	t.eq(room.landlordGroups[1]["claimedBy"], 0, "所选地主牌组写入领取者")
	t.eq(
		BotActionExecutor.execute(room, player, {
			"action": "claimGroup", "seat": 0, "groupId": "group-2",
		}),
		{ "handled": false },
		"已领取地主牌组不能重复执行"
	)

	room = _room()
	player = room.players["p0"]
	room.phase = "landlordCardSelection"
	room.landlordSeats = [0]
	room.landlordEntitlements = [0, 0, 0]
	room.landlordGroups = [{ "id": "group-1", "cards": [], "claimedBy": null }]
	t.eq(
		BotActionExecutor.execute(room, player, {
			"action": "claimGroup", "seat": 0, "groupId": "group-1",
		}),
		{ "handled": false },
		"没有待选名额时拒绝领取地主牌"
	)

	room = _room()
	player = room.players["p0"]
	room.phase = "firstPlayerSelection"
	room.firstPlayerCandidates = [0]
	result = BotActionExecutor.execute(room, player, {
		"action": "firstPlayer", "seat": 0, "firstSeat": 0,
	})
	t.eq(result, { "handled": true }, "先手阶段执行合法选择")
	t.eq(room.phase, "openHand", "选择先手后进入明牌阶段")
	t.eq(room.turnSeat, 0, "选择先手后设置行动座位")


static func _bidding(t) -> void:
	var room := _room()
	var player: Dictionary = room.players["p0"]
	room.phase = "bidding"
	room.bidTurnSeat = 0
	var result := BotActionExecutor.execute(room, player, {
		"action": "bid", "seat": 0, "score": 1,
	})
	t.eq(result, { "handled": true }, "叫分阶段执行合法叫分")
	t.eq(room.bids[0], 1, "叫分写入对应座位")
	t.eq(room.bidTurnSeat, 1, "叫分后轮到下一家")
	t.ok(room.history.any(func(entry: Dictionary) -> bool: return str(entry["text"]).contains("选择了 1 分")),
		"叫分写入历史")

	room = _room()
	player = room.players["p2"]
	room.phase = "bidding"
	room.bidTurnSeat = 2
	room.bids = [1, 0, null]
	room.bottomCards = [t.card(10, "S")]
	room.landlordGroups = [{ "id": "group-1", "cards": [t.card(11, "S")], "claimedBy": null }]
	result = BotActionExecutor.execute(room, player, {
		"action": "bid", "seat": 2, "score": 1,
	})
	t.eq(result, { "handled": true }, "最后一家完成叫分")
	t.ok(room.phase != "bidding", "全员叫完后执行叫分结算")

	room = _room()
	player = room.players["p1"]
	room.phase = "bidding"
	room.bidTurnSeat = 1
	room.bids = [1, null, null]
	t.eq(
		BotActionExecutor.execute(room, player, {
			"action": "bid", "seat": 0, "score": 1,
		}),
		{ "handled": false },
		"非当前叫分座位拒绝执行"
	)


static func _play_and_pass(t) -> void:
	var room := _room()
	var player: Dictionary = room.players["p0"]
	room.phase = "playing"
	room.turnSeat = 0
	room.hands[0] = [t.card(3, "S"), t.card(4, "H")]
	var card = room.hands[0][0]
	var result := BotActionExecutor.execute(room, player, {
		"action": "play", "seat": 0, "cards": [card], "combo": Combo.analyze_combo([card]),
	})
	t.eq(result, { "handled": true }, "出牌阶段执行合法出牌")
	t.eq(room.hands[0].size(), 1, "执行出牌后从手牌移除所选牌")

	room = _room()
	player = room.players["p0"]
	room.phase = "playing"
	room.turnSeat = 0
	room.currentCombo = Combo.create_combo({ "type": "single", "mainRank": 8, "cardCount": 1 })
	room.lastPlaySeat = 1
	room.hands[0] = [t.card(9, "S")]
	room.hands[1] = [t.card(10, "S")]
	room.hands[2] = [t.card(11, "S")]
	result = BotActionExecutor.execute(room, player, { "action": "pass", "seat": 0 })
	t.eq(result, { "handled": true }, "跟牌阶段执行不要")
	t.eq(room.turnSeat, 1, "不要后轮转到下一家")

	room = _room()
	player = room.players["p0"]
	room.phase = "playing"
	room.turnSeat = 0
	t.eq(
		BotActionExecutor.execute(room, player, { "action": "pass", "seat": 0 }),
		{ "handled": false },
		"领出阶段拒绝不要"
	)
	t.eq(
		BotActionExecutor.execute(room, player, {
			"action": "play", "seat": 0, "cards": [], "combo": null,
		}),
		{ "handled": false },
		"空出牌计划拒绝执行"
	)

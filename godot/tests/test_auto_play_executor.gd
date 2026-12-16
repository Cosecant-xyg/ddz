extends RefCounted
## AI 托管执行器测试：合法动作写入 Room，过期或非法预览必须安全拒绝。

const AutoPlayExecutor = preload("res://scripts/server/auto_play_executor.gd")
const Room = preload("res://scripts/room/room.gd")
const Combo = preload("res://scripts/core/combo.gd")


static func title() -> String:
	return "AI 托管执行器"


static func run(t) -> bool:
	_reject_invalid(t)
	_landlord_phases(t)
	_play_and_pass(t)
	return true


static func _room() -> Room:
	var room := Room.new("AUTOEXEC", "classic3")
	room.seats = ["p0", "p1", "p2"]
	room.players = {
		"p0": { "id": "p0", "name": "玩家0", "seat": 0, "connected": true, "isBot": false, "score": 100 },
		"p1": { "id": "p1", "name": "玩家1", "seat": 1, "connected": true, "isBot": false, "score": 100 },
		"p2": { "id": "p2", "name": "玩家2", "seat": 2, "connected": true, "isBot": false, "score": 100 },
	}
	room.hands = [[], [], []]
	room.landlordEntitlements = [1, 0, 0]
	room.landlordSeats = [0]
	room.cardsPlayed = [0, 0, 0]
	room.bombsPlayed = [0, 0, 0]
	room.lowCardCounts = [null, null, null]
	return room


static func _reject_invalid(t) -> void:
	var room := _room()
	t.eq(AutoPlayExecutor.execute(room, null, {0: true}), { "handled": false }, "空预览拒绝执行")
	t.eq(AutoPlayExecutor.execute(room, { "action": "unknown", "seat": 0 }, {0: true}), { "handled": false }, "未知动作拒绝执行")
	t.eq(
		AutoPlayExecutor.execute(room, { "action": "pass", "seat": 0 }, {}),
		{ "handled": false },
		"未托管座位拒绝执行"
	)


static func _landlord_phases(t) -> void:
	var room := _room()
	room.phase = "landlordAssignment"
	room.pendingAssignmentSeat = 0
	var result := AutoPlayExecutor.execute(room, { "action": "keepLandlordAssignment", "seat": 0 }, {0: true})
	t.eq(result, { "handled": true }, "地主指定阶段执行保留名额")
	t.eq(room.phase, "landlordCardSelection", "保留名额后进入选组阶段")

	room = _room()
	room.phase = "landlordCardSelection"
	room.landlordGroups = [
		{ "id": "group-1", "cards": [], "claimedBy": null },
		{ "id": "group-2", "cards": [], "claimedBy": null },
	]
	result = AutoPlayExecutor.execute(room, { "action": "claimGroup", "seat": 0, "groupId": "group-2" }, {0: true})
	t.eq(result, { "handled": true }, "选组阶段执行合法牌组")
	t.eq(room.landlordGroups[1]["claimedBy"], 0, "所选地主牌组写入领取者")
	t.eq(
		AutoPlayExecutor.execute(room, { "action": "claimGroup", "seat": 0, "groupId": "group-2" }, {0: true}),
		{ "handled": false },
		"已领取地主牌组不能重复执行"
	)

	room = _room()
	room.phase = "firstPlayerSelection"
	room.firstPlayerCandidates = [0]
	result = AutoPlayExecutor.execute(room, { "action": "firstPlayer", "seat": 0, "firstSeat": 0 }, {0: true})
	t.eq(result, { "handled": true }, "先手阶段执行合法选择")
	t.eq(room.phase, "openHand", "选择先手后进入明牌阶段")
	t.eq(room.turnSeat, 0, "选择先手后设置行动座位")


static func _play_and_pass(t) -> void:
	var room := _room()
	room.phase = "playing"
	room.turnSeat = 0
	room.hands[0] = [t.card(3, "S"), t.card(4, "H")]
	var card = room.hands[0][0]
	var result := AutoPlayExecutor.execute(room, {
		"action": "play", "seat": 0, "cards": [card], "combo": Combo.analyze_combo([card]),
	}, {0: true})
	t.eq(result, { "handled": true }, "出牌阶段执行合法出牌")
	t.eq(room.hands[0].size(), 1, "执行出牌后从手牌移除所选牌")

	room = _room()
	room.phase = "playing"
	room.turnSeat = 0
	room.currentCombo = Combo.create_combo({ "type": "single", "mainRank": 8, "cardCount": 1 })
	room.lastPlaySeat = 1
	room.hands[0] = [t.card(9, "S")]
	room.hands[1] = [t.card(10, "S")]
	room.hands[2] = [t.card(11, "S")]
	result = AutoPlayExecutor.execute(room, { "action": "pass", "seat": 0 }, {0: true})
	t.eq(result, { "handled": true }, "跟牌阶段执行不要")
	t.eq(room.turnSeat, 1, "不要后轮转到下一家")

	room = _room()
	room.phase = "playing"
	room.turnSeat = 1
	result = AutoPlayExecutor.execute(room, { "action": "play", "seat": 0, "cards": [] }, {0: true})
	t.eq(result, { "handled": false }, "非当前行动座位拒绝出牌")

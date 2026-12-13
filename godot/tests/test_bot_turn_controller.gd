extends RefCounted
## 机器人回合控制器测试：排程与单步执行的编排边界。

const BotTurnController = preload("res://scripts/server/bot_turn_controller.gd")
const Room = preload("res://scripts/room/room.gd")
const Combo = preload("res://scripts/core/combo.gd")


static func title() -> String:
	return "机器人回合控制器"


static func run(t) -> bool:
	_schedule(t)
	_execute(t)
	_proxy(t)
	return true


static func _room() -> Room:
	var room := Room.new("BOTCTRL", "classic3")
	room.seats = ["p0", "p1", "p2"]
	room.players = {
		"p0": { "id": "p0", "name": "机器人0", "seat": 0, "connected": true, "isBot": true, "score": 100 },
		"p1": { "id": "p1", "name": "真人1", "seat": 1, "connected": true, "isBot": false, "score": 100 },
		"p2": { "id": "p2", "name": "机器人2", "seat": 2, "connected": true, "isBot": true, "score": 100 },
	}
	room.hands = [[], [], []]
	room.landlordEntitlements = [0, 0, 0]
	room.bids = [null, null, null]
	return room


static func _schedule(t) -> void:
	var room := _room()
	room.phase = "bidding"
	room.bidTurnSeat = 0
	t.eq(
		BotTurnController.schedule_deadline(room, { "botAt": 0 }, 1000, 1500),
		2500,
		"当前机器人回合按完整间隔排程"
	)
	t.eq(
		BotTurnController.schedule_deadline(room, { "botAt": 2000 }, 1000, 1500),
		0,
		"已有机器人截止时间时不重复排程"
	)
	room.bidTurnSeat = 1
	t.eq(
		BotTurnController.schedule_deadline(room, { "botAt": 0 }, 1000, 1500),
		0,
		"真人行动回合不为机器人排程"
	)
	room.phase = "waiting"
	room.bidTurnSeat = 0
	t.eq(
		BotTurnController.schedule_deadline(room, { "botAt": 0 }, 1000, 1500),
		0,
		"非机器人阶段不排程"
	)


static func _execute(t) -> void:
	var room := _room()
	room.phase = "bidding"
	room.bidTurnSeat = 0
	var result := BotTurnController.execute_step(room)
	t.eq(result, { "handled": true, "seat": 0 }, "执行当前机器人的叫分动作")
	t.eq(room.bids[0], 1, "控制器执行后动作写入 Room")

	room = _room()
	room.phase = "playing"
	room.turnSeat = 1
	t.eq(
		BotTurnController.execute_step(room),
		{ "handled": false, "seat": -1 },
		"没有机器人行动者时安全返回未处理"
	)


static func _proxy(t) -> void:
	var room := _room()
	room.phase = "bidding"
	room.bidTurnSeat = 0
	var player: Variant = BotTurnController.current_player(room)
	t.ok(player != null, "控制器代理当前机器人行动者")
	if player != null:
		t.eq(int(player["seat"]), 0, "行动者座位正确")

	room.phase = "playing"
	room.turnSeat = 0
	room.hands[0] = [t.card(3, "S"), t.card(4, "H")]
	var card: Variant = BotTurnController.choose_card(room, 0)
	t.ok(card != null, "控制器代理兜底选牌")
	if card != null:
		t.eq(int(card.rank), 3, "兜底选牌返回最小单张")

	room.currentCombo = Combo.create_combo({ "type": "single", "mainRank": 4, "cardCount": 1 })
	room.hands[0] = [t.card(5, "C"), t.card(6, "D")]
	card = BotTurnController.choose_card(room, 0)
	t.ok(card != null, "跟单张时代理可选择更大牌")
	if card != null:
		t.eq(int(card.rank), 5, "跟单张返回最小可压牌")
extends RefCounted
## 服务端 tick 控制器测试：真实超时、机器人逐手广播、托管与自动重开顺序。

const Room = preload("res://scripts/room/room.gd")
const Combo = preload("res://scripts/core/combo.gd")
const ServerTickScheduler = preload("res://scripts/server/server_tick_scheduler.gd")
const ServerTickController = preload("res://scripts/server/server_tick_controller.gd")


static func title() -> String:
	return "服务端 tick 控制器"


static func run(t) -> bool:
	_turn_timeout(t)
	_bot_broadcasts_each_step(t)
	_auto_restart(t)
	return true


static func _room(code: String, all_bots: bool = false) -> Room:
	var room := Room.new(code, "classic3")
	room.seats = ["p0", "p1", "p2"]
	room.players = {
		"p0": { "id": "p0", "name": "玩家0", "seat": 0, "connected": true, "isBot": all_bots, "score": 100 },
		"p1": { "id": "p1", "name": "玩家1", "seat": 1, "connected": true, "isBot": all_bots, "score": 100 },
		"p2": { "id": "p2", "name": "玩家2", "seat": 2, "connected": true, "isBot": all_bots, "score": 100 },
	}
	room.hostId = "p0"
	room.hands = [[], [], []]
	room.landlordEntitlements = [1, 0, 0]
	room.landlordSeats = [0]
	room.bids = [null, null, null]
	room.cardsPlayed = [0, 0, 0]
	room.bombsPlayed = [0, 0, 0]
	room.lowCardCounts = [null, null, null]
	room.passCount = 0
	return room


static func _turn_timeout(t) -> void:
	var rooms := {}
	var scheduler := ServerTickScheduler.new()
	scheduler.measurement_now_ms = 1000
	var room := _room("TICKTIME")
	room.phase = "playing"
	room.turnSeat = 0
	room.currentCombo = Combo.create_combo({ "type": "single", "mainRank": 3, "cardCount": 1 })
	room.currentCards = [t.card(3, "S")]
	room.lastPlaySeat = 1
	room.hands[0] = [t.card(4, "S")]
	room.hands[1] = [t.card(6, "S")]
	room.hands[2] = [t.card(7, "S")]
	rooms[room.code] = room
	scheduler.sync_turn_timer(room)
	var broadcasts: Array = []
	var stats := ServerTickController.run(
		rooms, scheduler, 31001, func(target, _now = -1): broadcasts.append(target),
	)
	t.eq(stats["turnTimeouts"], 1, "统计到一次真人超时")
	t.eq(broadcasts.size(), 1, "超时动作广播一次")
	t.eq(room.turnSeat, 1, "跟牌超时自动不要并轮转")


static func _bot_broadcasts_each_step(t) -> void:
	var rooms := {}
	var scheduler := ServerTickScheduler.new()
	scheduler.measurement_now_ms = 1000
	var room := _room("TICKBOT", true)
	room.phase = "bidding"
	room.bidTurnSeat = 0
	rooms[room.code] = room
	scheduler.schedule_bot_turn(room)
	var broadcasts: Array = []
	var stats := ServerTickController.run(
		rooms, scheduler, 2500, func(target, _now = -1): broadcasts.append(target),
	)
	t.eq(stats["botSteps"], 1, "单次 tick 只执行一手机器人动作")
	t.eq(broadcasts.size(), 1, "机器人每手动作广播一次")
	t.eq(room.bids[0], 1, "机器人动作写入房间")
	t.eq(int(scheduler.runtime(room)["botAt"]), 4000, "下一步按完整 1.5 秒重新排程")


static func _auto_restart(t) -> void:
	var rooms := {}
	var scheduler := ServerTickScheduler.new()
	scheduler.measurement_now_ms = 1000
	var room := _room("TICKRST")
	room.phase = "ended"
	room.keepAutoPlaySeats = {0: true}
	rooms[room.code] = room
	scheduler.schedule_auto_restart(room)
	var broadcasts: Array = []
	var stats := ServerTickController.run(
		rooms, scheduler, 6001, func(target, _now = -1): broadcasts.append(target),
	)
	t.eq(stats["autoRestarts"], 1, "统计到一次自动重开")
	t.eq(broadcasts.size(), 1, "自动重开广播一次")
	t.ok(room.phase != "ended", "自动重开进入新局")
	t.eq(room.round, 1, "自动重开局数递增")
	t.eq(room.autoRestartAt, 0, "自动重开状态已清理")

	var pure_ai_rooms := {}
	var pure_ai_scheduler := ServerTickScheduler.new()
	pure_ai_scheduler.measurement_now_ms = 1000
	var pure_ai_room := _room("TICKPURE", true)
	pure_ai_room.aiOnlyMode = true
	pure_ai_room.phase = "ended"
	pure_ai_rooms[pure_ai_room.code] = pure_ai_room
	t.eq(pure_ai_scheduler.schedule_auto_restart(pure_ai_room), true, "纯 AI 观战结束后自动排程")
	var pure_ai_broadcasts: Array = []
	var pure_ai_stats := ServerTickController.run(
		pure_ai_rooms, pure_ai_scheduler, 6001, func(target, _now = -1): pure_ai_broadcasts.append(target),
	)
	t.eq(pure_ai_stats["autoRestarts"], 1, "纯 AI 观战到点执行自动重开")
	t.eq(pure_ai_room.round, 1, "纯 AI 观战自动重开局数递增")

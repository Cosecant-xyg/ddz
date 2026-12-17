extends RefCounted
## 服务端 tick 调度器测试：runtime、截止时间与到期快照。

const Room = preload("res://scripts/room/room.gd")
const ServerTickScheduler = preload("res://scripts/server/server_tick_scheduler.gd")


static func title() -> String:
	return "服务端 tick 调度器"


static func run(t) -> bool:
	_runtime_lifecycle(t)
	_schedule_tasks(t)
	_turn_timer(t)
	_phase_timer(t)
	_due_tasks(t)
	return true


static func _room() -> Room:
	var room := Room.new("TICKS", "classic3")
	room.seats = ["p0", "p1", "p2"]
	room.players = {
		"p0": { "id": "p0", "name": "机器人", "seat": 0, "connected": true, "isBot": true },
		"p1": { "id": "p1", "name": "真人", "seat": 1, "connected": true, "isBot": false },
		"p2": { "id": "p2", "name": "机器人2", "seat": 2, "connected": true, "isBot": true },
	}
	room.hostId = "p1"
	room.hands = [[], [], []]
	room.landlordEntitlements = [0, 0, 0]
	room.cardsPlayed = [0, 0, 0]
	room.bombsPlayed = [0, 0, 0]
	room.lowCardCounts = [null, null, null]
	return room


static func _runtime_lifecycle(t) -> void:
	var scheduler := ServerTickScheduler.new()
	var room := _room()
	var first := scheduler.runtime(room)
	t.eq(first, {
		"botAt": 0,
		"autoPlayAt": 0,
		"autoRestartAt": 0,
		"turnAt": 0,
		"turnSeat": -1,
		"phaseAt": 0,
		"phaseKey": "",
	}, "首次访问创建完整 runtime")
	t.ok(first == scheduler.ensure_runtime(room.code), "同一房间复用 runtime")
	scheduler.erase_room(room.code)
	t.eq(scheduler.timers.has(room.code), false, "删除房间时清理 runtime")


static func _schedule_tasks(t) -> void:
	var scheduler := ServerTickScheduler.new()
	scheduler.measurement_now_ms = 1000
	var room := _room()
	room.phase = "bidding"
	room.bidTurnSeat = 0
	t.eq(scheduler.schedule_bot_turn(room), true, "机器人回合写入排程")
	t.eq(int(scheduler.runtime(room)["botAt"]), 2500, "机器人使用 1.5 秒间隔")
	t.eq(scheduler.schedule_bot_turn(room), false, "已有机器人排程时不重复写入")

	room.phase = "ended"
	room.keepAutoPlaySeats = { 1: true }
	t.eq(scheduler.schedule_auto_restart(room), true, "满足条件时写入自动重开")
	t.eq(int(scheduler.runtime(room)["autoRestartAt"]), 6000, "自动重开使用 5 秒延迟")
	t.eq(room.autoRestartAt, 6000, "Room 保留供客户端展示的重开时间")


static func _turn_timer(t) -> void:
	var scheduler := ServerTickScheduler.new()
	scheduler.measurement_now_ms = 1000
	var room := _room()
	room.phase = "playing"
	room.turnSeat = 1
	scheduler.sync_turn_timer(room)
	t.eq(room.turnDeadline, 31000, "真人回合建立 30 秒截止时间")
	t.eq(int(scheduler.runtime(room)["turnAt"]), 31000, "runtime 保存真人回合截止时间")
	scheduler.measurement_now_ms = 5000
	scheduler.sync_turn_timer(room)
	t.eq(room.turnDeadline, 31000, "同一回合同步不会续时")
	t.eq(scheduler.is_turn_timeout_due(room, 31000), true, "到点标记回合超时")
	t.eq(scheduler.is_turn_timeout_due(room, 30999), false, "未到点不触发超时")
	scheduler.clear_turn_timer(room)
	t.eq(room.turnDeadline, 0, "清理回合任务同时清除 Room 截止时间")
	t.eq(int(scheduler.runtime(room)["turnSeat"]), -1, "清理回合任务复位 runtime 座位")


static func _phase_timer(t) -> void:
	var scheduler := ServerTickScheduler.new()
	scheduler.measurement_now_ms = 1000
	var room := _room()
	room.phase = "landlordCardSelection"
	scheduler.sync_phase_timer(room)
	t.eq(room.phaseDeadline, 21000, "地主选牌建立 20 秒截止时间")
	scheduler.measurement_now_ms = 5000
	scheduler.sync_phase_timer(room)
	t.eq(room.phaseDeadline, 21000, "同一阶段再次同步不续时")
	t.eq(scheduler.is_phase_timeout_due(room, 21000), true, "地主选牌到期标记超时")
	t.eq(scheduler.is_phase_timeout_due(room, 20999), false, "地主选牌未到点不触发")
	room.phase = "postLandlordDecision"
	scheduler.sync_phase_timer(room)
	t.eq(room.phaseDeadline, 10000, "加倍/明牌询问建立 5 秒截止时间")
	scheduler.clear_phase_timer(room)
	t.eq(room.phaseDeadline, 0, "清理阶段任务同时清除 Room 截止时间")
	t.eq(int(scheduler.runtime(room)["phaseAt"]), 0, "清理阶段任务复位 runtime 截止时间")
	t.eq(str(scheduler.runtime(room)["phaseKey"]), "", "清理阶段任务复位 phaseKey")


static func _due_tasks(t) -> void:
	var scheduler := ServerTickScheduler.new()
	var room := _room()
	scheduler.ensure_runtime(room.code).merge({
		"turnAt": 100,
		"botAt": 101,
		"autoPlayAt": 102,
		"autoRestartAt": 103,
		"phaseAt": 99,
	}, true)
	var due := scheduler.due_tasks(room, 103)
	t.eq(due["turnTimeout"], true, "到期快照包含回合超时")
	t.eq(due["bot"], true, "到期快照包含机器人")
	t.eq(due["autoPlay"], true, "到期快照包含托管")
	t.eq(due["autoRestart"], true, "到期快照包含自动重开")
	t.eq(due["phaseTimeout"], true, "到期快照包含阶段限时")
	t.eq(due["maxBotSteps"], 500, "单 tick 机器人步数上限保持 500")
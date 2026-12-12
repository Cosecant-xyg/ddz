extends RefCounted
## 服务端计时规划器测试：截止时间、超时判定与 tick 到期顺序。

const TurnTimerPlanner = preload("res://scripts/server/turn_timer_planner.gd")
const Room = preload("res://scripts/room/room.gd")


static func title() -> String:
	return "服务端计时规划器"


static func run(t) -> bool:
	_bot_schedule(t)
	_sync_turn_timer(t)
	_due_tasks(t)
	return true


static func _room() -> Room:
	var room := Room.new("TIMER", "classic3")
	room.seats = ["p0", "p1", "p2"]
	room.players = {
		"p0": { "id": "p0", "name": "玩家0", "seat": 0, "isBot": false },
		"p1": { "id": "p1", "name": "玩家1", "seat": 1, "isBot": true },
		"p2": { "id": "p2", "name": "玩家2", "seat": 2, "isBot": false },
	}
	return room


static func _bot_schedule(t) -> void:
	var room := _room()
	room.phase = "playing"
	t.eq(
		TurnTimerPlanner.should_schedule_bot(room, { "botAt": 0 }, true),
		true,
		"有机器人行动者且未安排时允许排程"
	)
	t.eq(
		TurnTimerPlanner.should_schedule_bot(room, { "botAt": 100 }, true),
		false,
		"已有机器人截止时间时不重复排程"
	)
	t.eq(
		TurnTimerPlanner.should_schedule_bot(room, { "botAt": 0 }, false),
		false,
		"没有机器人行动者时不排程"
	)
	room.phase = "waiting"
	t.eq(
		TurnTimerPlanner.should_schedule_bot(room, { "botAt": 0 }, true),
		false,
		"非机器人阶段不排程"
	)
	t.eq(TurnTimerPlanner.bot_deadline(1000, 1500), 2500, "机器人截止时间等于当前时间加间隔")
	t.eq(TurnTimerPlanner.bot_deadline(1000, -1), 1000, "非法负延迟不会倒拨时间")


static func _sync_turn_timer(t) -> void:
	var room := _room()
	room.phase = "playing"
	room.turnSeat = 0
	var first := TurnTimerPlanner.sync_turn_timer(room, { "turnAt": 0, "turnSeat": -1 }, false, 1000, 30000)
	t.eq(first, { "turnAt": 31000, "turnSeat": 0, "turnDeadline": 31000 }, "真人行动建立完整截止时间")
	var renewed := TurnTimerPlanner.sync_turn_timer(room, { "turnAt": 31000, "turnSeat": 0 }, false, 1200, 30000)
	t.eq(renewed["turnAt"], 31000, "同一座位后续同步不会续时")
	var changed := TurnTimerPlanner.sync_turn_timer(room, { "turnAt": 31000, "turnSeat": 0 }, false, 1200, 30000)
	t.eq(changed["turnAt"], 31000, "相同座位保持截止时间")
	room.turnSeat = 1
	var bot := TurnTimerPlanner.sync_turn_timer(room, { "turnAt": 31000, "turnSeat": 0 }, true, 1200, 30000)
	t.eq(bot, { "turnAt": 0, "turnSeat": -1, "turnDeadline": 0 }, "机器人回合不建立真人超时")
	room.turnSeat = null
	var idle := TurnTimerPlanner.sync_turn_timer(room, { "turnAt": 31000, "turnSeat": 1 }, false, 1200, 30000)
	t.eq(idle, { "turnAt": 0, "turnSeat": -1, "turnDeadline": 0 }, "无行动座位时清除回合计时")
	room.phase = "bidding"
	room.turnSeat = 0
	var other_phase := TurnTimerPlanner.sync_turn_timer(room, { "turnAt": 31000, "turnSeat": 0 }, false, 1200, 30000)
	t.eq(other_phase, { "turnAt": 0, "turnSeat": -1, "turnDeadline": 0 }, "非出牌阶段清除回合计时")


static func _due_tasks(t) -> void:
	var room := _room()
	room.phase = "playing"
	room.turnSeat = 0
	var runtime := { "turnAt": 100, "turnSeat": 0, "botAt": 101, "autoPlayAt": 102, "autoRestartAt": 103 }
	t.eq(TurnTimerPlanner.should_handle_turn_timeout(room, runtime, 100), true, "到点应处理真人超时")
	t.eq(TurnTimerPlanner.should_handle_turn_timeout(room, runtime, 99), false, "未到点不处理真人超时")
	var due := TurnTimerPlanner.due_tasks(runtime, 103)
	t.eq(due["turnTimeout"], true, "到期快照包含回合超时")
	t.eq(due["bot"], true, "到期快照包含机器人任务")
	t.eq(due["autoPlay"], true, "到期快照包含托管任务")
	t.eq(due["autoRestart"], true, "到期快照包含自动重开任务")
	t.eq(due["maxBotSteps"], 500, "机器人单 tick 上限保持 500")
	var early := TurnTimerPlanner.due_tasks(runtime, 100)
	t.eq(early["turnTimeout"], true, "整点触发回合超时")
	t.eq(early["bot"], false, "未到期机器人任务不触发")
	t.eq(early["autoPlay"], false, "未到期托管任务不触发")
	t.eq(early["autoRestart"], false, "未到期自动重开任务不触发")

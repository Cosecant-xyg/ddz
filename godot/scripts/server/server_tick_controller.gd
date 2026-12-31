extends RefCounted
## 服务端 tick 编排：按固定顺序执行超时、机器人、托管预览与自动重开。
##
## 本模块不持有服务器状态，也不依赖 GameServer 门面、ENet 或 UI。Broadcast 通过显式
## Callable 注入，确保每个真实动作后仍由应用门面统一刷新状态。

const Room = preload("res://scripts/room/room.gd")
const BotTurnController = preload("res://scripts/server/bot_turn_controller.gd")
const TurnTimeoutController = preload("res://scripts/server/turn_timeout_controller.gd")
const AutoPlayController = preload("res://scripts/server/auto_play_controller.gd")
const AutoPlayExecutor = preload("res://scripts/server/auto_play_executor.gd")
const LandlordSelectionTimeout = preload("res://scripts/server/landlord_selection_timeout.gd")
const SpectatorController = preload("res://scripts/server/spectator_controller.gd")


## 执行一次全局 tick。返回轻量统计，便于测试和诊断，不承载公开协议字段。
static func run(rooms: Dictionary, scheduler, base_now: int, broadcast: Callable) -> Dictionary:
	var current: int = scheduler.resolve_now(base_now)
	var stats := {
		"rooms": 0,
		"phaseTimeouts": 0,
		"turnTimeouts": 0,
		"botSteps": 0,
		"autoPlays": 0,
		"autoRestarts": 0,
		"spectatorEvents": [],
	}
	var codes: Array = rooms.keys()
	for code in codes:
		if not rooms.has(code):
			continue
		var room: Room = rooms[code]
		stats["rooms"] += 1
		var spectator_events: Array = SpectatorController.maintenance(room, current)
		for event in spectator_events:
			if typeof(event) == TYPE_DICTIONARY:
				event["roomCode"] = str(code)
				stats["spectatorEvents"].append(event)
		var runtime: Dictionary = scheduler.sync_turn_timer(room, current)
		var due: Dictionary = scheduler.due_tasks(room, current)
		if bool(due["phaseTimeout"]):
			if _handle_phase_timeout(room, current, scheduler, broadcast):
				stats["phaseTimeouts"] += 1
			scheduler.sync_turn_timer(room, current)
			scheduler.schedule_bot_turn(room, current)
			continue
		if bool(due["turnTimeout"]):
			if _handle_turn_timeout(room, current, scheduler, broadcast):
				stats["turnTimeouts"] += 1

		var guard := 0
		while bool(due["bot"]) and int(runtime["botAt"]) > 0 and int(runtime["botAt"]) <= current \
				and guard < int(due["maxBotSteps"]):
			var job = runtime.get("botJob")
			scheduler.clear_bot_timer(room)
			guard += 1
			stats["botSteps"] += 1
			BotTurnController.execute_step(room, job)
			# 每一手机器人动作都立即广播，确保客户端能看清出牌过程。
			broadcast.call(room)
			scheduler.schedule_bot_turn(room, current)

		if bool(due["autoPlay"]):
			scheduler.clear_auto_play_timer(room)
			stats["autoPlays"] += 1
			var handled := _run_auto_play(room, scheduler, broadcast)
			# 托管动作可能把回合交给机器人；同一 tick 内补排，避免停摆。
			if handled:
				scheduler.schedule_bot_turn(room, current)

		if bool(due["autoRestart"]):
			scheduler.clear_auto_restart_timer(room)
			stats["autoRestarts"] += 1
			_run_auto_restart(room, scheduler, broadcast)
	return stats


## 处理阶段限时：地主选牌 20 秒随机补齐；加倍/明牌询问 5 秒默认不翻倍、不明牌。
static func _handle_phase_timeout(room: Room, now: int, scheduler, broadcast: Callable) -> bool:
	if room.phase == "landlordCardSelection":
		scheduler.clear_phase_timer(room)
		LandlordSelectionTimeout.assign_remaining(room)
		broadcast.call(room, now)
		return true
	if room.phase == "postLandlordDecision":
		scheduler.clear_phase_timer(room)
		room.finish_post_landlord_decision(true)
		broadcast.call(room, now)
		return true
	scheduler.clear_phase_timer(room)
	return false


## 处理真人出牌超时。返回是否真正执行了超时动作。
static func _handle_turn_timeout(room: Room, now: int, scheduler, broadcast: Callable) -> bool:
	if room.phase != "playing" or room.turnSeat == null:
		scheduler.sync_turn_timer(room, now)
		return false
	var seat := int(room.turnSeat)
	if not scheduler.is_turn_timeout_due(room, now):
		return false
	var player: Variant = _seat_player(room, seat)
	if player == null:
		scheduler.clear_turn_timer(room)
		return false
	# 先清旧截止时间；动作完成后再为下一位建立完整 30 秒。
	scheduler.clear_turn_timer(room)
	var result := TurnTimeoutController.execute(room, player)
	if not bool(result.get("handled", false)):
		scheduler.sync_turn_timer(room, now)
		broadcast.call(room, now)
		return false
	broadcast.call(room, now)
	return true


## 执行已到期的托管预览。返回是否执行了实际动作。
static func _run_auto_play(room: Room, scheduler, broadcast: Callable) -> bool:
	var preview = room.autoPlayPreview
	room.autoPlayPreview = null
	if preview == null or not Room.AUTO_PLAY_PHASES.has(room.phase):
		broadcast.call(room)
		return false
	var result := AutoPlayExecutor.execute(room, preview, room.autoPlaySeats)
	broadcast.call(room)
	if bool(result.get("handled", false)):
		scheduler.schedule_bot_turn(room)
		return true
	return false


## 执行到期自动重开。资格在调用前由 scheduler 的 due 判断，这里再做防御校验。
static func _run_auto_restart(room: Room, scheduler, broadcast: Callable) -> bool:
	scheduler.clear_auto_restart_timer(room)
	AutoPlayController.clear_auto_restart_state(room)
	if not AutoPlayController.can_auto_restart(room):
		return false
	room.make_round()
	room.push_history("保持 AI 托管：自动开始下一局")
	broadcast.call(room)
	scheduler.schedule_bot_turn(room)
	return true


static func _seat_player(room: Room, seat: int) -> Variant:
	if seat < 0 or seat >= room.seats.size() or room.seats[seat] == null:
		return null
	return room.players.get(room.seats[seat])

extends RefCounted
## 服务端运行时计时与任务调度。
##
## 本模块持有每房间的 runtime、测试时钟和任务截止时间，但不执行机器人、
## 托管动作或广播。ServerTickController 从到期快照中取出任务并负责真正的业务执行。

const AdvancedBotJob = preload("res://scripts/server/advanced_bot_job.gd")
const Room = preload("res://scripts/room/room.gd")
const BotTurnController = preload("res://scripts/server/bot_turn_controller.gd")
const AutoPlayController = preload("res://scripts/server/auto_play_controller.gd")
const TurnTimerPlanner = preload("res://scripts/server/turn_timer_planner.gd")

const BOT_ACTION_DELAY_MS := 1500
const AUTO_PLAY_DELAY_MS := 3000
const AUTO_RESTART_DELAY_MS := 5000
const TURN_TIMEOUT_MS := 30000

var timers: Dictionary = {}
var measurement_now_ms := -1
var compute_broker = null


func ensure_runtime(code: String) -> Dictionary:
	if not timers.has(code):
		timers[code] = _new_runtime()
	return timers[code]


func runtime(room: Room) -> Dictionary:
	return ensure_runtime(room.code)


func erase_room(code: String) -> void:
	timers.erase(code)


func resolve_now(base_now: int = -1) -> int:
	if base_now >= 0:
		return base_now
	return Room.now_ms() if measurement_now_ms < 0 else measurement_now_ms


## 同步真人回合计时，并把权威截止时间写回 Room。
func sync_turn_timer(room: Room, now: int = -1) -> Dictionary:
	var runtime_state := runtime(room)
	var current := resolve_now(now)
	sync_phase_timer(room, current)
	var player: Variant = _seat_player(room, int(room.turnSeat)) if room.turnSeat != null else null
	var player_is_bot := player == null or bool(player.get("isBot", false))
	var snapshot := TurnTimerPlanner.sync_turn_timer(
		room, runtime_state, player_is_bot, current, TURN_TIMEOUT_MS,
	)
	runtime_state["turnAt"] = snapshot["turnAt"]
	runtime_state["turnSeat"] = snapshot["turnSeat"]
	room.turnDeadline = snapshot["turnDeadline"]
	return runtime_state


## 同步阶段限时（地主选牌 20 秒 / 加倍明牌询问 5 秒）。
## 同一局同一阶段多次同步不会续时；进入下一阶段时自动建立新的截止时间。
func sync_phase_timer(room: Room, now: int = -1) -> int:
	var runtime_state := runtime(room)
	var current := resolve_now(now)
	var timeout_ms := Room.phase_timeout_ms(room.phase)
	if timeout_ms <= 0:
		runtime_state["phaseAt"] = 0
		runtime_state["phaseKey"] = ""
		room.phaseDeadline = 0
		return 0
	var key := "%d:%s" % [room.round, room.phase]
	if str(runtime_state.get("phaseKey", "")) != key or int(runtime_state.get("phaseAt", 0)) <= 0:
		runtime_state["phaseKey"] = key
		runtime_state["phaseAt"] = current + timeout_ms
	room.phaseDeadline = int(runtime_state["phaseAt"])
	return room.phaseDeadline


func is_phase_timeout_due(room: Room, now: int) -> bool:
	return int(runtime(room).get("phaseAt", 0)) > 0 and int(runtime(room).get("phaseAt", 0)) <= now


func clear_phase_timer(room: Room) -> void:
	var runtime_state := runtime(room)
	runtime_state["phaseAt"] = 0
	runtime_state["phaseKey"] = ""
	room.phaseDeadline = 0


func is_turn_timeout_due(room: Room, now: int) -> bool:
	return TurnTimerPlanner.should_handle_turn_timeout(room, runtime(room), now)


func due_tasks(room: Room, now: int) -> Dictionary:
	return TurnTimerPlanner.due_tasks(runtime(room), now)


## 计算并写入下一手机器人截止时间；返回是否实际排程。
func schedule_bot_turn(room: Room, base_now: int = -1) -> bool:
	var runtime_state := runtime(room)
	var deadline := BotTurnController.schedule_deadline(
		room, runtime_state, resolve_now(base_now), BOT_ACTION_DELAY_MS,
	)
	if deadline <= 0:
		return false
	runtime_state["botAt"] = deadline
	if room.phase == "playing":
		var player = BotTurnController.current_player(room)
		if player != null and player.get("aiLevel") in ["advanced", "third", "fourth"]:
			var job := AdvancedBotJob.new()
			runtime_state["botJob"] = job
			job.start(room, player, compute_broker)
	return true


## 生成托管预览并写入预览截止时间；返回是否实际排程。
func schedule_auto_play(room: Room, base_now: int = -1) -> bool:
	var runtime_state := runtime(room)
	if int(runtime_state["autoPlayAt"]) > 0 or room.autoPlayPreview != null:
		return false
	if not Room.AUTO_PLAY_PHASES.has(room.phase):
		return false
	var preview: Variant = AutoPlayController.plan_preview(
		room, resolve_now(base_now), AUTO_PLAY_DELAY_MS,
	)
	if preview == null:
		return false
	room.autoPlayPreview = preview
	runtime_state["autoPlayAt"] = preview["deadline"]
	return true


## 计算并写入自动重开截止时间；返回是否实际排程。
func schedule_auto_restart(room: Room, base_now: int = -1) -> bool:
	var deadline := AutoPlayController.auto_restart_deadline(
		room, resolve_now(base_now), AUTO_RESTART_DELAY_MS,
	)
	if deadline <= 0:
		return false
	room.autoRestartAt = deadline
	runtime(room)["autoRestartAt"] = deadline
	return true


func clear_bot_timer(room: Room) -> void:
	runtime(room)["botAt"] = 0
	runtime(room).erase("botJob")


func clear_auto_play_timer(room: Room) -> void:
	runtime(room)["autoPlayAt"] = 0


func clear_auto_restart_timer(room: Room) -> void:
	runtime(room)["autoRestartAt"] = 0


func clear_turn_timer(room: Room) -> void:
	var runtime_state := runtime(room)
	runtime_state["turnAt"] = 0
	runtime_state["turnSeat"] = -1
	room.turnDeadline = 0


func _new_runtime() -> Dictionary:
	return {
		"botAt": 0,
		"autoPlayAt": 0,
		"autoRestartAt": 0,
		"turnAt": 0,
		"turnSeat": -1,
		"phaseAt": 0,
		"phaseKey": "",
	}


func _seat_player(room: Room, seat: int) -> Variant:
	var player_id = room.seats[seat] if seat >= 0 and seat < room.seats.size() else null
	if player_id == null or player_id == "":
		return null
	return room.players.get(player_id)

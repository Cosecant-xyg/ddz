extends RefCounted
## 房间容器与应用门面：成员/动作/tick 编排委托控制器，GameServer 只负责资源、
## 信号与广播。传输层（ENet）只负责收发 JSON。

const Room = preload("res://scripts/room/room.gd")
const State = preload("res://scripts/room/state.gd")
const HintPlanner = preload("res://scripts/server/hint_planner.gd")
const BotTurnController = preload("res://scripts/server/bot_turn_controller.gd")
const ServerTickScheduler = preload("res://scripts/server/server_tick_scheduler.gd")
const AutoPlayController = preload("res://scripts/server/auto_play_controller.gd")
const RoomMembership = preload("res://scripts/server/room_membership.gd")
const RoomSessionController = preload("res://scripts/server/room_session_controller.gd")
const ServerActionController = preload("res://scripts/server/server_action_controller.gd")
const ServerTickController = preload("res://scripts/server/server_tick_controller.gd")
const ComputeBroker = preload("res://scripts/server/compute_broker.gd")
const SpectatorController = preload("res://scripts/server/spectator_controller.gd")
const SpectatorState = preload("res://scripts/room/spectator_state.gd")

signal room_changed(room)
signal room_event(room, event, data)

const BOT_ACTION_DELAY_MS := ServerTickScheduler.BOT_ACTION_DELAY_MS
const AUTO_PLAY_DELAY_MS := ServerTickScheduler.AUTO_PLAY_DELAY_MS
const AUTO_RESTART_DELAY_MS := ServerTickScheduler.AUTO_RESTART_DELAY_MS
const TURN_TIMEOUT_MS := ServerTickScheduler.TURN_TIMEOUT_MS
const MAX_ROOM_COUNT := 1000
const ROOM_IDLE_TIMEOUT_MS := 30 * 60 * 1000

var rooms: Dictionary = {}
var _scheduler := ServerTickScheduler.new()
var compute_broker := ComputeBroker.new()
var scheduling_measurement_now_ms: int:
	get:
		return _scheduler.measurement_now_ms
	set(value):
		_scheduler.measurement_now_ms = value


func _init() -> void:
	_scheduler.compute_broker = compute_broker


func set_compute_mode(mode: int) -> void:
	compute_broker.set_mode(mode)


func set_scheduling_measurement_now(now: int) -> void:
	scheduling_measurement_now_ms = now


static func generate_room_code() -> String:
	return RoomMembership.generate_room_code()


static func normalize_room_code(input) -> String:
	return RoomMembership.normalize_room_code(input)


static func normalize_name(input) -> String:
	return RoomMembership.normalize_name(input)


static func normalize_player_id(input) -> String:
	return RoomMembership.normalize_player_id(input)


func get_or_create_room(code: String, mode_id = "classic3") -> Room:
	if rooms.has(code):
		return rooms[code]
	var room := Room.new(code, str(mode_id) if mode_id != null else "classic3")
	rooms[code] = room
	_scheduler.ensure_runtime(code)
	return room


## 兼容测试与旧调用：runtime 的真实存储由 ServerTickScheduler 管理。
func _runtime(room: Room) -> Dictionary:
	return _scheduler.runtime(room)


func _prune_inactive_rooms(now: int = -1) -> void:
	var current := Room.now_ms() if now < 0 else now
	var stale_codes: Array = []
	for code in rooms.keys():
		var room: Room = rooms[code]
		if room.connections.is_empty() and room.spectatorConnections.is_empty() and current - room.lastActivityAt > ROOM_IDLE_TIMEOUT_MS:
			stale_codes.append(code)
	for code in stale_codes:
		rooms.erase(code)
		_scheduler.erase_room(code)


func join(body: Dictionary, enforce_session: bool = false) -> Dictionary:
	var now := Room.now_ms()
	_prune_inactive_rooms(now)
	var requested_code := RoomMembership.normalize_room_code(body.get("roomCode"))
	if (requested_code == "" or not rooms.has(requested_code)) and rooms.size() >= MAX_ROOM_COUNT:
		return { "ok": false, "statusCode": 503, "error": "房间数量已达到上限，请稍后再试" }
	var session := RoomSessionController.join(rooms, body, now, enforce_session)
	if not bool(session.get("ok", false)):
		return session
	var room: Room = session["room"]
	room.lastActivityAt = now
	if bool(session.get("created", false)):
		_scheduler.ensure_runtime(room.code)
	if bool(session.get("clearAutoRestart", false)):
		clear_auto_restart(room)

	# 重连必须携带当前回合的原始截止时间，不能因为 join/broadcast 给玩家续时。
	_sync_turn_timer(room)
	var player_id := str(session["playerId"])
	# 先跑广播副作用（托管预览等），再加入者取得最新完整快照。
	broadcast(room)
	var state := State.build_state(room, session.get("viewerId", player_id))
	return {
		"ok": true,
		"roomCode": session["roomCode"],
		"playerId": player_id,
		"viewerId": str(session.get("viewerId", player_id)),
		"sessionToken": str(session.get("sessionToken", "")),
		"seat": room.seat_of(player_id),
		"viewerRole": str(session.get("viewerRole", "player")),
		"spectator": bool(session.get("spectator", false)),
		"spectatorPending": bool(session.get("spectatorPending", false)),
		"requestId": str(session.get("requestId", "")),
		"state": state,
	}


## 房外观战入口：不创建房间，只申请/进入已有房间的只读视角。
func watch_room(body: Dictionary, enforce_session: bool = false) -> Dictionary:
	var now := Room.now_ms()
	_prune_inactive_rooms(now)
	var session := RoomSessionController.watch_room(rooms, body, now, enforce_session)
	if not bool(session.get("ok", false)):
		return session
	var room: Room = session["room"]
	room.lastActivityAt = now
	if bool(session.get("spectatorPending", false)):
		return {
			"ok": true,
			"roomCode": session["roomCode"],
			"playerId": session["playerId"],
			"viewerId": session["viewerId"],
			"viewerRole": session["viewerRole"],
			"sessionToken": "",
			"seat": -1,
			"spectator": true,
			"spectatorPending": true,
			"requestId": str(session.get("requestId", "")),
			"state": SpectatorState.pending_snapshot(room, session["viewerId"], SpectatorState.ROLE_PENDING_SPECTATOR),
		}
	var state := State.build_state(room, session["viewerId"])
	return {
		"ok": true,
		"roomCode": session["roomCode"],
		"playerId": session["playerId"],
		"viewerId": session["viewerId"],
		"viewerRole": session["viewerRole"],
		"sessionToken": "",
		"seat": -1,
		"spectator": true,
		"spectatorPending": false,
		"requestId": str(session.get("requestId", "")),
		"state": state,
	}


func leave(body: Dictionary) -> Dictionary:
	var session := RoomSessionController.leave(rooms, body)
	if not bool(session.get("handled", false)):
		return { "ok": true }
	var room: Room = session["room"]
	room.lastActivityAt = Room.now_ms()
	if bool(session.get("clearAutoPlayPreview", false)):
		_scheduler.clear_auto_play_timer(room)
	if bool(session.get("clearAllAutoPlay", false)):
		clear_all_auto_play(room)
	elif bool(session.get("clearAutoRestart", false)):
		clear_auto_restart(room)
	if bool(session.get("clearBotTimer", false)):
		_runtime(room)["botAt"] = 0

	var host_left := bool(session.get("hostLeft", false))
	if host_left:
		room_event.emit(room, "hostLeft", {
			"message": "主机 %s 已退出，房间已关闭" % str(session.get("hostName", "")),
			"hostName": str(session.get("hostName", "")),
		})
	if bool(session.get("removeRoom", false)):
		rooms.erase(room.code)
		_scheduler.erase_room(room.code)
		return { "ok": true, "hostLeft": host_left }

	broadcast(room)
	return { "ok": true }


## 动作编排由 ServerActionController 负责；这里只转发房间事件并返回响应。
func handle_action(body: Dictionary) -> Dictionary:
	var outcome := ServerActionController.handle(rooms, body, _scheduler, broadcast)
	if outcome.has("room") and outcome["room"] != null:
		var touched_room: Room = outcome["room"]
		touched_room.lastActivityAt = Room.now_ms()
	if outcome.has("roomEvent"):
		var room_event_data: Dictionary = outcome["roomEvent"]
		room_event.emit(
			outcome.get("room"),
			str(room_event_data.get("event", "")),
			room_event_data.get("data", {}),
		)
	return outcome["response"]


func broadcast(room: Room, now: int = -1) -> void:
	var runtime := _scheduler.sync_turn_timer(room, now)
	# 在发送状态前生成人类玩家的托管预览，让同一帧就能看到“AI 已选牌 + 3 秒倒计时”。
	if int(runtime["autoPlayAt"]) <= 0 and room.autoPlayPreview == null:
		_scheduler.schedule_auto_play(room, now)
	if room.phase == "ended" and int(runtime["autoRestartAt"]) <= 0:
		_scheduler.schedule_auto_restart(room, now)
	_scheduler.schedule_bot_turn(room, now)
	room_changed.emit(room)


# ---------------------------------------------------------------------------
# 兼容代理：对外保留旧接口，内部统一委托独立控制器。
# ---------------------------------------------------------------------------


func current_bot_turn_player(room: Room) -> Variant:
	return BotTurnController.current_player(room)


func schedule_bot_turn(room: Room, base_now: int = -1) -> void:
	_scheduler.schedule_bot_turn(room, base_now)


func choose_bot_card(room: Room, seat: int) -> Variant:
	return BotTurnController.choose_card(room, seat)


func _run_bot_step(room: Room) -> void:
	BotTurnController.execute_step(room)


func clear_auto_restart(room: Room) -> void:
	_scheduler.clear_auto_restart_timer(room)
	AutoPlayController.clear_auto_restart_state(room)


func clear_all_auto_play(room: Room) -> void:
	_scheduler.clear_auto_play_timer(room)
	AutoPlayController.clear_all_auto_play(room)


func disable_auto_play(room: Room, seat: int) -> void:
	var result := AutoPlayController.disable_auto_play(room, seat)
	if bool(result.get("clearAutoRestart", false)):
		clear_auto_restart(room)
	if bool(result.get("clearAutoPlayPreview", false)):
		_scheduler.clear_auto_play_timer(room)


func schedule_auto_restart(room: Room) -> void:
	clear_auto_restart(room)
	_scheduler.schedule_auto_restart(room)


func auto_play_seat_for_phase(room: Room) -> Variant:
	return AutoPlayController.auto_play_seat_for_phase(room)


func schedule_auto_play(room: Room) -> void:
	_scheduler.schedule_auto_play(room)


func _sync_turn_timer(room: Room, now: int = -1) -> void:
	_scheduler.sync_turn_timer(room, now)


## tick 编排由 ServerTickController 负责；门面只提供广播回调与当前时钟。
func tick(now: int = -1) -> Dictionary:
	return ServerTickController.run(rooms, _scheduler, now, broadcast)


func hint_for(room: Room, seat: int, hint_index: int = 0) -> Variant:
	return HintPlanner.hint_for(room, seat, hint_index)

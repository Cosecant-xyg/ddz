extends RefCounted
## 服务端动作编排：校验房间/玩家、路由特殊动作、执行 Room 动作，并同步计时与广播。
##
## 本模块通过显式 broadcast Callable 与传输层解耦，不依赖 GameServer、ENet 或 UI。
## escapeClose 作为房间事件返回给 GameServer 门面，由门面层负责发射信号。

const Room = preload("res://scripts/room/room.gd")
const Actions = preload("res://scripts/room/actions.gd")
const State = preload("res://scripts/room/state.gd")
const ActionEntry = preload("res://scripts/server/action_entry.gd")
const HintPlanner = preload("res://scripts/server/hint_planner.gd")
const AutoPlayController = preload("res://scripts/server/auto_play_controller.gd")
const RoomMembership = preload("res://scripts/server/room_membership.gd")


## 返回 { response: Dictionary, room?: Room, roomEvent?: Dictionary }。
## 广播顺序与原 GameServer 实现保持一致；房间事件由调用方在响应前发射。
static func handle(rooms: Dictionary, body: Dictionary, scheduler, broadcast: Callable) -> Dictionary:
	var room_code := RoomMembership.normalize_room_code(body.get("roomCode"))
	var player_id := RoomMembership.normalize_player_id(body.get("playerId"))
	if room_code == "":
		return _outcome({ "ok": false, "statusCode": 400, "error": "缺少房间号" })
	if not rooms.has(room_code):
		return _outcome({ "ok": false, "statusCode": 400, "error": "房间不存在" })
	var room: Room = rooms[room_code]
	var player = room.players.get(player_id)
	if player == null:
		return _outcome({ "ok": false, "statusCode": 403, "error": "玩家未在房间内" })

	match ActionEntry.route(body.get("action")):
		ActionEntry.ROUTE_ROOM_EVENT:
			return _outcome({ "ok": true }, room, {
				"event": "escapeClose",
				"data": { "ts": Room.now_ms() },
			})
		ActionEntry.ROUTE_AUTO_PLAY:
			return _outcome(_toggle_auto_play(room, player, body, scheduler, broadcast), room)
		ActionEntry.ROUTE_KEEP_AUTO_PLAY:
			return _outcome(_toggle_keep_auto_play(room, player, body, scheduler, broadcast), room)
		ActionEntry.ROUTE_HINT:
			# 保留旧动作名以兼容现有客户端；实际语义是正常斗地主“提示”。
			return _outcome({
				"ok": true,
				"recommendation": HintPlanner.hint_for(
					room,
					int(player["seat"]),
					int(body.get("hintIndex", 0)),
				),
			})
		ActionEntry.ROUTE_ARCHIVES:
			# 只读查询已结束对局的归档快照，不广播、不推进计时。
			return _outcome({
				"ok": true,
				"archives": room.roundArchives,
			}, room)

	var result: Dictionary = Actions.handle(room, player_id, body)
	if bool(result.get("ok", false)):
		if bool(result.get("clearAutoRestart", false)):
			_clear_auto_restart(room, scheduler)
		if result.has("kickedId"):
			_clear_auto_restart(room, scheduler)
			AutoPlayController.disable_auto_play(room, int(body.get("seat", -1)))
			scheduler.clear_auto_play_timer(room)
			scheduler.clear_bot_timer(room)
		scheduler.sync_turn_timer(room)
		# Actions 在动作完成后立即生成了快照；这里补上本次动作产生的新回合截止时间。
		result["state"] = State.build_state(room, player_id, false)
		broadcast.call(room)
		scheduler.schedule_bot_turn(room)
	return _outcome(result, room)


static func _toggle_auto_play(
	room: Room,
	player: Dictionary,
	body: Dictionary,
	scheduler,
	broadcast: Callable,
) -> Dictionary:
	var result := AutoPlayController.toggle_auto_play(room, player, body)
	if not bool(result.get("ok", false)):
		return result
	if bool(result.get("clearAutoRestart", false)):
		_clear_auto_restart(room, scheduler)
	if bool(result.get("scheduleAutoPlay", false)):
		scheduler.schedule_auto_play(room)
	broadcast.call(room)
	return { "ok": true, "state": State.build_state(room, player["id"], false) }


static func _toggle_keep_auto_play(
	room: Room,
	player: Dictionary,
	body: Dictionary,
	scheduler,
	broadcast: Callable,
) -> Dictionary:
	var result := AutoPlayController.toggle_keep_auto_play(room, player, body)
	if not bool(result.get("ok", false)):
		return result
	if bool(result.get("clearAutoRestart", false)):
		_clear_auto_restart(room, scheduler)
	if bool(result.get("scheduleAutoPlay", false)):
		scheduler.schedule_auto_play(room)
	if bool(result.get("scheduleAutoRestart", false)):
		scheduler.clear_auto_restart_timer(room)
		scheduler.schedule_auto_restart(room)
	broadcast.call(room)
	return { "ok": true, "state": State.build_state(room, player["id"], false) }


static func _clear_auto_restart(room: Room, scheduler) -> void:
	scheduler.clear_auto_restart_timer(room)
	AutoPlayController.clear_auto_restart_state(room)


static func _outcome(
	response: Dictionary,
	room: Room = null,
	room_event: Variant = null,
) -> Dictionary:
	var result := { "response": response }
	if room != null:
		result["room"] = room
	if room_event != null:
		result["roomEvent"] = room_event
	return result

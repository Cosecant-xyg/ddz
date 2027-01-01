extends RefCounted
## 服务端动作编排：校验房间/玩家角色、路由特殊动作、执行 Room 动作，并同步计时与广播。
##
## 本模块通过显式 broadcast Callable 与传输层解耦，不依赖 GameServer、ENet 或 UI。
## 角色始终由服务端根据房间状态解析，绝不信任客户端自报的 spectator 字段。

const Room = preload("res://scripts/room/room.gd")
const Actions = preload("res://scripts/room/actions.gd")
const State = preload("res://scripts/room/state.gd")
const ActionEntry = preload("res://scripts/server/action_entry.gd")
const HintPlanner = preload("res://scripts/server/hint_planner.gd")
const AutoPlayController = preload("res://scripts/server/auto_play_controller.gd")
const RoomMembership = preload("res://scripts/server/room_membership.gd")
const RoomAdmin = preload("res://scripts/server/room_admin.gd")
const SpectatorState = preload("res://scripts/room/spectator_state.gd")
const SpectatorController = preload("res://scripts/server/spectator_controller.gd")
const StateHands = preload("res://scripts/room/state_hands.gd")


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
	var route := ActionEntry.route(body.get("action"))
	var role := SpectatorState.resolve_role(room, player_id)
	var is_player := SpectatorState.is_player_role(role)
	var is_spectator := SpectatorState.is_approved_spectator(role)
	var player = room.players.get(player_id) if is_player else null

	if not is_player and not is_spectator:
		return _outcome({ "ok": false, "statusCode": 403, "error": "观战申请尚未获批，暂不能执行操作" }, room)

	var spectator_read_only_routes := [
		ActionEntry.ROUTE_ARCHIVES,
		ActionEntry.ROUTE_ARCHIVE_FAVORITE,
	]
	if is_spectator and route not in spectator_read_only_routes + [ActionEntry.ROUTE_SPECTATOR_VIEW]:
		return _outcome({ "ok": false, "statusCode": 403, "error": "观众不能执行牌局操作" }, room)
	if is_player and player == null:
		return _outcome({ "ok": false, "statusCode": 403, "error": "玩家未在房间内" }, room)

	match route:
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
			var archives: Array = StateHands.sanitize_archives_for_spectator(room, room.roundArchives) if is_spectator else room.roundArchives
			return _outcome({
				"ok": true,
				"archives": archives,
			}, room)
		ActionEntry.ROUTE_ARCHIVE_FAVORITE:
			var archive_id := str(body.get("archiveId", ""))
			var favorite := str(body.get("action", "")) != "unfavoriteArchive"
			if str(body.get("action", "")) == "toggleArchiveFavorite":
				for archive in room.roundArchives:
					if typeof(archive) == TYPE_DICTIONARY and str(archive.get("archiveId", "")) == archive_id:
						favorite = not bool(archive.get("favorite", false))
						break
			if not room.toggle_archive_favorite(archive_id, favorite):
				return _outcome({ "ok": false, "statusCode": 404, "error": "牌谱不存在" }, room)
			broadcast.call(room)
			var favorite_archives: Array = StateHands.sanitize_archives_for_spectator(room, room.roundArchives) if is_spectator else room.roundArchives
			return _outcome({ "ok": true, "archives": favorite_archives }, room)
		ActionEntry.ROUTE_SPECTATOR_REQUEST:
			var request := SpectatorController.request_access(room, player_id)
			if bool(request.get("ok", false)) and not bool(request.get("spectatorPending", false)):
				broadcast.call(room)
			return _outcome(request, room)
		ActionEntry.ROUTE_SPECTATOR_DECISION:
			if not is_player or bool(player.get("isBot", false)):
				return _outcome({"ok": false, "statusCode": 403, "error": "只有在线真人房主可以审批观战"}, room)
			var decision := SpectatorController.resolve_request(
				room,
				str(body.get("requestId", "")),
				player_id,
				str(body.get("action", "")) == "approveSpectate",
			)
			if bool(decision.get("expired", false)):
				return _outcome(decision, room)
			if bool(decision.get("ok", false)) and bool(decision.get("approved", false)):
				broadcast.call(room)
			return _outcome(decision, room)
		ActionEntry.ROUTE_SPECTATOR_VIEW:
			if not is_spectator:
				return _outcome({"ok": false, "statusCode": 403, "error": "只有观众可以切换观看视角"}, room)
			var view_result := SpectatorController.set_view(room, player_id, int(body.get("seat", -1)))
			if bool(view_result.get("ok", false)):
				view_result["state"] = State.build_state(room, player_id, false)
				broadcast.call(room)
			return _outcome(view_result, room)
		ActionEntry.ROUTE_SPECTATOR_POLICY:
			var policy_result := SpectatorController.set_policy(room, player_id, body.get("policy", body.get("spectatorPolicy", "")))
			if bool(policy_result.get("ok", false)):
				policy_result["state"] = State.build_state(room, player_id, false)
				broadcast.call(room)
			return _outcome(policy_result, room)
		ActionEntry.ROUTE_LEAVE_SEAT_TO_SPECTATE:
			var leave_result := SpectatorController.leave_seat_to_spectate(room, player_id)
			if bool(leave_result.get("ok", false)):
				scheduler.sync_turn_timer(room)
				leave_result["state"] = State.build_state(room, player_id, false)
				broadcast.call(room)
			return _outcome(leave_result, room)
		ActionEntry.ROUTE_ENABLE_AI_MATCH:
			var enabled := RoomAdmin.enable_ai_match(room, player_id, str(body.get("aiLevel", "fourth")))
			if bool(enabled.get("ok", false)):
				var start_action := "restart" if room.phase == "ended" else "start"
				var started := RoomAdmin.start_round(room, player_id, start_action)
				if not bool(started.get("ok", false)):
					return _outcome(started, room)
				enabled["started"] = true
				enabled["state"] = State.build_state(room, player_id, false)
				scheduler.sync_turn_timer(room)
				scheduler.schedule_bot_turn(room)
				broadcast.call(room)
			return _outcome(enabled, room)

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
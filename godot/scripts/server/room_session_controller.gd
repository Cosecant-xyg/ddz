extends RefCounted
## 房间会话生命周期：负责加入/退出时的房间创建、身份归一化和成员变更。
##
## 本模块不依赖传输层、广播信号或服务器计时器。GameServer 门面负责根据返回的
## 效果标记刷新 runtime、广播状态，并在主机关房/空房时删除房间。

const Room = preload("res://scripts/room/room.gd")
const RoomMembership = preload("res://scripts/server/room_membership.gd")
const AutoPlayController = preload("res://scripts/server/auto_play_controller.gd")


## 创建或复用房间并完成一次加入。返回 room 供调用方构建快照；不返回 state。
static func join(
	rooms: Dictionary,
	body: Dictionary,
	now: int = -1,
	enforce_session: bool = false,
) -> Dictionary:
	var room_code := RoomMembership.normalize_room_code(body.get("roomCode"))
	if room_code == "":
		room_code = RoomMembership.generate_room_code()
	var name := RoomMembership.normalize_name(body.get("name"))
	var player_id := RoomMembership.normalize_player_id(body.get("playerId"))
	var session_token := str(body.get("sessionToken", ""))
	var wants_test: bool = body.get("testMode", false) == true
	var room: Room = rooms.get(room_code)
	var created := false
	if room == null:
		var mode_id = "six3test" if wants_test else body.get("mode")
		room = Room.new(room_code, str(mode_id) if mode_id != null else "classic3")
		room.scope = str(body.get("scope", "standalone"))
		room.houseId = str(body.get("houseId", "")) if room.scope == "house" else ""
		rooms[room_code] = room
		created = true
	else:
		var requested_scope := str(body.get("scope", "standalone"))
		var requested_house := str(body.get("houseId", ""))
		if requested_scope != room.scope or (requested_scope == "house" and requested_house != room.houseId):
			return {"ok": false, "statusCode": 409, "error": "房间作用域与牌室不一致。"}

	if bool(body.get("spectate", false)):
		if created:
			rooms.erase(room_code)
		if room == null or created or room.phase == "waiting":
			return {"ok": false, "statusCode": 409, "error": "当前没有可观战的对局"}
		var spectator_id := player_id
		if spectator_id.is_empty():
			spectator_id = "spectator-%d-%d" % [Room.now_ms(), int(floor(randf() * 1000000.0))]
		if room.players.has(spectator_id):
			return {"ok": false, "statusCode": 409, "error": "房内玩家不需要申请观战"}
		if room.is_pure_ai_match():
			room.spectatorIds[spectator_id] = true
			room.spectatorViews[spectator_id] = room._default_spectator_seat()
			return {
				"ok": true, "room": room, "roomCode": room_code,
				"playerId": spectator_id, "viewerId": spectator_id, "seat": -1,
				"spectator": true, "spectatorPending": false, "requestId": "",
				"created": created, "reconnected": false, "sessionToken": "",
				"clearAutoRestart": false,
			}
		var request := room.create_spectator_request(spectator_id)
		if not bool(request.get("ok", false)):
			return request
		return {
			"ok": true,
			"room": room,
			"roomCode": room_code,
			"playerId": spectator_id,
			"viewerId": spectator_id,
			"seat": -1,
			"spectator": true,
			"spectatorPending": true,
			"requestId": str(request.get("requestId", "")),
			"created": created,
			"reconnected": false,
			"sessionToken": "",
			"clearAutoRestart": false,
		}

	var membership := RoomMembership.join(
		room,
		player_id,
		name,
		body.get("debug", false) == true,
		body.has("debug"),
		now,
		session_token,
		enforce_session,
	)
	if not bool(membership.get("ok", false)):
		return membership
	return {
		"ok": true,
		"room": room,
		"roomCode": room_code,
		"playerId": player_id,
		"seat": room.seat_of(player_id),
		"created": created,
		"reconnected": bool(membership.get("reconnected", false)),
		"sessionToken": str(membership.get("sessionToken", "")),
		"spectator": false,
		"spectatorPending": false,
		"requestId": "",
		# 旧结果字段保留，GameServer 门面据此取消结束后安排的自动重开。
		"clearAutoRestart": bool(membership.get("clearAutoRestart", false)),
	}


## 完成一次退出。成员清理在这里执行，服务器资源清理通过效果标记返回。
static func leave(rooms: Dictionary, body: Dictionary) -> Dictionary:
	var room_code := RoomMembership.normalize_room_code(body.get("roomCode"))
	var player_id := RoomMembership.normalize_player_id(body.get("playerId"))
	var room: Room = rooms.get(room_code)
	if room_code == "" or room == null:
		return { "ok": true, "handled": false, "removeRoom": false }
	var player = room.players.get(player_id)
	if player == null:
		var is_spectator := room.spectatorIds.has(player_id)
		for request in room.spectatorRequests.values():
			if str(request.get("spectatorId", "")) == player_id:
				is_spectator = true
				break
		if is_spectator:
			room.spectatorIds.erase(player_id)
			room.spectatorViews.erase(player_id)
			for request_id in room.spectatorRequests.keys():
				var request: Dictionary = room.spectatorRequests.get(request_id, {})
				if str(request.get("spectatorId", "")) == player_id:
					room.spectatorRequests.erase(request_id)
			return {"ok": true, "handled": true, "room": room, "roomCode": room.code, "playerId": player_id, "seat": -1, "hostLeft": false, "emptied": false, "removeRoom": false}
		return { "ok": true, "handled": false, "removeRoom": false }

	# 退出前先关闭座位托管；这样不会留下属于已离座玩家的预览。
	var disabled := AutoPlayController.disable_auto_play(room, int(player["seat"]))
	var membership := RoomMembership.leave(room, player_id)
	if not bool(membership.get("handled", false)):
		return { "ok": true, "handled": false, "removeRoom": false }

	var host_left := bool(membership.get("hostLeft", false))
	var emptied := bool(membership.get("emptied", false))
	return {
		"ok": true,
		"handled": true,
		"room": room,
		"roomCode": room.code,
		"playerId": player_id,
		"seat": int(membership.get("seat", -1)),
		"hostLeft": host_left,
		"hostName": str(membership.get("hostName", "")),
		"emptied": emptied,
		"removeRoom": host_left or emptied,
		"clearAutoRestart": bool(disabled.get("clearAutoRestart", false)) or host_left,
		"clearAutoPlayPreview": bool(disabled.get("clearAutoPlayPreview", false)),
		# 主机离开时房间会被删除，调用方需要清理所有托管和机器人排程。
		"clearAllAutoPlay": host_left,
		"clearBotTimer": host_left,
	}

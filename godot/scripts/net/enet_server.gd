extends Node
## ENet 服务器：把 GameServer 的房间逻辑接到网络。
## 报文协议见 scripts/net/protocol.gd；一个 ENetPeer 对应一个玩家会话。
## 状态按会话缓存上次快照，只下发变化的顶层字段（增量补丁），客户端断档时用 resync 换全量。

const Protocol = preload("res://scripts/net/protocol.gd")
const GameServer = preload("res://scripts/server/game_server.gd")
const RoomMembership = preload("res://scripts/server/room_membership.gd")
const State = preload("res://scripts/room/state.gd")
const Room = preload("res://scripts/room/room.gd")
const SpectatorState = preload("res://scripts/room/spectator_state.gd")
const SpectatorController = preload("res://scripts/server/spectator_controller.gd")
const HouseServerStore = preload("res://scripts/server/house_server_store.gd")
const ComputeBroker = preload("res://scripts/server/compute_broker.gd")

signal peer_joined(peer_id: int, player_id: String)
signal peer_left(peer_id: int, player_id: String)

const CHANNEL_RELIABLE := 0
const CHANNEL_VOLATILE := 1
const CHANNEL_COUNT := 2

var game = GameServer.new()
var connection: ENetConnection = null
var port := 0
## peer_id -> { "peer", "playerId"/"viewerId", "roomCode", "viewerRole",
##   "spectator", "spectatorPending", "spectatorBlocked", "requestId", "seq", "lastState" }
var sessions: Dictionary = {}
var house_store := HouseServerStore.new()


## 在 _init 里连接信号，这样节点即使还没进入场景树（例如无头测试）也能正常广播。
func _init() -> void:
	game.room_changed.connect(_on_room_changed)
	game.room_event.connect(_on_room_event)
	house_store.configure()


func start(p_port: int, max_clients: int = 32) -> Error:
	connection = ENetConnection.new()
	var error := connection.create_host_bound("*", p_port, max_clients, CHANNEL_COUNT)
	if error != OK:
		connection = null
		return error
	port = p_port
	return OK


func stop() -> void:
	if connection != null:
		connection.destroy()
		connection = null
	sessions.clear()


func set_compute_mode(mode: int) -> void:
	game.set_compute_mode(mode)


func configure_storage(storage_path: String) -> void:
	if storage_path.strip_edges() != "":
		house_store.configure(storage_path.strip_edges())


func _process(_delta: float) -> void:
	poll()


## 每帧调用：处理连接事件与收包，并驱动机器人/托管定时器。
func poll() -> void:
	if connection == null:
		return
	while true:
		var event = connection.service(0)
		if event == null or event.is_empty() or int(event[0]) == ENetConnection.EVENT_NONE:
			break
		var peer = event[1]
		match int(event[0]):
			ENetConnection.EVENT_DISCONNECT:
				if peer != null:
					_on_peer_disconnected(peer)
			ENetConnection.EVENT_RECEIVE:
				if peer != null:
					while peer.get_available_packet_count() > 0:
						_handle_packet(peer, Protocol.decode(peer.get_packet()))
	var tick_result := game.tick()
	_handle_spectator_events(tick_result.get("spectatorEvents", []))


func _session_key(peer: ENetPacketPeer) -> int:
	return peer.get_instance_id()


func _handle_packet(peer: ENetPacketPeer, message: Dictionary) -> void:
	if message.is_empty():
		return
	match str(message.get("t", "")):
		"join":
			_handle_join(peer, message)
		"watch":
			_handle_watch(peer, message)
		"action":
			_handle_action(peer, message)
		"leave":
			_handle_leave(peer, message)
		"resync":
			_handle_resync(peer)
		"ping":
			_send(peer, { "t": "pong", "ts": message.get("ts", 0) }, false)
		"house":
			_handle_house_request(peer, message)
		"compute":
			_handle_compute_request(peer, message)
		"health":
			_send(peer, {"t": "health", "ok": true, "rooms": game.rooms.size(), "sessions": sessions.size()})


func _handle_house_request(peer: ENetPacketPeer, message: Dictionary) -> void:
	house_store.refresh_external_state()
	var action := str(message.get("action", ""))
	var result: Dictionary = {}
	match action:
		"info":
			result = house_store.server_info()
		"challenge":
			result = house_store.issue_auth_challenge(str(message.get("accountId", "")), str(message.get("displayName", "")))
		"register":
			result = house_store.register_account_record(str(message.get("displayName", "成员")), message.get("passwordRecord", {}), str(message.get("publicKey", "")), str(message.get("inviteCode", "")))
		"login":
			result = house_store.login_proof(str(message.get("accountId", "")), str(message.get("nonce", "")), str(message.get("proof", "")), str(message.get("deviceId", "")), str(message.get("publicKey", "")))
		"resume":
			result = house_store.resume_session(str(message.get("sessionToken", "")))
		"logout":
			result = house_store.logout_session(str(message.get("sessionToken", "")))
		"setAvatar":
			var avatar = message.get("avatar")
			result = house_store.set_account_avatar(str(message.get("sessionToken", "")), avatar) if avatar is String else {"ok": false, "error": "头像数据无效。"}
		"createHouse":
			result = {"ok": false, "error": "服务器本身就是固定牌室，客户端不能创建新的服务器牌室。"}
		"getHouse":
			var session := house_store.validate_session(str(message.get("sessionToken", "")))
			result = {"ok": true, "house": house_store.get_house(str(message.get("houseId", "")), str(session.get("accountId", "")))} if not session.is_empty() else {"ok": false, "error": "登录状态无效。"}
		"createInvite":
			result = {"ok": false, "error": "邀请码只能由服务器管理员发行。"}
		"acceptInvite":
			var session := house_store.validate_session(str(message.get("sessionToken", "")))
			result = house_store.accept_invite(str(message.get("code", "")), str(session.get("accountId", ""))) if not session.is_empty() else {"ok": false, "error": "登录状态无效。"}
		"appendMatch":
			var session := house_store.validate_session(str(message.get("sessionToken", "")))
			result = house_store.append_match(str(message.get("houseId", "")), message.get("record", {}), str(session.get("accountId", ""))) if not session.is_empty() else {"ok": false, "error": "登录状态无效。"}
		"backup":
			var backup_path := str(message.get("path", ""))
			result = {"ok": false, "error": "服务端不允许客户端指定备份路径。"} if backup_path != "" else {"ok": true, "schemaVersion": house_store.state.get("schemaVersion", 1), "eventRoot": house_store.state.get("eventRoot", "")}
		_:
			result = {"ok": false, "error": "未知牌室服务动作。"}
	_send(peer, {"t": "houseResult", "action": action, "result": result})


func _handle_compute_request(peer: ENetPacketPeer, message: Dictionary) -> void:
	var action := str(message.get("action", ""))
	var result: Dictionary = {}
	match action:
		"register":
			result = game.compute_broker.register_node(str(message.get("nodeId", "")), message.get("capabilities", {}))
		"claim":
			result = {"ok": true, "task": game.compute_broker.claim(str(message.get("nodeId", "")))}
		"complete":
			result = game.compute_broker.complete(str(message.get("taskId", "")), str(message.get("nodeId", "")), message.get("result", {}))
		_:
			result = {"ok": false, "error": "未知计算服务动作。"}
	_send(peer, {"t": "computeResult", "action": action, "result": result})


func _handle_join(peer: ENetPacketPeer, message: Dictionary) -> void:
	# 自动重连不允许建房：房间已随主机关闭时必须拒绝，否则会凭空建出空房。
	if bool(message.get("reconnect", false)):
		var wanted := RoomMembership.normalize_room_code(message.get("roomCode"))
		if not game.rooms.has(wanted):
			_send(peer, { "t": "error", "message": "房间已不存在（主机可能已退出）", "statusCode": 404 })
			return
	var result: Dictionary = game.join({
		"roomCode": message.get("roomCode", ""),
		"name": message.get("name", ""),
		"playerId": message.get("playerId", ""),
		"mode": message.get("mode", "classic3"),
		"testMode": message.get("testMode", false),
		"debug": message.get("debug", false),
		"scope": message.get("scope", "standalone"),
		"houseId": message.get("houseId", ""),
		"sessionToken": message.get("sessionToken", ""),
		"charm": message.get("charm", 0),
		"beans": message.get("beans", 0),
		"avatarMode": message.get("avatarMode", "") if not bool(message.get("reconnect", false)) else "",
		"avatar": _account_avatar(message),
	}, true)
	if not bool(result.get("ok", false)):
		_send(peer, {
			"t": "error",
			"message": result.get("error", "加入失败"),
			"statusCode": result.get("statusCode", 400),
		})
		return
	var player_id := str(result["playerId"])
	# 同一玩家重连时，旧会话可能还没被 ENet 判定断开（超时前）；直接换掉，
	# 避免旧连接迟到的断线事件把新会话标记成离线。
	var session := _new_session(peer, result, str(result.get("viewerRole", SpectatorState.ROLE_PLAYER)))
	_register_session(session)
	var room: Room = game.rooms.get(str(result["roomCode"]))
	if room != null:
		room.connections[player_id] = _session_key(peer)
	_send(peer, {
		"t": "joined",
		"roomCode": result["roomCode"],
		"playerId": player_id,
		"viewerId": player_id,
		"sessionToken": result.get("sessionToken", ""),
		"seat": result["seat"],
		"viewerRole": str(result.get("viewerRole", SpectatorState.ROLE_PLAYER)),
		"spectator": false,
		"spectatorPending": false,
		"requestId": "",
		"seq": 1,
		"state": result["state"],
	})
	peer_joined.emit(peer.get_instance_id(), player_id)


## 房外观战入口：不创建房间，不发放玩家 session token，也不占用玩家连接表。
func _handle_watch(peer: ENetPacketPeer, message: Dictionary) -> void:
	var result: Dictionary = game.watch_room({
		"roomCode": message.get("roomCode", ""),
		"name": message.get("name", ""),
		"playerId": message.get("playerId", ""),
		"scope": message.get("scope", "standalone"),
		"houseId": message.get("houseId", ""),
		"avatar": _account_avatar(message),
	}, false)
	if not bool(result.get("ok", false)):
		_send(peer, {
			"t": "error",
			"message": result.get("error", "观战失败"),
			"statusCode": result.get("statusCode", 400),
		})
		return
	var watcher_id := str(result.get("viewerId", result.get("playerId", "")))
	var role := str(result.get("viewerRole", SpectatorState.ROLE_SPECTATOR))
	var session := _new_session(peer, result, role)
	_register_session(session)
	var room: Room = game.rooms.get(str(result["roomCode"]))
	if room != null and role == SpectatorState.ROLE_SPECTATOR:
		room.spectatorConnections[watcher_id] = _session_key(peer)
		result["state"] = State.build_state(room, watcher_id, false)
		session["lastState"] = result["state"]
	_send(peer, {
		"t": "joined",
		"roomCode": result["roomCode"],
		"playerId": watcher_id,
		"viewerId": watcher_id,
		"sessionToken": "",
		"seat": -1,
		"viewerRole": role,
		"spectator": true,
		"spectatorPending": role == SpectatorState.ROLE_PENDING_SPECTATOR,
		"requestId": str(result.get("requestId", "")),
		"seq": 1,
		"state": result.get("state", {}),
	})
	if role == SpectatorState.ROLE_PENDING_SPECTATOR and room != null:
		_broadcast_spectate_request(room, str(result.get("requestId", "")), str(message.get("name", "观众")))
	if room != null and role == SpectatorState.ROLE_SPECTATOR:
		game.broadcast(room)
	peer_joined.emit(peer.get_instance_id(), watcher_id)


func _account_avatar(message: Dictionary) -> String:
	var token := str(message.get("houseSessionToken", ""))
	if token.is_empty():
		return ""
	var session := house_store.validate_session(token)
	return str(session.get("account", {}).get("avatar", ""))


func _new_session(peer: ENetPacketPeer, result: Dictionary, role: String) -> Dictionary:
	var member_id := str(result.get("viewerId", result.get("playerId", "")))
	return {
		"peer": peer,
		"playerId": member_id,
		"viewerId": member_id,
		"roomCode": str(result["roomCode"]),
		"viewerRole": role,
		"spectator": role == SpectatorState.ROLE_SPECTATOR or bool(result.get("spectator", false)),
		"spectatorPending": role == SpectatorState.ROLE_PENDING_SPECTATOR,
		"spectatorBlocked": false,
		"requestId": str(result.get("requestId", "")),
		"seq": 1,
		"lastState": result["state"],
	}


func _register_session(session: Dictionary) -> void:
	var peer_key := _session_key(session["peer"])
	var member_id := viewer_id(session)
	var room_code := str(session.get("roomCode", ""))
	for key in sessions.keys():
		var other: Dictionary = sessions[key]
		if str(other.get("roomCode", "")) == room_code and viewer_id(other) == member_id:
			var old_peer: Variant = other.get("peer")
			if old_peer != null and _session_key(old_peer) != peer_key and old_peer.is_active():
				old_peer.peer_disconnect_now(0)
			sessions.erase(key)
	sessions[peer_key] = session


func _handle_action(peer: ENetPacketPeer, message: Dictionary) -> void:
	var session: Dictionary = sessions.get(_session_key(peer), {})
	if session.is_empty():
		_send(peer, { "t": "error", "message": "尚未加入房间", "statusCode": 403 })
		return
	var body: Dictionary = message.duplicate()
	body["roomCode"] = session["roomCode"]
	body["playerId"] = viewer_id(session)
	var result: Dictionary = game.handle_action(body)
	var action := str(body.get("action", ""))
	if not bool(result.get("ok", false)):
		_send(peer, {
			"t": "error",
			"message": result.get("error", "操作失败"),
			"statusCode": result.get("statusCode", 400),
			"action": action,
			"result": _extras(result),
		})
		return
	if result.has("gift"):
		_broadcast_event(session["roomCode"], "gift", result["gift"])
	if result.has("kickedId"):
		_notify_kicked(str(session["roomCode"]), str(result["kickedId"]))
	if result.has("approved") or result.has("denied") or bool(result.get("expired", false)):
		_resolve_spectator_result(str(session["roomCode"]), result)
	var current_session: Dictionary = sessions.get(_session_key(peer), {})
	var room_code := str(session["roomCode"])
	var room: Room = game.rooms.get(room_code)
	if not current_session.is_empty() and room != null:
		_refresh_session_role(current_session, room)
		if str(current_session.get("viewerRole", "")) == SpectatorState.ROLE_SPECTATOR:
			room.spectatorConnections[viewer_id(current_session)] = _session_key(peer)
	# 动作回执不重发旧全量快照；真正状态已由 room_changed 的增量广播发送。
	var extras := _extras(result)
	if not extras.is_empty():
		_send(peer, {
			"t": "result",
			"action": action,
			"seq": int(current_session.get("seq", session.get("seq", 0))),
			"result": extras,
		})


func _handle_resync(peer: ENetPacketPeer) -> void:
	var session: Dictionary = sessions.get(_session_key(peer), {})
	if session.is_empty():
		return
	var room: Room = game.rooms.get(str(session["roomCode"]))
	if room == null:
		return
	var member_id := viewer_id(session)
	var role := _refresh_session_role(session, room)
	if role == SpectatorState.ROLE_PENDING_SPECTATOR:
		_send_full_state(session, SpectatorState.pending_snapshot(room, member_id, role))
	elif role == SpectatorState.ROLE_PLAYER or role == SpectatorState.ROLE_SPECTATOR:
		_send_full_state(session, State.build_state(room, member_id))


## 动作结果里除通用字段外的附加信息（出牌提示、牌型候选、踢人对象等）。
static func _extras(result: Dictionary) -> Dictionary:
	var extras: Dictionary = {}
	for key in result.keys():
		if key == "ok" or key == "statusCode" or key == "state" or key == "error":
			continue
		extras[key] = result[key]
	return extras


func _handle_leave(peer: ENetPacketPeer, message: Dictionary) -> void:
	var session: Dictionary = sessions.get(_session_key(peer), {})
	if session.is_empty():
		return
	var body: Dictionary = message.duplicate()
	body["roomCode"] = session["roomCode"]
	body["playerId"] = viewer_id(session)
	var result: Dictionary = game.leave(body)
	var room_code := str(session["roomCode"])
	sessions.erase(_session_key(peer))
	_send(peer, { "t": "left", "ok": true, "hostLeft": bool(result.get("hostLeft", false)) })
	if bool(result.get("hostLeft", false)):
		# 房间已关闭：同房间的其它会话全部失效，等对端自己断开。
		var stale: Array = []
		for other in sessions.values():
			if str(other["roomCode"]) == room_code:
				stale.append(_session_key(other["peer"]))
		for key in stale:
			sessions.erase(key)


func _on_peer_disconnected(peer: ENetPacketPeer) -> void:
	var key := _session_key(peer)
	if not sessions.has(key):
		return
	var session: Dictionary = sessions[key]
	sessions.erase(key)
	var room_code := str(session["roomCode"])
	var player_id := viewer_id(session)
	if game.rooms.has(room_code):
		var room: Room = game.rooms[room_code]
		var role := SpectatorState.resolve_role(room, player_id)
		if role == SpectatorState.ROLE_PLAYER:
			if int(room.connections.get(player_id, -1)) == key:
				room.connections.erase(player_id)
			if bool(RoomMembership.mark_disconnected(room, player_id).get("handled", false)):
				game.broadcast(room)
		elif role == SpectatorState.ROLE_SPECTATOR or role == SpectatorState.ROLE_PENDING_SPECTATOR:
			SpectatorController.disconnect_spectator(room, player_id)
			if role == SpectatorState.ROLE_SPECTATOR:
				game.broadcast(room)
	peer_left.emit(peer.get_instance_id(), player_id)


func _notify_kicked(room_code: String, player_id: String) -> void:
	var targets: Array = []
	for session in sessions.values():
		if str(session.get("roomCode", "")) == room_code and viewer_id(session) == player_id:
			targets.append(session["peer"])
	for peer in targets:
		_send(peer, { "t": "kicked", "message": "你已被主机移出房间" })
		sessions.erase(_session_key(peer))


func _on_room_changed(room: Room) -> void:
	var recipients: Array = []
	for session in sessions.values():
		if str(session["roomCode"]) != room.code:
			continue
		var role := _refresh_session_role(session, room)
		if role == SpectatorState.ROLE_UNKNOWN:
			continue
		if role == SpectatorState.ROLE_SPECTATOR:
			room.spectatorConnections[viewer_id(session)] = _session_key(session["peer"])
		recipients.append(session)
	for session in recipients:
		_send_delta_state(session, room)


func _broadcast_spectate_request(room: Room, request_id: String, spectator_name: String) -> void:
	if room.hostId == null or str(room.hostId) == "":
		return
	var host_id := str(room.hostId)
	var host: Variant = room.players.get(host_id)
	if host == null or bool(host.get("isBot", false)):
		return
	for session in sessions.values():
		if str(session.get("roomCode", "")) != room.code:
			continue
		if viewer_id(session) != host_id:
			continue
		_send(session["peer"], {
			"t": "event", "event": "spectateRequest",
			"data": {"requestId": request_id, "spectatorName": spectator_name},
		})


func _resolve_spectator_result(room_code: String, result: Dictionary) -> void:
	var spectator_id := str(result.get("spectatorId", ""))
	var request_id := str(result.get("requestId", ""))
	if spectator_id.is_empty():
		return
	for key in sessions.keys():
		var session: Dictionary = sessions[key]
		if str(session.get("roomCode", "")) != room_code or viewer_id(session) != spectator_id:
			continue
		if bool(result.get("approved", false)):
			var room: Room = game.rooms.get(room_code)
			if room != null:
				_refresh_session_role(session, room)
				room.spectatorConnections[spectator_id] = int(key)
				sessions[key] = session
				_send(session["peer"], {
					"t": "event", "event": "spectateApproved",
					"data": {
						"requestId": request_id,
						"viewerRole": SpectatorState.ROLE_SPECTATOR,
						"spectatorViewSeat": room.spectator_view_seat(spectator_id),
					},
				})
				_send_full_state(session, State.build_state(room, spectator_id))
			game.broadcast(room)
		else:
			session["viewerRole"] = SpectatorState.ROLE_UNKNOWN
			session["spectator"] = false
			session["spectatorPending"] = false
			session["spectatorBlocked"] = true
			session["requestId"] = ""
			sessions[key] = session
			if bool(result.get("expired", false)):
				_send(session["peer"], {
					"t": "event", "event": "spectateExpired",
					"data": {"requestId": request_id},
				})
			else:
				_send(session["peer"], {
					"t": "event", "event": "spectateDenied",
					"data": {
						"requestId": request_id,
						"retryAfterMs": int(result.get("retryAfterMs", 5 * 60 * 1000)),
					},
				})
		return


func _handle_spectator_events(events: Array) -> void:
	for event in events:
		if typeof(event) != TYPE_DICTIONARY:
			continue
		var room_code := str(event.get("roomCode", ""))
		var spectator_id := str(event.get("spectatorId", ""))
		var request_id := str(event.get("requestId", ""))
		if str(event.get("type", "")) == "approved":
			_resolve_spectator_result(room_code, {
				"approved": true, "requestId": request_id, "spectatorId": spectator_id,
			})
		elif str(event.get("type", "")) == "expired":
			_resolve_spectator_result(room_code, {
				"expired": true, "requestId": request_id, "spectatorId": spectator_id,
			})


func viewer_id(session: Dictionary) -> String:
	return str(session.get("viewerId", session.get("playerId", "")))


func _refresh_session_role(session: Dictionary, room: Room) -> String:
	var role := SpectatorState.resolve_role(room, viewer_id(session))
	session["viewerRole"] = role
	session["spectator"] = role == SpectatorState.ROLE_SPECTATOR
	session["spectatorPending"] = role == SpectatorState.ROLE_PENDING_SPECTATOR
	if role == SpectatorState.ROLE_PLAYER or role == SpectatorState.ROLE_SPECTATOR:
		session["spectatorBlocked"] = false
	return role


func _on_room_event(room: Room, event: String, data: Dictionary) -> void:
	_broadcast_event(room.code, event, data)


func _broadcast_event(room_code: String, event: String, data: Dictionary) -> void:
	for session in sessions.values():
		if str(session["roomCode"]) != room_code:
			continue
		if event != "hostLeft":
			var role := str(session.get("viewerRole", ""))
			if role != SpectatorState.ROLE_PLAYER and role != SpectatorState.ROLE_SPECTATOR:
				continue
		_send(session["peer"], { "t": "event", "event": event, "data": data })


## 给单个会话发全量快照并推进序号（加入、动作回执、resync）。
func _send_full_state(session: Dictionary, state: Dictionary) -> void:
	session["seq"] = int(session.get("seq", 0)) + 1
	session["lastState"] = state
	_send(session["peer"], { "t": "state", "seq": session["seq"], "full": state })


## 与上次快照对比，只下发变化的顶层字段。
func _send_delta_state(session: Dictionary, room: Room) -> void:
	var member_id := viewer_id(session)
	var role := str(session.get("viewerRole", SpectatorState.resolve_role(room, member_id)))
	var state: Dictionary
	if role == SpectatorState.ROLE_PENDING_SPECTATOR:
		state = SpectatorState.pending_snapshot(room, member_id, role)
	elif role == SpectatorState.ROLE_PLAYER or role == SpectatorState.ROLE_SPECTATOR:
		state = State.build_state(room, member_id)
	else:
		return
	var prev: Dictionary = session.get("lastState", {})
	if prev.is_empty():
		_send_full_state(session, state)
		return
	var patch: Dictionary = {}
	for key in state:
		if not prev.has(key) or prev[key] != state[key]:
			patch[key] = state[key]
	if patch.is_empty():
		return
	session["seq"] = int(session.get("seq", 0)) + 1
	session["lastState"] = state
	_send(session["peer"], {
		"t": "state",
		"seq": session["seq"],
		"base": session["seq"] - 1,
		"patch": patch,
	})


func _send(peer: ENetPacketPeer, message: Dictionary, reliable: bool = true) -> void:
	if peer == null or not peer.is_active():
		return
	if reliable:
		peer.send(CHANNEL_RELIABLE, Protocol.encode(message), ENetPacketPeer.FLAG_RELIABLE)
	else:
		peer.send(CHANNEL_VOLATILE, Protocol.encode(message), 0)

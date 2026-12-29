extends Node
## ENet 服务器：把 GameServer 的房间逻辑接到网络。
## 报文协议见 scripts/net/protocol.gd；一个 ENetPeer 对应一个玩家会话。
## 状态按会话缓存上次快照，只下发变化的顶层字段（增量补丁），客户端断档时用 resync 换全量。

const Protocol = preload("res://scripts/net/protocol.gd")
const GameServer = preload("res://scripts/server/game_server.gd")
const RoomMembership = preload("res://scripts/server/room_membership.gd")
const State = preload("res://scripts/room/state.gd")
const Room = preload("res://scripts/room/room.gd")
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
## peer_id -> { "peer": ENetPacketPeer, "playerId": String, "roomCode": String,
##   "seq": int, "lastState": Dictionary }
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
	game.tick()


func _session_key(peer: ENetPacketPeer) -> int:
	return peer.get_instance_id()


func _handle_packet(peer: ENetPacketPeer, message: Dictionary) -> void:
	if message.is_empty():
		return
	match str(message.get("t", "")):
		"join":
			_handle_join(peer, message)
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
		"spectate": message.get("spectate", false),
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
	for key in sessions.keys():
		var other: Dictionary = sessions[key]
		if str(other["playerId"]) == player_id and str(other["roomCode"]) == str(result["roomCode"]):
			sessions.erase(key)
	sessions[_session_key(peer)] = {
		"peer": peer,
		"playerId": player_id,
		"roomCode": str(result["roomCode"]),
		"spectator": bool(result.get("spectator", false)),
		"spectatorPending": bool(result.get("spectatorPending", false)),
		"spectatorBlocked": false,
		"requestId": str(result.get("requestId", "")),
		"seq": 1,
		"lastState": result["state"],
	}
	var room: Room = game.rooms.get(str(result["roomCode"]))
	if room != null:
		if not bool(result.get("spectator", false)):
			room.connections[player_id] = _session_key(peer)
	_send(peer, {
		"t": "joined",
		"roomCode": result["roomCode"],
		"playerId": player_id,
		"sessionToken": result.get("sessionToken", ""),
		"seat": result["seat"],
		"spectator": bool(result.get("spectator", false)),
		"spectatorPending": bool(result.get("spectatorPending", false)),
		"requestId": str(result.get("requestId", "")),
		"seq": 1,
		"state": result["state"],
	})
	if bool(result.get("spectatorPending", false)):
		_broadcast_spectate_request(room, str(result.get("requestId", "")), str(message.get("name", "观众")))
	peer_joined.emit(peer.get_instance_id(), player_id)


func _handle_action(peer: ENetPacketPeer, message: Dictionary) -> void:
	var session: Dictionary = sessions.get(_session_key(peer), {})
	if session.is_empty():
		_send(peer, { "t": "error", "message": "尚未加入房间", "statusCode": 403 })
		return
	var body: Dictionary = message.duplicate()
	body["roomCode"] = session["roomCode"]
	body["playerId"] = session["playerId"]
	body["spectator"] = bool(session.get("spectator", false))
	body["spectatorPending"] = bool(session.get("spectatorPending", false))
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
		_notify_kicked(str(result["kickedId"]))
	if result.has("approved") or result.has("denied"):
		_resolve_spectator_result(str(session["roomCode"]), result)
	var current_session: Dictionary = sessions.get(_session_key(peer), {})
	if action == "enableAiMatch" and bool(result.get("started", false)):
		_mark_room_players_as_spectators(str(session["roomCode"]))
	if action == "setSpectatorView" and bool(result.get("ok", false)):
		var view_room: Room = game.rooms.get(str(session["roomCode"]))
		if view_room != null:
			_send_full_state(current_session if not current_session.is_empty() else session, State.build_state(view_room, str(session["playerId"])))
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
	_send_full_state(session, State.build_state(room, session["playerId"]))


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
	body["playerId"] = session["playerId"]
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
	var player_id := str(session["playerId"])
	if game.rooms.has(room_code):
		var room: Room = game.rooms[room_code]
		if int(room.connections.get(player_id, -1)) == key:
			room.connections.erase(player_id)
		if bool(RoomMembership.mark_disconnected(room, player_id).get("handled", false)):
			game.broadcast(room)
	peer_left.emit(peer.get_instance_id(), player_id)


func _notify_kicked(player_id: String) -> void:
	var targets: Array = []
	for session in sessions.values():
		if str(session["playerId"]) == player_id:
			targets.append(session["peer"])
	for peer in targets:
		_send(peer, { "t": "kicked", "message": "你已被主机移出房间" })
		sessions.erase(_session_key(peer))


func _on_room_changed(room: Room) -> void:
	for session in sessions.values():
		if str(session["roomCode"]) != room.code:
			continue
		if bool(session.get("spectatorPending", false)) or bool(session.get("spectatorBlocked", false)):
			continue
		_send_delta_state(session, room)


func _broadcast_spectate_request(room: Room, request_id: String, spectator_name: String) -> void:
	for session in sessions.values():
		if str(session.get("roomCode", "")) != room.code:
			continue
		if bool(session.get("spectator", false)) or bool(session.get("spectatorPending", false)):
			continue
		var player = room.players.get(str(session.get("playerId", "")))
		if player != null and not bool(player.get("isBot", false)):
			_send(session["peer"], {
				"t": "event", "event": "spectateRequest",
				"data": {"requestId": request_id, "spectatorName": spectator_name},
			})


func _resolve_spectator_result(room_code: String, result: Dictionary) -> void:
	var spectator_id := str(result.get("spectatorId", ""))
	if spectator_id.is_empty():
		return
	for key in sessions.keys():
		var session: Dictionary = sessions[key]
		if str(session.get("roomCode", "")) != room_code or str(session.get("playerId", "")) != spectator_id:
			continue
		if bool(result.get("approved", false)):
			session["spectatorPending"] = false
			session["spectator"] = true
			sessions[key] = session
			var room: Room = game.rooms.get(room_code)
			if room != null:
				_send_full_state(session, State.build_state(room, spectator_id))
			_send(session["peer"], {"t": "event", "event": "spectateApproved", "data": {}})
		else:
			session["spectatorPending"] = false
			session["spectatorBlocked"] = true
			sessions[key] = session
			_send(session["peer"], {
				"t": "event", "event": "spectateDenied",
				"data": {"retryAfterMs": 5 * 60 * 1000},
			})
		return


func _mark_room_players_as_spectators(room_code: String) -> void:
	for key in sessions.keys():
		var session: Dictionary = sessions[key]
		if str(session.get("roomCode", "")) != room_code:
			continue
		session["spectator"] = true
		session["spectatorPending"] = false
		sessions[key] = session


func _on_room_event(room: Room, event: String, data: Dictionary) -> void:
	_broadcast_event(room.code, event, data)


func _broadcast_event(room_code: String, event: String, data: Dictionary) -> void:
	for session in sessions.values():
		if str(session["roomCode"]) != room_code:
			continue
		_send(session["peer"], { "t": "event", "event": event, "data": data })


## 给单个会话发全量快照并推进序号（加入、动作回执、resync）。
func _send_full_state(session: Dictionary, state: Dictionary) -> void:
	session["seq"] = int(session.get("seq", 0)) + 1
	session["lastState"] = state
	_send(session["peer"], { "t": "state", "seq": session["seq"], "full": state })


## 与上次快照对比，只下发变化的顶层字段。
func _send_delta_state(session: Dictionary, room: Room) -> void:
	var state := State.build_state(room, session["playerId"])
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

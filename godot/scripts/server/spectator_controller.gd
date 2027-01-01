extends RefCounted
## 观战业务控制器：申请、审批、冷却、过期、退出、观看席位与玩家离座观战。
## 只通过鸭子类型访问 Room 字段，不 preload room.gd，避免 Room -> Controller 循环依赖。

const SpectatorState = preload("res://scripts/room/spectator_state.gd")

const REQUEST_TTL_MS := 2 * 60 * 1000
const DENY_COOLDOWN_MS := 5 * 60 * 1000
const POLICY_OPEN := SpectatorState.POLICY_OPEN
const POLICY_HOST_ONLY := SpectatorState.POLICY_HOST_ONLY
const POLICY_DISABLED := SpectatorState.POLICY_DISABLED


static func policy_of(room) -> String:
	return SpectatorState.normalize_policy(room.spectatorPolicy)


static func request_access(room, spectator_id: String, now: int = -1) -> Dictionary:
	if room == null or spectator_id == "":
		return _error("观战身份无效", 400)
	var current := _now(room, now)
	var role := SpectatorState.resolve_role(room, spectator_id)
	if role == SpectatorState.ROLE_SPECTATOR:
		return {
			"ok": true, "spectator": true, "spectatorPending": false,
			"approved": true, "requestId": "",
			"spectatorId": spectator_id, "viewerRole": SpectatorState.ROLE_SPECTATOR,
			"spectatorViewSeat": room.spectator_view_seat(spectator_id),
		}
	if role == SpectatorState.ROLE_PLAYER:
		return _error("你已在房内，不需要申请观战", 409)
	if not bool(room.is_pure_ai_match()) and policy_of(room) == POLICY_DISABLED:
		return _error("房主已关闭观战", 403)
	var existing := SpectatorState.find_request(room, spectator_id)
	if not existing.is_empty() and int(existing.get("expiresAt", 0)) > current:
		return _pending_result(existing)
	_expire_request_if_needed(room, spectator_id, current)
	var denied_until := int(room.spectatorDeniedUntil.get(spectator_id, 0))
	if not bool(room.is_pure_ai_match()) and denied_until > current:
		return _error("观战申请被拒绝，请在 %d 秒后重试" % int(ceil(float(denied_until - current) / 1000.0)), 429)
	if bool(room.is_pure_ai_match()) or policy_of(room) == POLICY_OPEN or _should_auto_approve_host_only(room):
		approve_spectator(room, spectator_id)
		room.spectatorDeniedUntil.erase(spectator_id)
		return {
			"ok": true, "spectator": true, "spectatorPending": false,
			"approved": true, "requestId": "",
			"spectatorId": spectator_id, "viewerRole": SpectatorState.ROLE_SPECTATOR,
			"spectatorViewSeat": room.spectator_view_seat(spectator_id),
		}
	var request_id: String = room.next_spectator_request_id()
	var request := {
		"requestId": request_id,
		"spectatorId": spectator_id,
		"createdAt": current,
		"expiresAt": current + REQUEST_TTL_MS,
		"status": "pending",
	}
	room.spectatorRequests[request_id] = request
	return _pending_result(request)


static func resolve_request(room, request_id: String, actor_id: String, approved: bool, now: int = -1) -> Dictionary:
	if room == null:
		return _error("房间不存在", 404)
	if request_id == "" or not room.spectatorRequests.has(request_id):
		return _error("观战申请已失效或不存在", 404)
	var request: Dictionary = room.spectatorRequests[request_id]
	var current := _now(room, now)
	if int(request.get("expiresAt", 0)) <= current:
		var expired_id := str(request.get("spectatorId", ""))
		room.spectatorRequests.erase(request_id)
		room.spectatorProfiles.erase(expired_id)
		return {
			"ok": false, "statusCode": 410, "error": "观战申请已过期",
			"expired": true, "requestId": request_id, "spectatorId": expired_id,
		}
	if not _can_decide(room, actor_id):
		return _error("只有在线真人房主可以审批观战申请", 403)
	if not approved:
		var denied_id := str(request.get("spectatorId", ""))
		room.spectatorRequests.erase(request_id)
		room.spectatorProfiles.erase(denied_id)
		room.spectatorDeniedUntil[denied_id] = current + DENY_COOLDOWN_MS
		return {
			"ok": true, "denied": true, "requestId": request_id,
			"spectatorId": denied_id, "retryAfterMs": DENY_COOLDOWN_MS,
		}
	var accepted_id := str(request.get("spectatorId", ""))
	room.spectatorRequests.erase(request_id)
	approve_spectator(room, accepted_id)
	return {
		"ok": true, "approved": true, "requestId": request_id,
		"spectatorId": accepted_id, "spectatorViewSeat": room.spectator_view_seat(accepted_id),
		"viewerRole": SpectatorState.ROLE_SPECTATOR,
	}


static func maintenance(room, now: int = -1) -> Array:
	var events: Array = []
	if room == null:
		return events
	var current := _now(room, now)
	for request_id in room.spectatorRequests.keys():
		var request: Dictionary = room.spectatorRequests.get(request_id, {})
		if request.is_empty():
			continue
		var spectator_id := str(request.get("spectatorId", ""))
		if int(request.get("expiresAt", 0)) > current:
			if policy_of(room) == POLICY_OPEN or bool(room.is_pure_ai_match()) or (policy_of(room) == POLICY_HOST_ONLY and _host_auto_approval_ready(room)):
				room.spectatorRequests.erase(request_id)
				approve_spectator(room, spectator_id)
				events.append({
					"type": "approved", "requestId": str(request_id),
					"spectatorId": spectator_id, "auto": true,
				})
			continue
		room.spectatorRequests.erase(request_id)
		room.spectatorProfiles.erase(spectator_id)
		events.append({
			"type": "expired", "requestId": str(request_id),
			"spectatorId": spectator_id,
		})
	return events


static func disconnect_spectator(room, spectator_id: String) -> Dictionary:
	if room == null or spectator_id == "":
		return {}
	var role := SpectatorState.resolve_role(room, spectator_id)
	if role == SpectatorState.ROLE_PENDING_SPECTATOR:
		var request := SpectatorState.find_request(room, spectator_id)
		var request_id := str(request.get("requestId", ""))
		room.spectatorRequests.erase(request_id)
		room.spectatorProfiles.erase(spectator_id)
		return { "role": role, "requestId": request_id, "removedPending": true }
	if role == SpectatorState.ROLE_SPECTATOR:
		room.spectatorConnections.erase(spectator_id)
		return { "role": role, "keptApproval": true }
	return {}


static func leave_spectator(room, spectator_id: String) -> Dictionary:
	if room == null or spectator_id == "":
		return { "ok": true, "handled": false }
	var role := SpectatorState.resolve_role(room, spectator_id)
	if role == SpectatorState.ROLE_PLAYER or role == SpectatorState.ROLE_UNKNOWN:
		return { "ok": true, "handled": false }
	var request := SpectatorState.find_request(room, spectator_id)
	var request_id := str(request.get("requestId", ""))
	room.spectatorIds.erase(spectator_id)
	room.spectatorProfiles.erase(spectator_id)
	room.spectatorViews.erase(spectator_id)
	room.spectatorConnections.erase(spectator_id)
	room.spectatorRequests.erase(request_id)
	return {
		"ok": true, "handled": true, "room": room, "roomCode": room.code,
		"playerId": spectator_id, "seat": -1, "hostLeft": false,
		"emptied": false, "removeRoom": false, "requestId": request_id,
		"role": role, "hostName": "", "clearAutoRestart": false,
		"clearAutoPlayPreview": false, "clearAllAutoPlay": false,
		"clearBotTimer": false,
	}


static func set_view(room, spectator_id: String, seat: int) -> Dictionary:
	if room == null or not room.spectatorIds.has(spectator_id):
		return _error("只有已获准的观众可以切换观看视角", 403)
	if seat < 0 or seat >= room.seats.size() or room.seats[seat] == null or str(room.seats[seat]) == "":
		return _error("观看席位不存在", 400)
	room.spectatorViews[spectator_id] = seat
	return { "ok": true, "spectatorId": spectator_id, "spectatorViewSeat": seat }


static func leave_seat_to_spectate(room, viewer_id: String) -> Dictionary:
	if room == null or viewer_id == "":
		return _error("玩家身份无效", 400)
	if room.phase != "waiting":
		return _error("只能在对局开始前离座观战", 409)
	if room.hostId != null and str(room.hostId) == viewer_id:
		return _error("房主不能离座观战；请直接退出房间", 403)
	var player: Variant = room.players.get(viewer_id)
	if player == null or bool(player.get("isBot", false)):
		return _error("只有等待中的真人类玩家可以离座观战", 403)
	var seat := int(player.get("seat", -1))
	if seat < 0 or seat >= room.seats.size() or str(room.seats[seat]) != viewer_id:
		return _error("玩家座位状态无效", 409)
	room.seats[seat] = null
	room.players.erase(viewer_id)
	room.connections.erase(viewer_id)
	room.openHandSeats.erase(seat)
	room.doubleCardSeats.erase(seat)
	room.autoPlaySeats.erase(seat)
	room.keepAutoPlaySeats.erase(seat)
	room.spectatorIds[viewer_id] = true
	_save_player_profile(room, viewer_id, player)
	room.spectatorViews[viewer_id] = _default_seat(room, seat)
	room.spectatorRequests.erase(SpectatorState.request_id_for(room, viewer_id))
	room.push_history("%s 离座观战" % str(player.get("name", "玩家")))
	return {
		"ok": true, "viewerRole": SpectatorState.ROLE_SPECTATOR,
		"spectator": true, "spectatorPending": false,
		"spectatorViewSeat": room.spectator_view_seat(viewer_id),
		"seat": seat,
	}


static func set_policy(room, viewer_id: String, value) -> Dictionary:
	if room == null:
		return _error("房间不存在", 404)
	if not SpectatorState.can_set_spectator_policy(room, viewer_id):
		return _error("只有房主可在等待或结算阶段修改观战策略", 403)
	var policy := SpectatorState.normalize_policy(value)
	if not (str(value) in SpectatorState.POLICIES):
		return _error("观战策略无效", 400)
	room.spectatorPolicy = policy
	return { "ok": true, "spectatorPolicy": policy }


static func enable_ai_match(room, level: String) -> Dictionary:
	if room == null:
		return _error("房间不存在", 404)
	var current_players: Array = []
	for player_id in room.players:
		var id := str(player_id)
		var player: Dictionary = room.players[id]
		if bool(player.get("isBot", false)):
			continue
		current_players.append(id)
		_save_player_profile(room, id, player)
		room.spectatorIds[id] = true
		room.spectatorViews[id] = _default_seat(room)
		room.spectatorConnections.erase(id)
		room.spectatorRequests.erase(SpectatorState.request_id_for(room, id))
	room.aiOnlyMode = true
	return { "ok": true, "aiLevel": level, "spectatorIds": current_players }


static func prune_player_records(room, player_id: String) -> void:
	if room == null or player_id == "":
		return
	room.spectatorIds.erase(player_id)
	room.spectatorProfiles.erase(player_id)
	room.spectatorViews.erase(player_id)
	room.spectatorConnections.erase(player_id)
	room.spectatorDeniedUntil.erase(player_id)
	room.spectatorRequests.erase(SpectatorState.request_id_for(room, player_id))


static func clear_all(room) -> void:
	if room == null:
		return
	room.spectatorIds.clear()
	room.spectatorProfiles.clear()
	room.spectatorViews.clear()
	room.spectatorRequests.clear()
	room.spectatorDeniedUntil.clear()
	room.spectatorConnections.clear()


static func approve_spectator(room, spectator_id: String) -> void:
	room.spectatorRequests.erase(SpectatorState.request_id_for(room, spectator_id))
	room.spectatorIds[spectator_id] = true
	room.spectatorViews[spectator_id] = _default_seat(room)
	room.lastActivityAt = _now(room, -1)


static func default_view_seat(room) -> int:
	return _default_seat(room)


static func _pending_result(request: Dictionary) -> Dictionary:
	var request_id := str(request.get("requestId", ""))
	return {
		"ok": true, "spectator": true, "spectatorPending": true,
		"requestId": request_id,
		"spectatorId": str(request.get("spectatorId", "")),
		"spectatorRequestId": request_id,
		"viewerRole": SpectatorState.ROLE_PENDING_SPECTATOR,
	}


static func _should_auto_approve_host_only(room) -> bool:
	if policy_of(room) != POLICY_HOST_ONLY:
		return false
	return _host_auto_approval_ready(room)


static func _host_auto_approval_ready(room) -> bool:
	if room.hostId == null or str(room.hostId) == "":
		return true
	var host: Variant = room.players.get(str(room.hostId))
	if host == null or bool(host.get("isBot", false)):
		return true
	return not bool(host.get("connected", true))


static func _can_decide(room, actor_id: String) -> bool:
	if actor_id == "" or policy_of(room) != POLICY_HOST_ONLY:
		return false
	if SpectatorState.resolve_role(room, actor_id) != SpectatorState.ROLE_PLAYER:
		return false
	if room.hostId == null or str(room.hostId) != actor_id:
		return false
	var actor: Variant = room.players.get(actor_id)
	return actor != null and not bool(actor.get("isBot", false)) and bool(actor.get("connected", true))


static func _default_seat(room, avoid_seat: int = -1) -> int:
	if room.hostId != null:
		var host_seat: int = room.seat_of(room.hostId)
		if host_seat >= 0 and host_seat != avoid_seat:
			return host_seat
	for seat in range(room.seats.size()):
		if seat == avoid_seat:
			continue
		if room.seats[seat] != null and str(room.seats[seat]) != "":
			return seat
	for seat in range(room.seats.size()):
		if room.seats[seat] != null and str(room.seats[seat]) != "":
			return seat
	return -1


static func _expire_request_if_needed(room, spectator_id: String, now: int) -> void:
	var request := SpectatorState.find_request(room, spectator_id)
	if request.is_empty() or int(request.get("expiresAt", 0)) > now:
		return
	room.spectatorRequests.erase(str(request.get("requestId", "")))
	room.spectatorProfiles.erase(spectator_id)


static func _save_player_profile(room, id: String, player: Dictionary) -> void:
	room.spectatorProfiles[id] = {
		"name": str(player.get("name", "观众")),
		"avatar": str(player.get("avatar", "")),
	}


static func _now(room, now: int) -> int:
	if now >= 0:
		return now
	return int(room.now_ms())


static func _error(message: String, status_code: int = 400) -> Dictionary:
	return { "ok": false, "statusCode": status_code, "error": message }

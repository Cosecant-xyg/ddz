extends RefCounted
## 观战角色与只读快照规则：只读取 Room，不修改房间状态。
## 角色优先级固定为：已批准观众 > 待审批申请者 > 房内玩家 > 未知。

const ROLE_PLAYER := "player"
const ROLE_SPECTATOR := "spectator"
const ROLE_PENDING_SPECTATOR := "pending_spectator"
const ROLE_UNKNOWN := "unknown"

const POLICY_OPEN := "open"
const POLICY_HOST_ONLY := "host_only"
const POLICY_DISABLED := "disabled"
const POLICIES: Array = [POLICY_OPEN, POLICY_HOST_ONLY, POLICY_DISABLED]


static func normalize_policy(value) -> String:
	var policy := str(value) if value != null else POLICY_HOST_ONLY
	return policy if POLICIES.has(policy) else POLICY_HOST_ONLY


static func resolve_role(room, viewer_id, explicit_role: String = "") -> String:
	if room == null or viewer_id == null or str(viewer_id) == "":
		return ROLE_UNKNOWN
	var id := str(viewer_id)
	if room.spectatorIds.has(id):
		return ROLE_SPECTATOR
	if not find_request(room, id).is_empty():
		return ROLE_PENDING_SPECTATOR
	var explicit := str(explicit_role) if explicit_role != null else ""
	if room.players.has(id) and explicit != ROLE_SPECTATOR:
		return ROLE_PLAYER
	return ROLE_UNKNOWN


## 只统计在线、已获准的观众。视角与资料分开，切换视角时不重发头像。
static func presence(room, include_profiles: bool) -> Dictionary:
	var profiles: Array = []
	var seats: Array = []
	var count := 0
	for id in room.spectatorConnections:
		if not room.spectatorIds.has(id):
			continue
		count += 1
		if include_profiles:
			profiles.append(room.spectatorProfiles.get(id, {"name": "观众", "avatar": ""}).duplicate())
			seats.append(room.spectator_view_seat(str(id)))
	return {"count": count, "profiles": profiles, "seats": seats}


static func find_request(room, spectator_id: String) -> Dictionary:
	if room == null or spectator_id == "":
		return {}
	for request_id in room.spectatorRequests.keys():
		var request: Variant = room.spectatorRequests.get(request_id, {})
		if typeof(request) == TYPE_DICTIONARY and str(request.get("spectatorId", "")) == spectator_id:
			var result: Dictionary = request.duplicate(true)
			result["requestId"] = str(request_id)
			return result
	return {}


static func request_id_for(room, spectator_id: String) -> String:
	return str(find_request(room, spectator_id).get("requestId", ""))


static func can_set_spectator_policy(room, viewer_id) -> bool:
	if room == null or viewer_id == null or str(viewer_id) == "":
		return false
	var id := str(viewer_id)
	var player: Variant = room.players.get(id)
	return resolve_role(room, id) == ROLE_PLAYER \
		and player != null \
		and not bool(player.get("isBot", false)) \
		and room.hostId != null and str(room.hostId) == id \
		and room.phase in ["waiting", "ended"]


static func can_leave_seat_to_spectate(room, viewer_id) -> bool:
	if room == null or viewer_id == null or str(viewer_id) == "":
		return false
	var id := str(viewer_id)
	var player: Variant = room.players.get(id)
	return player != null \
		and not bool(player.get("isBot", false)) \
		and room.phase == "waiting" \
		and (room.hostId == null or str(room.hostId) != id) \
		and resolve_role(room, id) == ROLE_PLAYER


## 待审批/未知角色只返回轻量公开信息，避免泄露出牌数据、聊天和牌谱增量。
static func pending_snapshot(room, viewer_id, role: String) -> Dictionary:
	var mode: Dictionary = room.mode_of()
	var request := find_request(room, str(viewer_id)) if role == ROLE_PENDING_SPECTATOR else {}
	var required := int(mode.get("playerCount", 0))
	var occupied := 0
	for seat_id in room.seats:
		if seat_id != null and str(seat_id) != "":
			occupied += 1
	return {
		"roomCode": room.code,
		"roomScope": room.scope,
		"houseId": room.houseId,
		"hostId": room.hostId,
		"isHost": false,
		"viewerId": viewer_id,
		"viewerSeat": -1,
		"viewerRole": role,
		"isSpectator": false,
		"spectatorPending": role == ROLE_PENDING_SPECTATOR,
		"spectatorPolicy": normalize_policy(room.spectatorPolicy),
		"spectatorRequestId": str(request.get("requestId", "")),
		"spectatorRequest": {
			"requestId": str(request.get("requestId", "")),
			"createdAt": int(request.get("createdAt", 0)),
			"expiresAt": int(request.get("expiresAt", 0)),
			"status": "pending" if not request.is_empty() else "unknown",
		},
		"mode": {
			"id": str(mode.get("id", room.modeId)),
			"name": str(mode.get("name", "")),
			"playerCount": required,
		},
		"phase": room.phase,
		"round": room.round,
		"playerCount": occupied,
		"requiredPlayerCount": required,
		"isPureAiMatch": room.is_pure_ai_match(),
		"aiOnlyMode": room.aiOnlyMode,
		"canChat": false,
		"canSendGift": false,
		"canChangeAvatar": false,
		"canSetShowHandToSpectators": false,
		"yourShowHandToSpectators": false,
		"canLeaveSeatToSpectate": false,
		"canSetSpectatorPolicy": false,
		"canEditTestConfig": false,
		"canStart": false,
		"canRestart": false,
		"canManageRoom": false,
		"canToggleReady": false,
		"canSwitchSeat": false,
		"canDeclareOpenHand": false,
		"canUseDoubleCard": false,
		"canAutoPlay": false,
		"canKeepAutoPlay": false,
		"yourReady": false,
		"yourDoubleCard": false,
		"yourOpenHand": false,
		"yourAutoPlay": false,
		"yourKeepAutoPlay": false,
		"autoPlayPreview": null,
		"debugHands": [],
		"spectatorHands": [],
		"yourHand": [],
		"chatMessages": [],
		"history": [],
		"historyReset": true,
		"historySeq": room.historySeq,
		"socialGiftItems": [],
	}


static func is_player_role(role: String) -> bool:
	return str(role) == ROLE_PLAYER


static func is_approved_spectator(role: String) -> bool:
	return str(role) == ROLE_SPECTATOR

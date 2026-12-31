extends RefCounted
## 房间成员协调：统一处理身份归一化、入座、重连、离开与断线标记。
## 本模块只修改 Room 的成员字段，不依赖 ENet、UI、服务器计时器或广播。

const Room = preload("res://scripts/room/room.gd")
const Util = preload("res://scripts/core/util.gd")
const SpectatorController = preload("res://scripts/server/spectator_controller.gd")

const ROOM_CODE_ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"


static func generate_session_token() -> String:
	var crypto := Crypto.new()
	return crypto.generate_random_bytes(32).hex_encode()


static func generate_room_code() -> String:
	var code := ""
	for _index in 6:
		code += ROOM_CODE_ALPHABET[int(floor(randf() * ROOM_CODE_ALPHABET.length()))]
	return code


static func normalize_room_code(input) -> String:
	var text := str(input if input != null else "").strip_edges().to_upper()
	var cleaned := ""
	for index in text.length():
		var code_point: int = text.unicode_at(index)
		var is_digit := code_point >= 48 and code_point <= 57
		var is_upper := code_point >= 65 and code_point <= 90
		if is_digit or is_upper:
			cleaned += String.chr(code_point)
	return cleaned.substr(0, 8)


static func normalize_name(input) -> String:
	var text := str(input if input != null else "").strip_edges()
	while text.contains("  "):
		text = text.replace("  ", " ")
	if text == "":
		return "玩家"
	return text.substr(0, 16)


static func normalize_player_id(input) -> String:
	var text := str(input if input != null else "").strip_edges()
	if text != "":
		return text
	return "p-%d-%d" % [Room.now_ms(), int(floor(randf() * 1000000.0))]


static func _non_negative_resource(value) -> int:
	if not Util.is_number(value) or not is_finite(float(value)):
		return 0
	return maxi(0, int(value))


## 将玩家加入现有房间。成功时直接完成座位、玩家和房间历史变更。
## 返回 clearAutoRestart=true 表示调用方需要取消服务端已安排的自动重开。
static func join(
	room: Room,
	player_id: String,
	name: String,
	debug: bool = false,
	debug_specified: bool = false,
	now: int = -1,
	session_token: String = "",
	enforce_session: bool = false,
	charm = 0,
	beans = 0,
) -> Dictionary:
	if room.kickedIds.has(player_id):
		return { "ok": false, "statusCode": 403, "error": "你已被主机移出该房间，不能再次加入" }

	var timestamp := Room.now_ms() if now < 0 else now
	var is_first_host: bool = room.hostId == null or room.hostId == ""
	var existing = room.players.get(player_id)
	if existing != null and enforce_session:
		var expected_token := str(existing.get("sessionToken", ""))
		if expected_token == "" or session_token == "" or session_token != expected_token:
			return { "ok": false, "statusCode": 403, "error": "会话凭据无效，请重新加入房间" }
	var joined_while_ended := room.phase == "ended"
	var clear_auto_restart := false
	var seat := -1

	if existing == null:
		if room.phase != "waiting" and room.phase != "ended":
			return { "ok": false, "statusCode": 409, "error": "对局进行中，不能加入新玩家；请等待本局结束" }
		seat = room.seats.find(null)
		if seat == -1:
			for index in room.seats.size():
				var candidate_id = room.seats[index]
				if candidate_id == null or candidate_id == "":
					continue
				var candidate = room.players.get(candidate_id)
				if candidate != null and not bool(candidate.get("connected", false)):
					seat = index
					break
		if seat == -1:
			return {
				"ok": false,
				"statusCode": 409,
				"error": "房间已满；请主机先在“房间管理”中删除一个 AI 或踢出一名玩家",
			}

		var replaced_id = room.seats[seat]
		if replaced_id != null and replaced_id != "":
			room.players.erase(replaced_id)
			room.connections.erase(replaced_id)
			SpectatorController.prune_player_records(room, str(replaced_id))
		room.seats[seat] = player_id
		room.players[player_id] = {
			"id": player_id,
			"sessionToken": generate_session_token(),
			"name": name,
			"seat": seat,
			"connected": true,
			"ready": true,
			"isDebug": debug,
			"isDemonPrincess": is_first_host,
			"showHandToSpectators": false,
			"score": Room.INITIAL_SCORE,
			"charm": _non_negative_resource(charm),
			"beans": _non_negative_resource(beans),
			"joinedAt": timestamp,
		}
		if room.hostId == null or room.hostId == "":
			room.hostId = player_id
		clear_auto_restart = joined_while_ended
		room.push_history("%s 加入了房间%s" % [name, "（下一局开始前）" if joined_while_ended else ""])
	else:
		existing["name"] = name
		existing["connected"] = true
		if room.phase == "waiting" or room.phase == "ended":
			existing["ready"] = true
		if debug_specified:
			existing["isDebug"] = debug
		if not Util.is_number(existing.get("score")):
			existing["score"] = Room.INITIAL_SCORE
		if not existing.has("joinedAt"):
			existing["joinedAt"] = timestamp
		if not existing.has("isDemonPrincess"):
			existing["isDemonPrincess"] = is_first_host or room.hostId == player_id
		if not existing.has("showHandToSpectators"):
			existing["showHandToSpectators"] = false
		# 资源以服务端当前权威值为准，重连时只补缺失/非法字段，不用客户端旧值覆盖。
		if not existing.has("charm") or not Util.is_number(existing.get("charm")):
			existing["charm"] = _non_negative_resource(charm)
		else:
			existing["charm"] = _non_negative_resource(existing.get("charm"))
		if not existing.has("beans") or not Util.is_number(existing.get("beans")):
			existing["beans"] = _non_negative_resource(beans)
		else:
			existing["beans"] = _non_negative_resource(existing.get("beans"))
		if room.hostId == null or room.hostId == "":
			room.hostId = player_id
		seat = int(existing["seat"])
		room.push_history("%s 回来了" % name)

	# 玩家重新入座时，移除该身份的旧观战资格与申请，避免角色冲突。
	SpectatorController.prune_player_records(room, player_id)
	# 每次加入都视为新的客户端会话，历史必须全量重发。
	room.historyCursors.erase(player_id)
	return {
		"ok": true,
		"seat": seat,
		"reconnected": existing != null,
		"sessionToken": str(room.players[player_id].get("sessionToken", "")),
		"clearAutoRestart": clear_auto_restart,
	}


## 将玩家从成员状态中移除。房间字典、计时器和广播由 GameServer 门面处理。
static func leave(room: Room, player_id: String) -> Dictionary:
	var player = room.players.get(player_id)
	if player == null:
		return { "handled": false }

	var seat := int(player["seat"])
	var was_waiting := room.phase == "waiting"
	var name := str(player["name"])
	if room.hostId == player_id:
		room.push_history("%s（主机）退出，房间关闭" % name)
		room.seats = Util.filled(room.seats.size(), null)
		room.players.clear()
		room.connections.clear()
		SpectatorController.clear_all(room)
		return {
			"handled": true,
			"seat": seat,
			"hostLeft": true,
			"hostName": name,
			"emptied": true,
		}

	if not was_waiting:
		room.reset_to_waiting()
		room.push_history("%s 退出房间，本局结束，房间回到等待" % name)
	else:
		room.push_history("%s 退出了房间" % name)

	if seat >= 0 and seat < room.seats.size():
		room.seats[seat] = null
	room.players.erase(player_id)
	room.connections.erase(player_id)
	SpectatorController.prune_player_records(room, player_id)
	return {
		"handled": true,
		"seat": seat,
		"hostLeft": false,
		"emptied": room.player_count() == 0,
	}


## 断线只把成员标记为离线并保留座位，供原玩家重连或新玩家替换。
static func mark_disconnected(room: Room, player_id: String) -> Dictionary:
	var player = room.players.get(player_id)
	if player == null:
		return { "handled": false }
	if not bool(player.get("connected", false)):
		return { "handled": false, "alreadyDisconnected": true }
	player["connected"] = false
	room.push_history("%s 断线了" % str(player["name"]))
	return { "handled": true, "seat": int(player["seat"]) }

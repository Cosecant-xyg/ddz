extends RefCounted
## 房间管理用例：换座、主机移人、测试配置、补 AI 与开局校验。
## 只修改 Room 成员/配置字段，并返回结构化结果；状态快照和动作路由由 Actions 负责。

const Modes = preload("res://scripts/core/modes.gd")
const AvatarPreference = preload("res://scripts/core/avatar_preference.gd")
const Room = preload("res://scripts/room/room.gd")
const Seats = preload("res://scripts/core/seats.gd")
const StateAbilities = preload("res://scripts/room/state_abilities.gd")


static func _error(message: String, status_code: int = 400, extra: Dictionary = {}) -> Dictionary:
	var result := { "ok": false, "statusCode": status_code, "error": message }
	for key in extra.keys():
		result[key] = extra[key]
	return result


static func _ok(extra: Dictionary = {}) -> Dictionary:
	var result := { "ok": true, "statusCode": 200 }
	for key in extra.keys():
		result[key] = extra[key]
	return result


static func _int_or(value, fallback: int = -1) -> int:
	if typeof(value) == TYPE_INT:
		return value
	if typeof(value) == TYPE_FLOAT:
		return int(value)
	if typeof(value) == TYPE_STRING and value.is_valid_int():
		return int(value)
	return fallback


static func can_edit_membership(room: Room) -> bool:
	return room.phase == "waiting" or room.phase == "ended"


static func move_self(room: Room, player_id: String, player: Dictionary, body: Dictionary) -> Dictionary:
	if not can_edit_membership(room):
		return _error("只能在对局开始前或下一局发牌前换座", 409)
	if bool(player.get("isBot", false)):
		return _error("机器人不能自己换座", 403)
	var target_seat := _int_or(body.get("targetSeat"))
	var target_player = Seats.player_at(room, target_seat)
	var seat_error
	if target_player == null:
		seat_error = Seats.move_to_empty(room, int(player["seat"]), target_seat)
	else:
		seat_error = Seats.swap_seats(room, int(player["seat"]), target_seat)
	if seat_error != null:
		return _error(str(seat_error))
	room.turnSeat = null
	if target_player == null:
		room.push_history("%s 换到第 %d 号座位" % [str(player["name"]), target_seat + 1])
	else:
		room.push_history("%s 与 %s 交换了座位" % [
			str(player["name"]),
			str(target_player.get("name", "第 %d 号座位" % (target_seat + 1))),
		])
	return _ok()


static func move_seat(room: Room, player_id: String, body: Dictionary) -> Dictionary:
	if room.hostId != player_id:
		return _error("只有主机可以调整座位", 403)
	if not can_edit_membership(room):
		return _error("只能在对局开始前或下一局发牌前调整座位", 409)
	var from_seat := _int_or(body.get("fromSeat"))
	var target_seat := _int_or(body.get("targetSeat"))
	var swap: bool = body.get("swap", false) == true
	var seat_error = Seats.swap_seats(room, from_seat, target_seat) if swap else Seats.move_to_empty(room, from_seat, target_seat)
	if seat_error != null:
		return _error(str(seat_error))
	room.turnSeat = null
	room.push_history("主机调整座位：%d 号与 %d 号%s" % [
		from_seat + 1,
		target_seat + 1,
		"交换" if swap else "移动",
	])
	return _ok()


## AI 昵称由系统随机生成；保留旧动作路由以兼容旧客户端，但服务端始终拒绝修改。
static func rename_bot(_room: Room, _player_id: String, _body: Dictionary) -> Dictionary:
	return _error("AI 名字由系统随机生成，不能修改", 403)


static func kick(room: Room, player_id: String, player_seat: int, body: Dictionary) -> Dictionary:
	if room.hostId != player_id:
		return _error("只有主机可以移除玩家", 403)
	if not can_edit_membership(room):
		return _error("只能在对局开始前或下一局发牌前移除玩家", 409)
	var target_seat := _int_or(body.get("seat"))
	if target_seat == player_seat:
		return _error("不能移除自己；关闭房间请点“退出房间”")
	var target_id = room.seats[target_seat] if Seats.in_range(room, target_seat) else null
	var target_player = room.players.get(target_id) if (target_id != null and target_id != "") else null
	if target_player == null:
		return _error("这个座位没有人", 404)
	var target_name := str(target_player["name"])
	var is_bot := bool(target_player.get("isBot", false))
	Seats.clear_seat(room, target_seat)
	if not is_bot and target_id != null:
		room.kickedIds[target_id] = true
	room.turnSeat = null
	room.push_history("主机移除了 %s%s" % [target_name, "（AI）" if is_bot else ""])
	return _ok({ "kickedId": target_id, "kickedName": target_name })


static func set_test_config(room: Room, player_id: String, body: Dictionary) -> Dictionary:
	if not room.testMode:
		return _error("当前房间不是测试模式", 409)
	if room.hostId != player_id:
		return _error("只有主机可以修改测试配置", 403)
	if not can_edit_membership(room):
		return _error("只能在对局开始前修改测试配置", 409)
	var input: Dictionary = body.get("config", body)
	var normalized := Modes.normalize_test_config(input, Modes.get_mode_config(room.modeId))
	if normalized["error"] != null:
		return _error(str(normalized["error"]))
	room.testConfig = normalized["config"]
	room.push_history("主机设置测试模式：%s" % Modes.test_config_summary(room.testConfig))
	return _ok()


static func add_bots(room: Room, level: String = "classic") -> Dictionary:
	if level not in ["classic", "advanced", "third", "fourth", "fourthSharp", "fourthSharpLead", "fourthTeamFollow"]:
		return _error("未知 AI 策略", 400)
	if not can_edit_membership(room):
		return _error("只有等待开局或下一局发牌前才能添加 AI", 409)
	var added: int = room.add_simulated_users(level)
	if added == 0:
		return _error("房间已经满了", 409)
	return _ok({ "added": added })


static func enable_ai_match(room: Room, player_id: String, level: String) -> Dictionary:
	if room.hostId != player_id:
		return _error("只有房主可以开启纯 AI 对局", 403)
	return room.enable_ai_match(level)


## 非房主在等待/结束阶段切换准备；取消准备时要求调用方清理自动重开。
static func set_ready(room: Room, player_id: String, body: Dictionary) -> Dictionary:
	if not can_edit_membership(room):
		return _error("只能在对局开始前或下一局发牌前准备", 409)
	if room.hostId == player_id:
		return _error("房主无需准备", 403)
	var player = room.players.get(player_id)
	if player == null:
		return _error("玩家未在房间内", 403)
	if bool(player.get("isBot", false)):
		return _error("机器人无需手动准备", 403)
	var current := bool(player.get("ready", true))
	var ready := not current
	if body.has("ready"):
		if typeof(body.get("ready")) != TYPE_BOOL:
			return _error("准备状态必须是布尔值", 400)
		ready = bool(body.get("ready"))
	if current != ready:
		player["ready"] = ready
		room.push_history("%s %s" % [str(player.get("name", "玩家")), "已准备" if ready else "取消准备"])
	return _ok({ "ready": ready, "clearAutoRestart": not ready })


## 入座的真人玩家可切换自己的头像显示方式。
static func set_avatar(room: Room, player_id: String, body: Dictionary) -> Dictionary:
	var player = room.players.get(player_id)
	if player == null or bool(player.get("isBot", false)):
		return _error("只有入座的真人玩家可以更换头像", 403)
	if body.has("avatarMode"):
		var mode = body["avatarMode"]
		if mode not in AvatarPreference.MODES:
			return _error("头像显示方式无效", 400)
		var has_avatar := not str(player.get("avatar", "")).is_empty()
		var use_witch := AvatarPreference.uses_witch(mode, room.hostId == player_id, has_avatar)
		player["isDemonPrincess"] = use_witch
		return _ok({"isDemonPrincess": use_witch})
	if not body.has("isDemonPrincess") \
			or typeof(body.get("isDemonPrincess")) != TYPE_BOOL:
		return _error("头像设置必须是布尔值", 400)
	var value := bool(body.get("isDemonPrincess"))
	player["isDemonPrincess"] = value
	room.push_history("%s 更换为%s头像" % [str(player.get("name", "玩家")), "魔女" if value else "普通"])
	return _ok({ "isDemonPrincess": value })


## 真人玩家控制是否允许观战者查看自己的手牌；AI 始终由服务端公开。
static func set_show_hand_to_spectators(room: Room, player_id: String, body: Dictionary) -> Dictionary:
	var player = room.players.get(player_id)
	if player == null:
		return _error("玩家未在房间内", 403)
	if bool(player.get("isBot", false)):
		return _error("AI 手牌展示由系统控制，不能修改", 403)
	if not body.has("enabled") or typeof(body.get("enabled")) != TYPE_BOOL:
		return _error("手牌展示设置必须是布尔值", 400)
	var enabled := bool(body.get("enabled"))
	if bool(player.get("showHandToSpectators", false)) != enabled:
		player["showHandToSpectators"] = enabled
		room.push_history("%s %s观战者查看手牌" % [
			str(player.get("name", "玩家")),
			"允许" if enabled else "禁止",
		])
	return _ok({ "showHandToSpectators": enabled })


## 返回 { "phaseBefore": 之前阶段, "markerFlow": 当前模式是否使用标记流程 }。
static func start_round(room: Room, player_id: String, action: String) -> Dictionary:
	var starting := action == "start"
	if room.hostId != player_id:
		return _error("只有房主可以%s" % ("开始对局" if starting else "开始下一局"), 403)
	if starting:
		if not can_edit_membership(room):
			return _error("当前不能开始新局", 409)
	else:
		if room.phase != "ended" and room.phase != "waiting":
			return _error("当前不能重新开始", 409)
	var required_players := int(room.mode_of()["playerCount"])
	if room.player_count() != required_players or room.connected_count() != required_players:
		return _error("需要 %d 名在线玩家才能%s" % [required_players, "开始" if starting else "重新开始"], 409)
	if not StateAbilities.all_non_host_ready(room):
		return _error("等待其他玩家准备后再开始", 409)
	room.make_round()
	var marker_flow: bool = room.mode_of()["markerFlow"]
	if starting:
		room.push_history("地主标记开局流程开始" if marker_flow else "叫分开始")
	else:
		room.push_history("准备新一局地主标记流程" if marker_flow else "准备新一局叫分")
	return _ok({ "markerFlow": marker_flow })

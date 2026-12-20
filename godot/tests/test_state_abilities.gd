extends RefCounted
## 状态能力快照的纯规则测试：权限只依赖房间阶段、成员、在线状态与座位。

const Room = preload("res://scripts/room/room.gd")
const State = preload("res://scripts/room/state.gd")
const StateAbilities = preload("res://scripts/room/state_abilities.gd")

static func title() -> String:
	return "状态能力"

static func run(t) -> bool:
	_phase_permissions(t)
	_test_mode_permissions(t)
	_management_and_seat_permissions(t)
	_auto_play_permissions(t)
	_ready_permissions(t)
	return true

static func _room() -> Room:
	var room := Room.new("ABILITY", "classic3")
	for seat in 3:
		var id := "p%d" % seat
		room.seats[seat] = id
		room.players[id] = {
			"id": id, "name": "P%d" % seat, "seat": seat,
			"connected": true, "isBot": false, "score": 100, "joinedAt": 0,
			"ready": true,
		}
	room.hostId = "p0"
	return room

static func _phase_permissions(t) -> void:
	var room := _room()
	t.eq(StateAbilities.can_start(room, "p0"), true, "等待且满员在线时可开始")
	t.eq(StateAbilities.can_restart(room, "p0"), false, "等待阶段不能重开")
	room.phase = "playing"
	t.eq(StateAbilities.can_start(room, "p0"), false, "对局中不能开始")
	t.eq(StateAbilities.can_restart(room, "p0"), false, "对局中不能重开")
	room.phase = "ended"
	t.eq(StateAbilities.can_start(room, "p0"), true, "结束后可开始下一局")
	t.eq(StateAbilities.can_restart(room, "p0"), true, "结束后可重开")

static func _test_mode_permissions(t) -> void:
	var room := _room()
	room.testMode = true
	room.phase = "waiting"
	t.eq(StateAbilities.can_start(room, "p0"), true, "测试模式主机可开始")
	t.eq(StateAbilities.can_start(room, "p1"), false, "测试模式非主机不能开始")
	room.phase = "ended"
	t.eq(StateAbilities.can_edit_test_config(room, "p0"), true, "测试模式主机结束时可改配置")
	t.eq(StateAbilities.can_edit_test_config(room, "p1"), false, "测试模式非主机不能改配置")
	room.phase = "playing"
	t.eq(StateAbilities.can_edit_test_config(room, "p0"), false, "对局中不能改测试配置")
	room.testMode = false
	room.phase = "waiting"
	t.eq(StateAbilities.can_edit_test_config(room, "p0"), false, "普通模式不能改测试配置")

static func _management_and_seat_permissions(t) -> void:
	var room := _room()
	t.eq(StateAbilities.can_manage_room(room, "p0"), true, "等待阶段主机可管理房间")
	t.eq(StateAbilities.can_manage_room(room, "p1"), false, "等待阶段非主机不能管理房间")
	t.eq(StateAbilities.can_switch_seat(room, room.players["p0"]), true, "有其他已入座玩家时可交换座位")
	room.seats[1] = null
	room.seats[2] = null
	room.players.erase("p1")
	room.players.erase("p2")
	t.eq(StateAbilities.can_switch_seat(room, room.players["p0"]), true, "只剩自己但有其他空位时可去空位")
	room.seats[2] = "bot"
	room.players["bot"] = {
		"id": "bot", "name": "Bot", "seat": 2,
		"connected": true, "isBot": true, "score": 100, "joinedAt": 0,
	}
	t.eq(StateAbilities.can_switch_seat(room, room.players["p0"]), true, "真人可与机器人交换座位")
	t.eq(StateAbilities.can_switch_seat(room, room.players["bot"]), false, "Bot 不能自主换座")
	room.seats[1] = "p1"
	room.players["p1"] = {
		"id": "p1", "name": "P1", "seat": 1,
		"connected": true, "isBot": false, "score": 100, "joinedAt": 0,
	}
	room.seats[2] = null
	room.players.erase("bot")
	t.eq(StateAbilities.can_switch_seat(room, room.players["p0"]), true, "有人座位相邻且同时存在空位时仍可换座")
	room.phase = "playing"
	t.eq(StateAbilities.can_manage_room(room, "p0"), false, "对局中不能管理房间")
	t.eq(StateAbilities.can_switch_seat(room, room.players["p0"]), false, "对局中不能去空位或换座")

static func _auto_play_permissions(t) -> void:
	var room := _room()
	room.phase = "playing"
	t.eq(StateAbilities.auto_play_phase_allowed(room, room.players["p0"]), true, "真人出牌阶段可托管")
	room.players["p1"]["isBot"] = true
	t.eq(StateAbilities.auto_play_phase_allowed(room, room.players["p1"]), false, "Bot 不应开启真人托管")
	t.eq(StateAbilities.can_keep_auto_play(room, room.players["p0"]), true, "出牌阶段真人可设置保持托管")
	room.phase = "ended"
	t.eq(StateAbilities.auto_play_phase_allowed(room, room.players["p0"]), false, "结束阶段不显示普通托管")
	t.eq(StateAbilities.can_keep_auto_play(room, room.players["p0"]), true, "结束阶段真人可设置保持托管")
	t.eq(StateAbilities.can_keep_auto_play(room, room.players["p1"]), false, "Bot 不能设置保持托管")
	t.eq(State.build_state(room, "p0").get("canKeepAutoPlay"), true, "快照复用能力模块")

static func _ready_permissions(t) -> void:
	var room := _room()
	t.eq(StateAbilities.all_non_host_ready(room), true, "旧房间夹具默认非房主已准备")
	for player in room.players.values():
		player["ready"] = false
	t.eq(StateAbilities.all_non_host_ready(room), false, "存在未准备玩家时不能全员就绪")
	t.eq(StateAbilities.can_start(room, "p0"), false, "有非房主未准备时房主不能开始")
	t.eq(StateAbilities.can_toggle_ready(room, room.players["p1"]), true, "等待阶段非房主可以切换准备")
	t.eq(StateAbilities.can_toggle_ready(room, room.players["p0"]), false, "房主无需准备")
	room.players["p1"]["ready"] = true
	room.players["p2"]["ready"] = true
	t.eq(StateAbilities.all_non_host_ready(room), true, "所有非房主准备后全员就绪")
	t.eq(StateAbilities.can_start(room, "p0"), true, "所有非房主准备后房主可以开始")
	t.eq(StateAbilities.can_toggle_ready(room, room.players["p1"]), true, "结束阶段非房主仍可切换准备")
	room.phase = "playing"
	t.eq(StateAbilities.can_toggle_ready(room, room.players["p1"]), false, "对局中不能切换准备")
	room.phase = "waiting"
	room.players["p1"]["isBot"] = true
	t.eq(StateAbilities.can_toggle_ready(room, room.players["p1"]), false, "机器人不能手动准备")

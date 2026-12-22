extends RefCounted
## 服务器层：加入/退出、机器人回合调度、AI 托管。对应网页版 server.js 的对应逻辑与 test/autoplay.test.js。

const Room = preload("res://scripts/room/room.gd")
const GameServer = preload("res://scripts/server/game_server.gd")
const Combo = preload("res://scripts/core/combo.gd")
const State = preload("res://scripts/room/state.gd")


static func title() -> String:
	return "服务器调度与 AI 托管"


static func run(t) -> bool:
	_phases(t)
	_join_leave(t)
	_bot_turns(t)
	_auto_play(t)
	_auto_restart(t)
	_hints(t)
	_turn_timeout(t)
	_room_cleanup(t)
	return true


static func _is_human(room: Room, seat: int) -> bool:
	if seat < 0 or seat >= room.seats.size():
		return false
	var player = room.players.get(room.seats[seat])
	return player != null and not bool(player.get("isBot", false))


static func _room_cleanup(t) -> void:
	var server := GameServer.new()
	var stale := Room.new("STALE", "classic3")
	stale.lastActivityAt = Room.now_ms() - GameServer.ROOM_IDLE_TIMEOUT_MS - 1
	server.rooms[stale.code] = stale
	var joined := server.join({ "roomCode": "FRESH", "name": "新玩家", "playerId": "fresh", "mode": "classic3" })
	t.ok(bool(joined.get("ok", false)), "清理过期房间后仍可创建新房间")
	t.ok(not server.rooms.has("STALE"), "无连接的过期房间会被清理")


## 替真人座位走一步（选地主/选组/选首家/出牌/不要），返回是否成功发送了动作。
static func _human_action(server, room: Room, code: String) -> bool:
	var seat := -1
	var body: Dictionary = {}
	match room.phase:
		"landlordAssignment":
			if room.pendingAssignmentSeat != null:
				seat = int(room.pendingAssignmentSeat)
			body = { "action": "assignLandlord" }
		"landlordCardSelection":
			for candidate in room.landlordSeats:
				if room.pending_group_picks(int(candidate)) > 0 and _is_human(room, int(candidate)):
					seat = int(candidate)
					break
			var group_id := ""
			for item in room.landlordGroups:
				if item["claimedBy"] == null:
					group_id = str(item["id"])
					break
			if seat >= 0 and group_id != "":
				body = { "action": "claimLandlordGroup", "groupId": group_id }
		"firstPlayerSelection":
			for candidate in room.landlordSeats:
				if _is_human(room, int(candidate)):
					seat = int(candidate)
					break
			if seat >= 0 and not room.firstPlayerCandidates.is_empty():
				body = { "action": "selectFirstPlayer", "firstSeat": int(room.firstPlayerCandidates[0]) }
		"playing":
			if room.turnSeat != null:
				seat = int(room.turnSeat)
			if seat >= 0:
				if room.currentCombo == null or room.currentCombo.is_empty():
					body = { "action": "play", "cardIds": [room.hands[seat][0].id] }
				else:
					body = { "action": "pass" }
	if seat < 0 or body.is_empty() or not _is_human(room, seat):
		return false
	body["roomCode"] = code
	body["playerId"] = room.seats[seat]
	var result: Dictionary = server.handle_action(body)
	return bool(result.get("ok", false))


static func _play_to_end(server, room: Room, code: String, limit: int = 10000) -> int:
	var guard := 0
	var now := Room.now_ms()
	while room.phase != "ended" and guard < limit:
		guard += 1
		now += 100
		server.tick(now)
		if room.phase != "ended":
			_human_action(server, room, code)
	return guard


static func _phases(t) -> void:
	t.ok(Room.AUTO_PLAY_PHASES.has("landlordAssignment"), "地主指定阶段允许 AI 托管")
	t.ok(Room.AUTO_PLAY_PHASES.has("landlordCardSelection"), "选组阶段允许 AI 托管")
	t.ok(Room.AUTO_PLAY_PHASES.has("firstPlayerSelection"), "选首家阶段允许 AI 托管")
	t.ok(Room.AUTO_PLAY_PHASES.has("playing"), "出牌阶段允许 AI 托管")
	t.ok(not Room.AUTO_PLAY_PHASES.has("waiting"), "等待阶段不允许 AI 托管")


static func _join_leave(t) -> void:
	var server = GameServer.new()
	var result: Dictionary = server.join({
		"roomCode": "ab-12", "name": "  小明  ", "playerId": "p1", "mode": "classic3",
	})
	t.eq(result["ok"], true, "加入房间成功")
	t.eq(result["roomCode"], "AB12", "房间号归一化")
	t.eq(server.rooms["AB12"].players["p1"]["name"], "小明", "昵称去空格")
	t.eq(server.rooms["AB12"].hostId, "p1", "首个玩家成为主机")
	t.eq(server.rooms["AB12"].seat_of("p1"), 0, "坐进第一个空位")

	var again: Dictionary = server.join({
		"roomCode": "AB12", "name": "小明2", "playerId": "p1", "mode": "classic3",
	})
	t.eq(again["ok"], true, "重连成功")
	t.eq(server.rooms["AB12"].players["p1"]["name"], "小明2", "重连更新昵称")
	t.eq(server.rooms["AB12"].player_count(), 1, "重连不会重复占座")

	var denied: Dictionary = server.join({
		"roomCode": "AB12", "name": "别人", "playerId": "p9", "mode": "classic3",
	})
	t.eq(denied["ok"], true, "第二个玩家可以加入")

	var left: Dictionary = server.leave({ "roomCode": "AB12", "playerId": "p9" })
	t.eq(left["ok"], true, "非主机退出成功")
	t.eq(left.get("hostLeft", false), false, "非主机退出不关闭房间")
	t.eq(server.rooms.has("AB12"), true, "房间仍在")

	var host_left: Dictionary = server.leave({ "roomCode": "AB12", "playerId": "p1" })
	t.eq(host_left["ok"], true, "主机退出成功")
	t.eq(host_left.get("hostLeft", false), true, "主机退出关闭房间")
	t.eq(server.rooms.has("AB12"), false, "房间已删除")

	t.eq(
		server.leave({ "roomCode": "NOPE", "playerId": "p1" })["ok"],
		true,
		"退出不存在的房间也返回成功"
	)


static func _hints(t) -> void:
	var server = GameServer.new()
	var joined: Dictionary = server.join({
		"roomCode": "HINT1", "name": "提示测试", "playerId": "hint", "mode": "classic3",
	})
	t.eq(joined["ok"], true, "提示测试加入房间成功")
	var room: Room = server.rooms["HINT1"]
	room.phase = "playing"
	room.turnSeat = 0
	room.lastPlaySeat = 1
	room.hands[0] = t.cards([[3, 1], [4, 1]])
	room.currentCombo = Combo.create_combo({
		"type": "single", "mainRank": 3, "cardCount": 1,
	})

	var play_result: Dictionary = server.handle_action({
		"roomCode": "HINT1", "playerId": "hint", "action": "recommend",
	})
	t.eq(play_result.get("ok", false), true, "提示动作被服务器接受")
	var play_hint = play_result.get("recommendation")
	t.ok(play_hint != null and typeof(play_hint) == TYPE_DICTIONARY, "能压过时返回提示牌组")
	if play_hint != null and typeof(play_hint) == TYPE_DICTIONARY:
		t.eq(play_hint.get("action", ""), "play", "能压过时提示选择出牌")
		var hinted_cards: Array = play_hint.get("cards", [])
		t.eq(hinted_cards.size(), 1, "提示牌组只包含可出的单张")
		if hinted_cards.size() == 1:
			t.eq(int(hinted_cards[0].get("rank", 0)), 4, "提示优先选择最小可压牌")

	# 领出三张时优先带最小的异点牌：333+7 首选三带一。
	room.turnSeat = 0
	room.currentCombo = null
	room.currentCards = []
	room.lastPlaySeat = null
	room.hands[0] = t.cards([[3, 3], [7, 1]])
	var lead_result: Dictionary = server.handle_action({
		"roomCode": "HINT1", "playerId": "hint", "action": "recommend", "hintIndex": 0,
	})
	var lead_hint = lead_result.get("recommendation")
	t.ok(lead_hint != null and typeof(lead_hint) == TYPE_DICTIONARY, "领出时返回提示结果")
	if lead_hint != null and typeof(lead_hint) == TYPE_DICTIONARY:
		t.eq(lead_hint.get("hintIndex", -1), 0, "首次提示使用候选序号 0")
		t.ok(int(lead_hint.get("hintCount", 0)) > 1, "领出时返回多个可轮换候选")
		var lead_cards: Array = lead_hint.get("cards", [])
		t.eq(lead_cards.size(), 4, "三张同点领出时优先三带一")
		if lead_cards.size() == 4:
			t.eq(str(lead_hint.get("combo", {}).get("attachType", "")), "single", "首选牌型为三带一")
	var next_result: Dictionary = server.handle_action({
		"roomCode": "HINT1", "playerId": "hint", "action": "recommend", "hintIndex": 1,
	})
	var next_hint = next_result.get("recommendation")
	t.ok(next_hint != null and typeof(next_hint) == TYPE_DICTIONARY, "第二次提示返回候选结果")
	if lead_hint != null and next_hint != null \
			and typeof(lead_hint) == TYPE_DICTIONARY and typeof(next_hint) == TYPE_DICTIONARY:
		t.eq(next_hint.get("hintIndex", -1), 1, "第二次提示使用候选序号 1")
		t.ok(_hint_signature(lead_hint) != _hint_signature(next_hint), "连续提示会切换不同合法出牌")
	var wrapped_result: Dictionary = server.handle_action({
		"roomCode": "HINT1", "playerId": "hint", "action": "recommend", "hintIndex": 99,
	})
	var wrapped_hint = wrapped_result.get("recommendation")
	if wrapped_hint != null and typeof(wrapped_hint) == TYPE_DICTIONARY:
		var count := int(wrapped_hint.get("hintCount", 0))
		t.eq(int(wrapped_hint.get("hintIndex", -1)), 99 % maxi(1, count), "越界提示序号会安全循环")

	# 连对和顺子应优先作为完整结构提示，而不是先拆成对子/单张。
	room.turnSeat = 0
	room.currentCombo = null
	room.currentCards = []
	room.lastPlaySeat = null
	room.hands[0] = t.cards([[3, 2], [4, 2], [5, 2], [9, 1]])
	var pair_straight_hint = server.handle_action({
		"roomCode": "HINT1", "playerId": "hint", "action": "recommend", "hintIndex": 0,
	}).get("recommendation")
	t.ok(pair_straight_hint != null and typeof(pair_straight_hint) == TYPE_DICTIONARY,
		"连对牌型首出返回提示")
	if pair_straight_hint != null and typeof(pair_straight_hint) == TYPE_DICTIONARY:
		t.eq(str(pair_straight_hint.get("combo", {}).get("type", "")), "pairStraight",
			"连对牌型首出优先完整连对")

	room.turnSeat = 0
	room.hands[0] = t.cards([[3, 1], [4, 1], [5, 1], [6, 1], [7, 1], [10, 1]])
	var straight_hint = server.handle_action({
		"roomCode": "HINT1", "playerId": "hint", "action": "recommend", "hintIndex": 0,
	}).get("recommendation")
	t.ok(straight_hint != null and typeof(straight_hint) == TYPE_DICTIONARY,
		"顺子牌型首出返回提示")
	if straight_hint != null and typeof(straight_hint) == TYPE_DICTIONARY:
		t.eq(str(straight_hint.get("combo", {}).get("type", "")), "straight",
			"顺子牌型首出优先完整顺子")

	room.turnSeat = 0
	room.hands[0] = t.cards([[3, 1], [4, 1]])
	room.currentCombo = Combo.create_combo({
		"type": "pair", "mainRank": 15, "cardCount": 2,
	})
	var pass_result: Dictionary = server.handle_action({
		"roomCode": "HINT1", "playerId": "hint", "action": "recommend",
	})
	var pass_hint = pass_result.get("recommendation")
	t.ok(pass_hint != null and typeof(pass_hint) == TYPE_DICTIONARY, "要不起时仍返回提示结果")
	if pass_hint != null and typeof(pass_hint) == TYPE_DICTIONARY:
		t.eq(pass_hint.get("action", ""), "pass", "没有合法压制牌时提示不要")
		t.eq(pass_hint.get("label", ""), "要不起", "要不起提示文案正确")


static func _hint_signature(hint: Dictionary) -> String:
	var ids: Array = []
	for card in hint.get("cards", []):
		ids.append(str(card.get("id", "")))
	ids.sort()
	return ",".join(ids)


static func _bot_turns(t) -> void:
	var server = GameServer.new()
	server.scheduling_measurement_now_ms = Room.now_ms()
	server.join({ "roomCode": "BOT01", "name": "房主", "playerId": "host", "mode": "six3" })
	server.join({ "roomCode": "BOT01", "name": "玩家2", "playerId": "p2", "mode": "six3" })
	var room = server.rooms["BOT01"]
	var added: Dictionary = server.handle_action({
		"roomCode": "BOT01", "playerId": "host", "action": "addBots",
	})
	t.eq(added["ok"], true, "补机器人成功")
	t.eq(room.player_count(), 6, "6 人到齐")

	var started: Dictionary = server.handle_action({
		"roomCode": "BOT01", "playerId": "host", "action": "start",
	})
	t.eq(started["ok"], true, "开局成功")
	t.ok(GameServer.BOT_ACTION_DELAY_MS >= 1000, "机器人动作间隔至少 1 秒")
	var bot_at := int(server._runtime(room)["botAt"])
	if bot_at > 0:
		t.eq(bot_at, int(server.scheduling_measurement_now_ms) + GameServer.BOT_ACTION_DELAY_MS,
			"机器人下一手按完整动作间隔调度")
	else:
		t.ok(server.current_bot_turn_player(room) == null,
			"只有当前没有机器人可行动时才不安排机器人回合")

	var guard := _play_to_end(server, room, "BOT01")
	t.ok(guard < 10000, "对局在 %d 次 tick 内结束" % guard)
	t.eq(room.phase, "ended", "机器人与真人交替把对局打到结束")
	t.ok(room.winnerSeat != null, "有获胜座位")
	t.ok(room.finishedOrder.size() >= 1, "有人先出完")
	t.ok(room.roundArchives.size() >= 1, "本局已归档")


static func _auto_play(t) -> void:
	var server = GameServer.new()
	server.scheduling_measurement_now_ms = Room.now_ms()
	server.join({ "roomCode": "AUTO1", "name": "房主", "playerId": "host", "mode": "six3" })
	var room = server.rooms["AUTO1"]
	server.handle_action({ "roomCode": "AUTO1", "playerId": "host", "action": "addBots" })
	var started: Dictionary = server.handle_action({ "roomCode": "AUTO1", "playerId": "host", "action": "start" })
	t.eq(started["ok"], true, "托管测试开局成功")

	var enabled: Dictionary = server.handle_action({
		"roomCode": "AUTO1", "playerId": "host", "action": "toggleAutoPlay", "enabled": true,
	})
	t.eq(enabled["ok"], true, "对局阶段可开启托管")
	t.ok(room.autoPlaySeats.has(0), "主机座位已加入托管集合")

	var start_now := Room.now_ms()
	var now := start_now
	var saw_preview := _advance_until_host_preview(server, room, now, 10000)
	var preview: Variant = room.autoPlayPreview
	t.ok(saw_preview, "托管生成过预览")
	t.ok(preview != null and int(preview["deadline"]) > start_now, "预览带截止时间")
	t.ok(preview != null and int(preview["seat"]) == 0, "预览属于主机座位")

	now = int(preview["deadline"]) + 1 if preview != null else now
	var guard := 0
	while room.phase != "ended" and guard < 10000:
		guard += 1
		now += 100
		var runtime: Dictionary = server._runtime(room)
		var next_at := 0
		if int(runtime["botAt"]) > 0:
			next_at = int(runtime["botAt"])
		if int(runtime["autoPlayAt"]) > 0:
			next_at = int(runtime["autoPlayAt"]) if next_at == 0 else mini(next_at, int(runtime["autoPlayAt"]))
		if next_at > now:
			now = next_at
		server.scheduling_measurement_now_ms = now
		server.tick(now)
		server.scheduling_measurement_now_ms = now
		server.broadcast(room)
	t.eq(room.phase, "ended", "托管把整局打完")
	t.ok(room.finishedOrder.size() >= 1, "托管对局有人出完")

	var off: Dictionary = server.handle_action({
		"roomCode": "AUTO1", "playerId": "host", "action": "toggleAutoPlay", "enabled": false,
	})
	if bool(off.get("ok", false)):
		t.ok(not room.autoPlaySeats.has(0), "关闭托管后移出集合")


static func _advance_until_host_preview(server, room: Room, start_now: int, limit: int) -> bool:
	var now := start_now
	for _step in limit:
		now += 100
		var runtime: Dictionary = server._runtime(room)
		var next_at := 0
		if int(runtime["botAt"]) > 0:
			next_at = int(runtime["botAt"])
		var deadline := int(room.autoPlayPreview["deadline"]) if room.autoPlayPreview != null else 0
		if deadline > 0:
			next_at = deadline if next_at == 0 else mini(next_at, deadline)
		if next_at > now:
			now = next_at
		server.scheduling_measurement_now_ms = now
		server.tick(now)
		server.scheduling_measurement_now_ms = now
		server.broadcast(room)
		if room.autoPlayPreview != null:
			return true
	return false

static func _auto_restart(t) -> void:
	var server = GameServer.new()
	server.join({ "roomCode": "RST01", "name": "房主", "playerId": "host", "mode": "six3" })
	var room = server.rooms["RST01"]
	server.handle_action({ "roomCode": "RST01", "playerId": "host", "action": "addBots" })
	server.handle_action({ "roomCode": "RST01", "playerId": "host", "action": "start" })
	_play_to_end(server, room, "RST01")
	t.eq(room.phase, "ended", "对局结束")

	var keep: Dictionary = server.handle_action({
		"roomCode": "RST01", "playerId": "host", "action": "toggleKeepAutoPlay", "enabled": true,
	})
	t.eq(keep["ok"], true, "结束后可设置保持托管")
	t.ok(room.autoRestartAt > 0, "已安排自动开下一局")
	var round_before: int = room.round
	server.tick(room.autoRestartAt + 1)
	t.ok(room.phase != "ended", "到点后自动开始下一局（%s）" % room.phase)
	t.eq(room.round, round_before + 1, "局数 +1")


static func _turn_timeout(t) -> void:
	var server = GameServer.new()
	server.join({ "roomCode": "TIME1", "name": "甲", "playerId": "h1", "mode": "classic3" })
	server.join({ "roomCode": "TIME1", "name": "乙", "playerId": "h2", "mode": "classic3" })
	server.join({ "roomCode": "TIME1", "name": "丙", "playerId": "h3", "mode": "classic3" })
	var room: Room = server.rooms["TIME1"]
	room.phase = "playing"
	room.landlordSeats = [0]
	room.landlordEntitlements = [1, 0, 0]
	room.hands[0] = t.cards([[3, 1], [4, 1], [5, 1]])
	room.hands[1] = t.cards([[6, 1], [7, 1]])
	room.hands[2] = t.cards([[8, 1], [9, 1]])
	room.currentCombo = Combo.create_combo({
		"type": "single", "mainRank": 3, "cardCount": 1,
	})
	room.currentCards = t.cards([[3, 2]])
	room.lastPlaySeat = 1
	room.turnSeat = 0
	var now := Room.now_ms()
	server.broadcast(room, now)
	var deadline: int = room.turnDeadline
	var remaining := int(State.build_state(room, "h1").get("turnRemainingMs", 0))
	t.ok(deadline == now + GameServer.TURN_TIMEOUT_MS, "真人出牌回合生成服务端截止时间")
	t.ok(remaining > 0 and remaining <= GameServer.TURN_TIMEOUT_MS, "状态快照包含剩余毫秒")
	var reconnect: Dictionary = server.join({
		"roomCode": "TIME1", "name": "甲", "playerId": "h1", "mode": "classic3",
	})
	t.eq(room.turnDeadline, deadline, "重连不会重置当前回合计时")
	t.eq(int(reconnect["state"].get("turnDeadline", 0)), deadline, "重连快照携带原始回合截止时间")
	server.handle_action({ "roomCode": "TIME1", "playerId": "h1", "action": "recommend" })
	t.eq(room.turnDeadline, deadline, "提示/广播不会重置当前回合计时")
	server.tick(now + 1)
	t.eq(room.turnDeadline, deadline, "未到截止时间不会提前触发超时")
	server.tick(deadline + 1)
	t.eq(room.turnSeat, 1, "跟牌超时自动不要并轮到下一位")
	t.ok(room.history.any(func(entry: Dictionary) -> bool: return str(entry["text"]).contains("出牌超时，自动不要")),
		"超时不要会写入历史")
	t.ok(room.turnDeadline > deadline, "下一位获得新的完整回合时限")

	# 首家超时不能卡局：自动打出最小合法牌。
	room.currentCombo = null
	room.currentCards = []
	room.lastPlaySeat = null
	room.passCount = 0
	room.turnSeat = 1
	server.broadcast(room, now + 1)
	var lead_deadline: int = room.turnDeadline
	var before_count: int = int(room.hands[1].size())
	server.tick(lead_deadline + 1)
	t.ok(room.hands[1].size() < before_count, "首家超时会自动打出一手合法牌")
	t.ok(room.history.any(func(entry: Dictionary) -> bool: return str(entry["text"]).contains("出牌超时，系统自动出牌")),
		"首家超时自动出牌会写入历史")
	t.eq(room.turnSeat, 2, "首家超时出牌后轮到下一位")

	# 主动动作换人后，旧截止时间不能误伤新回合。
	room.currentCombo = null
	room.currentCards = []
	room.lastPlaySeat = null
	room.turnSeat = 2
	server.broadcast(room, lead_deadline + 2)
	var stale_deadline: int = room.turnDeadline
	var player2: Dictionary = room.players["h3"]
	room.commit_play(player2, [room.hands[2][0]], Combo.analyze_combo([room.hands[2][0]]))
	server.broadcast(room, lead_deadline + 3)
	var fresh_deadline: int = room.turnDeadline
	t.ok(fresh_deadline > stale_deadline, "主动出牌后新回合计时重新开始")
	server.tick(stale_deadline + 1)
	t.ok(room.turnDeadline == fresh_deadline, "旧回合截止时间不会误触发新回合")

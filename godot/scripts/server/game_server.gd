extends RefCounted
## 房间管理与对局调度：对应网页版 server.js 中与 HTTP 无关的部分。
## 传输层（ENet）只负责收发 JSON，真正的房间逻辑、机器人回合与 AI 托管都在这里。

const Cards = preload("res://scripts/core/cards.gd")
const Combo = preload("res://scripts/core/combo.gd")
const Modes = preload("res://scripts/core/modes.gd")
const Util = preload("res://scripts/core/util.gd")
const Room = preload("res://scripts/room/room.gd")
const Actions = preload("res://scripts/room/actions.gd")
const State = preload("res://scripts/room/state.gd")
const Agent = preload("res://scripts/ai/agent.gd")
const Movegen = preload("res://scripts/ai/movegen.gd")
const AutomationPlanner = preload("res://scripts/server/automation_planner.gd")
const ActionEntry = preload("res://scripts/server/action_entry.gd")

signal room_changed(room)
signal room_event(room, event, data)

const BOT_ACTION_DELAY_MS := 1500
const AUTO_PLAY_DELAY_MS := 3000
const AUTO_RESTART_DELAY_MS := 5000
const TURN_TIMEOUT_MS := 30000
const ROOM_CODE_ALPHABET := "ABCDEFGHJKLMNPQRSTUVWXYZ23456789"
const BOT_PHASES: Array = [
	"bidding",
	"playing",
	"landlordAssignment",
	"landlordCardSelection",
	"firstPlayerSelection",
]

var rooms: Dictionary = {}
var _timers: Dictionary = {}
var scheduling_measurement_now_ms := -1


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


func get_or_create_room(code: String, mode_id = "classic3") -> Room:
	if rooms.has(code):
		return rooms[code]
	var room := Room.new(code, str(mode_id) if mode_id != null else "classic3")
	rooms[code] = room
	_timers[code] = { "botAt": 0, "autoPlayAt": 0, "autoRestartAt": 0, "turnAt": 0, "turnSeat": -1 }
	return room


func _runtime(room: Room) -> Dictionary:
	if not _timers.has(room.code):
		_timers[room.code] = { "botAt": 0, "autoPlayAt": 0, "autoRestartAt": 0, "turnAt": 0, "turnSeat": -1 }
	return _timers[room.code]


func join(body: Dictionary) -> Dictionary:
	var room_code := normalize_room_code(body.get("roomCode"))
	if room_code == "":
		room_code = generate_room_code()
	var name := normalize_name(body.get("name"))
	var player_id := normalize_player_id(body.get("playerId"))
	var wants_test: bool = body.get("testMode", false) == true
	var room := get_or_create_room(room_code, "six3test" if wants_test else body.get("mode"))

	if room.kickedIds.has(player_id):
		return { "ok": false, "statusCode": 403, "error": "你已被主机移出该房间，不能再次加入" }

	var existing = room.players.get(player_id)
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
		room.seats[seat] = player_id
		room.players[player_id] = {
			"id": player_id,
			"name": name,
			"seat": seat,
			"connected": true,
			"isDebug": body.get("debug", false) == true,
			"score": Room.INITIAL_SCORE,
			"joinedAt": Room.now_ms(),
		}
		if room.hostId == null or room.hostId == "":
			room.hostId = player_id
		if room.phase == "ended":
			clear_auto_restart(room)
		room.push_history("%s 加入了房间%s" % [name, "（下一局开始前）" if room.phase == "ended" else ""])
	else:
		existing["name"] = name
		existing["connected"] = true
		if body.has("debug"):
			existing["isDebug"] = body.get("debug", false) == true
		if not Util.is_number(existing.get("score")):
			existing["score"] = Room.INITIAL_SCORE
		if not existing.has("joinedAt"):
			existing["joinedAt"] = Room.now_ms()
		if room.hostId == null or room.hostId == "":
			room.hostId = player_id
		room.push_history("%s 回来了" % name)

	# 每次加入都视为新的客户端会话，历史必须全量重发。
	room.historyCursors.erase(player_id)
	# 重连必须携带当前回合的原始截止时间，不能因为 join/broadcast 给玩家续时。
	_sync_turn_timer(room)
	var state := State.build_state(room, player_id)
	broadcast(room)
	return {
		"ok": true,
		"roomCode": room_code,
		"playerId": player_id,
		"seat": room.seat_of(player_id),
		"state": state,
	}


func leave(body: Dictionary) -> Dictionary:
	var room_code := normalize_room_code(body.get("roomCode"))
	var player_id := normalize_player_id(body.get("playerId"))
	if room_code == "" or not rooms.has(room_code):
		return { "ok": true }
	var room: Room = rooms[room_code]
	var player = room.players.get(player_id)
	if player == null:
		return { "ok": true }

	var seat := int(player["seat"])
	var was_waiting := room.phase == "waiting"
	var name := str(player["name"])
	disable_auto_play(room, seat)

	# 主机退出：整个房间关闭，强制其它人类玩家回到创建房间页面。
	if room.hostId == player_id:
		clear_all_auto_play(room)
		clear_auto_restart(room)
		_runtime(room)["botAt"] = 0
		room.push_history("%s（主机）退出，房间关闭" % name)
		room_event.emit(room, "hostLeft", { "message": "主机 %s 已退出，房间已关闭" % name, "hostName": name })
		room.seats = Util.filled(room.seats.size(), null)
		room.players.clear()
		room.connections.clear()
		rooms.erase(room.code)
		_timers.erase(room.code)
		return { "ok": true, "hostLeft": true }

	if not was_waiting:
		room.reset_to_waiting()
		room.push_history("%s 退出房间，本局结束，房间回到等待" % name)
	else:
		room.push_history("%s 退出了房间" % name)

	room.seats[seat] = null
	room.players.erase(player_id)
	room.connections.erase(player_id)

	if room.player_count() == 0:
		rooms.erase(room.code)
		_timers.erase(room.code)
		return { "ok": true }

	broadcast(room)
	return { "ok": true }


func handle_action(body: Dictionary) -> Dictionary:
	var room_code := normalize_room_code(body.get("roomCode"))
	var player_id := normalize_player_id(body.get("playerId"))
	if room_code == "":
		return { "ok": false, "statusCode": 400, "error": "缺少房间号" }
	if not rooms.has(room_code):
		return { "ok": false, "statusCode": 400, "error": "房间不存在" }
	var room: Room = rooms[room_code]
	var player = room.players.get(player_id)
	if player == null:
		return { "ok": false, "statusCode": 403, "error": "玩家未在房间内" }
	match ActionEntry.route(body.get("action")):
		ActionEntry.ROUTE_ROOM_EVENT:
			room_event.emit(room, "escapeClose", { "ts": Room.now_ms() })
			return { "ok": true }
		ActionEntry.ROUTE_AUTO_PLAY:
			return _toggle_auto_play(room, player, body)
		ActionEntry.ROUTE_KEEP_AUTO_PLAY:
			return _toggle_keep_auto_play(room, player, body)
		ActionEntry.ROUTE_HINT:
			# 保留旧动作名以兼容现有客户端；实际语义是正常斗地主“提示”。
			# hintIndex 让客户端连续点击时轮换服务端排好序的全部合法候选。
			return {
				"ok": true,
				"recommendation": hint_for(room, int(player["seat"]), int(body.get("hintIndex", 0))),
			}

	var result: Dictionary = Actions.handle(room, player_id, body)
	if bool(result.get("ok", false)):
		_sync_turn_timer(room)
		# Actions 在动作完成后立即生成了快照；这里补上本次动作产生的新回合截止时间。
		result["state"] = State.build_state(room, player_id)
		broadcast(room)
		schedule_bot_turn(room)
	return result


func broadcast(room: Room, now: int = -1) -> void:
	var runtime := _runtime(room)
	_sync_turn_timer(room, now)
	# 在发送状态前生成人类玩家的托管预览，让同一帧就能看到“AI 已选牌 + 3 秒倒计时”。
	if int(runtime["autoPlayAt"]) <= 0 and room.autoPlayPreview == null:
		schedule_auto_play(room)
	if room.phase == "ended" and int(runtime["autoRestartAt"]) <= 0:
		schedule_auto_restart(room)
	schedule_bot_turn(room, now)
	room_changed.emit(room)


# ---------------------------------------------------------------------------
# 机器人回合
# ---------------------------------------------------------------------------

func _seat_player(room: Room, seat: int) -> Variant:
	var player_id = room.seats[seat] if seat >= 0 and seat < room.seats.size() else null
	if player_id == null or player_id == "":
		return null
	return room.players.get(player_id)


func current_bot_turn_player(room: Room) -> Variant:
	var candidate_seats: Array = []
	match room.phase:
		"landlordAssignment":
			candidate_seats = [room.pendingAssignmentSeat]
		"landlordCardSelection":
			# 1 真人 + 1 AI：真人优先，AI 必须等所有真人地主选完。
			var human_pending := false
			for seat in room.landlordSeats:
				if room.pending_group_picks(int(seat)) <= 0:
					continue
				var candidate: Variant = _seat_player(room, int(seat))
				if candidate != null and not bool(candidate.get("isBot", false)):
					human_pending = true
					break
			if human_pending:
				return null
			for seat in room.landlordSeats:
				if room.pending_group_picks(int(seat)) > 0:
					candidate_seats.append(int(seat))
		"firstPlayerSelection":
			# 只要地主里有真人，就由真人决定首家；AI 不抢答。
			for seat in room.landlordSeats:
				var landlord: Variant = _seat_player(room, int(seat))
				if landlord != null and not bool(landlord.get("isBot", false)):
					return null
			for seat in room.landlordSeats:
				candidate_seats.append(int(seat))
		"bidding":
			candidate_seats = [room.bidTurnSeat]
		"playing":
			candidate_seats = [room.turnSeat]

	for seat in candidate_seats:
		if seat == null or int(seat) < 0:
			continue
		var player: Variant = _seat_player(room, int(seat))
		if player != null and bool(player.get("isBot", false)):
			return player
	return null


func schedule_bot_turn(room: Room, base_now: int = -1) -> void:
	var runtime := _runtime(room)
	if int(runtime["botAt"]) > 0 or not BOT_PHASES.has(room.phase):
		return
	if current_bot_turn_player(room) == null:
		return
	var now := (Room.now_ms() if scheduling_measurement_now_ms < 0 else scheduling_measurement_now_ms) if base_now < 0 else base_now
	runtime["botAt"] = now + BOT_ACTION_DELAY_MS


func _apply_bot_bid(room: Room, player: Dictionary) -> void:
	var has_positive := false
	for bid in room.bids:
		if bid != null and int(bid) > 0:
			has_positive = true
			break
	var score := 0 if has_positive else 1
	room.bids[int(player["seat"])] = score
	room.push_history("%s 选择了 %s" % [str(player["name"]), "不叫" if score == 0 else "%d 分" % score])
	room.bidTurnSeat = (int(player["seat"]) + 1) % room.seats.size()
	var all_bid := true
	for bid in room.bids:
		if bid == null:
			all_bid = false
			break
	if all_bid:
		room.resolve_bidding()


func _lowest_single_above(cards: Array, min_rank: int) -> Variant:
	var best = null
	var best_weight := 999999
	for card in cards:
		if int(card.rank) <= min_rank:
			continue
		var weight := int(card.rank) * 10 + Cards.suit_order(card.suit)
		if weight < best_weight:
			best_weight = weight
			best = card
	return best


## 兜底出牌：领出最小单张，或压过当前单张的最小单张。
func choose_bot_card(room: Room, seat: int) -> Variant:
	var hand: Array = room.hands[seat] if seat < room.hands.size() else []
	if room.currentCombo == null or room.currentCombo.is_empty():
		return _lowest_single_above(hand, -1)
	if room.currentCombo.get("type") != "single":
		return null
	return _lowest_single_above(hand, int(Util.default(room.currentCombo.get("mainRank"), 0)))


func _run_bot_step(room: Room) -> void:
	var player: Variant = current_bot_turn_player(room)
	if player == null:
		return
	var seat := int(player["seat"])
	match room.phase:
		"landlordAssignment":
			room.push_history("%s 自己保留全部地主名额" % str(player["name"]))
			room.begin_landlord_card_selection()
		"landlordCardSelection":
			var group: Variant = null
			if room.landlordGroupPlan is Dictionary:
				for group_id in room.landlordGroupPlan.keys():
					if int(room.landlordGroupPlan[group_id]) != seat:
						continue
					for item in room.landlordGroups:
						if item["id"] == group_id and item["claimedBy"] == null:
							group = item
							break
					if group != null:
						break
			if group == null:
				group = Agent.choose_bot_group(room, seat)
			if group == null:
				for item in room.landlordGroups:
					if item["claimedBy"] == null:
						group = item
						break
			if group != null:
				room.claim_landlord_group(seat, group)
		"firstPlayerSelection":
			var first_seat = seat if room.firstPlayerCandidates.has(seat) else room.firstPlayerCandidates[0]
			room.start_playing(int(first_seat))
		"bidding":
			_apply_bot_bid(room, player)
		"playing":
			var action: Variant = Agent.choose_bot_action(room, seat)
			if action != null and action.get("action") == "play" and action.get("move") != null:
				room.commit_play(player, action["move"]["cards"], action["move"]["combo"])
			elif room.currentCombo != null and not room.currentCombo.is_empty():
				room.commit_pass(player)
			else:
				var card = choose_bot_card(room, seat)
				if card != null:
					room.commit_play(player, [card], Combo.analyze_combo([card]))


# ---------------------------------------------------------------------------
# AI 托管
# ---------------------------------------------------------------------------

func _toggle_auto_play(room: Room, player: Dictionary, body: Dictionary) -> Dictionary:
	if not State.auto_play_phase_allowed(room, player):
		return { "ok": false, "statusCode": 409, "error": "当前阶段不能开启 AI 托管" }
	var seat := int(player["seat"])
	var enabled: bool = body.get("enabled", not room.autoPlaySeats.has(seat)) == true
	var keep: bool = body.get("keep", false) == true
	if enabled:
		room.autoPlaySeats[seat] = true
		if keep:
			room.keepAutoPlaySeats[seat] = true
		else:
			room.keepAutoPlaySeats.erase(seat)
			if room.hostId != null and room.seat_of(room.hostId) == seat:
				clear_auto_restart(room)
		schedule_auto_play(room)
	else:
		disable_auto_play(room, seat)
	broadcast(room)
	return { "ok": true, "state": State.build_state(room, player["id"]) }


func _toggle_keep_auto_play(room: Room, player: Dictionary, body: Dictionary) -> Dictionary:
	if not State.auto_play_phase_allowed(room, player) and room.phase != "ended":
		return { "ok": false, "statusCode": 409, "error": "当前阶段不能设置保持托管" }
	var seat := int(player["seat"])
	var enabled: bool = body.get("enabled", not room.keepAutoPlaySeats.has(seat)) == true
	if enabled:
		room.keepAutoPlaySeats[seat] = true
		if State.auto_play_phase_allowed(room, player):
			room.autoPlaySeats[seat] = true
			schedule_auto_play(room)
		elif room.phase == "ended":
			schedule_auto_restart(room)
	else:
		room.keepAutoPlaySeats.erase(seat)
		if room.hostId != null and room.seat_of(room.hostId) == seat:
			clear_auto_restart(room)
		if room.phase == "ended":
			disable_auto_play(room, seat)
	broadcast(room)
	return { "ok": true, "state": State.build_state(room, player["id"]) }


func clear_auto_restart(room: Room) -> void:
	_runtime(room)["autoRestartAt"] = 0
	room.autoRestartAt = 0


func clear_all_auto_play(room: Room) -> void:
	_runtime(room)["autoPlayAt"] = 0
	room.autoPlayPreview = null
	room.autoPlaySeats.clear()


func disable_auto_play(room: Room, seat: int) -> void:
	room.autoPlaySeats.erase(seat)
	room.keepAutoPlaySeats.erase(seat)
	var host_seat := room.seat_of(room.hostId) if room.hostId != null else -1
	if seat == host_seat:
		clear_auto_restart(room)
	if room.autoPlayPreview != null and int(room.autoPlayPreview["seat"]) == seat:
		_runtime(room)["autoPlayAt"] = 0
		room.autoPlayPreview = null


## 主机勾选“保持 AI 托管”后，本局结束 5 秒自动开下一局；取消勾选或有人退出则取消。
func schedule_auto_restart(room: Room) -> void:
	clear_auto_restart(room)
	if room.phase != "ended":
		return
	var host_seat := room.seat_of(room.hostId) if room.hostId != null else -1
	if host_seat < 0 or not room.keepAutoPlaySeats.has(host_seat):
		return
	var required := int(room.mode_of()["playerCount"])
	if room.player_count() != required or room.connected_count() != required:
		return
	room.autoRestartAt = Room.now_ms() + AUTO_RESTART_DELAY_MS
	_runtime(room)["autoRestartAt"] = room.autoRestartAt


## 人类玩家开启托管后，轮到自己时先给出 3 秒预览，再自动确认。
func auto_play_seat_for_phase(room: Room) -> Variant:
	var pending_picks: Dictionary = {}
	for candidate in room.landlordSeats:
		pending_picks[int(candidate)] = room.pending_group_picks(int(candidate))
	return AutomationPlanner.auto_play_seat(
		room.phase,
		room.turnSeat,
		room.pendingAssignmentSeat,
		room.landlordSeats,
		pending_picks,
		room.autoPlaySeats,
	)


func schedule_auto_play(room: Room) -> void:
	var runtime := _runtime(room)
	if int(runtime["autoPlayAt"]) > 0 or room.autoPlayPreview != null:
		return
	if not Room.AUTO_PLAY_PHASES.has(room.phase):
		return
	var seat = auto_play_seat_for_phase(room)
	if seat == null:
		return
	if not room.autoPlaySeats.has(int(seat)):
		return
	var player: Variant = _seat_player(room, int(seat))
	if not State.auto_play_phase_allowed(room, player) or not bool(player.get("connected", false)):
		return

	var preview: Dictionary = {}
	match room.phase:
		"landlordAssignment":
			preview = {
				"seat": int(seat),
				"action": "keepLandlordAssignment",
				"cards": [],
				"label": "自己保留全部地主名额（独龙）",
			}
		"landlordCardSelection":
			var group: Variant = null
			if room.landlordGroupPlan is Dictionary:
				for group_id in room.landlordGroupPlan.keys():
					if int(room.landlordGroupPlan[group_id]) != int(seat):
						continue
					for item in room.landlordGroups:
						if item["id"] == group_id and item["claimedBy"] == null:
							group = item
							break
					if group != null:
						break
			if group == null:
				group = Agent.choose_bot_group(room, int(seat))
			if group == null:
				for item in room.landlordGroups:
					if item["claimedBy"] == null:
						group = item
						break
			if group == null:
				return
			preview = {
				"seat": int(seat),
				"action": "claimGroup",
				"groupId": group["id"],
				"groupIndex": _group_index(group["id"]),
				"cards": Cards.clone_cards(group["cards"]),
				"label": "第 %d 组地主牌" % _group_index(group["id"]),
			}
		"firstPlayerSelection":
			var first_seat = int(seat) if room.firstPlayerCandidates.has(int(seat)) \
				else room.firstPlayerCandidates[0]
			if first_seat == null:
				return
			preview = {
				"seat": int(seat),
				"action": "firstPlayer",
				"firstSeat": int(first_seat),
				"label": "由 %s 先出" % room.seat_player_name(int(first_seat)),
				"cards": [],
			}
		_:
			var action: Variant = Agent.choose_bot_action(room, int(seat))
			if action == null:
				return
			if action.get("action") == "play" and action.get("move") != null:
				preview = {
					"seat": int(seat),
					"action": "play",
					"cards": Cards.clone_cards(action["move"]["cards"]),
					"combo": action["move"]["combo"],
				}
			elif room.currentCombo != null and not room.currentCombo.is_empty():
				preview = { "seat": int(seat), "action": "pass", "cards": [], "combo": null }
			else:
				var card = choose_bot_card(room, int(seat))
				if card == null:
					return
				preview = {
					"seat": int(seat),
					"action": "play",
					"cards": [Cards.clone_card(card)],
					"combo": Combo.analyze_combo([card]),
				}

	var now := Room.now_ms() if scheduling_measurement_now_ms < 0 else scheduling_measurement_now_ms
	preview["deadline"] = now + AUTO_PLAY_DELAY_MS
	room.autoPlayPreview = preview
	runtime["autoPlayAt"] = preview["deadline"]


func _group_index(group_id: String) -> int:
	var parts := group_id.split("-")
	if parts.size() < 2:
		return 0
	return int(parts[1])


func _run_auto_play(room: Room) -> void:
	var preview = room.autoPlayPreview
	room.autoPlayPreview = null
	if preview == null or not Room.AUTO_PLAY_PHASES.has(room.phase):
		broadcast(room)
		return
	var plan := AutomationPlanner.preview_action_plan(preview)
	if str(plan["action"]) == "none":
		broadcast(room)
		return
	var seat := int(plan["seat"])
	if not room.autoPlaySeats.has(seat):
		broadcast(room)
		return

	match str(plan["action"]):
		"keepLandlordAssignment":
			if room.phase != "landlordAssignment" or room.pendingAssignmentSeat == null \
				or int(room.pendingAssignmentSeat) != seat:
				broadcast(room)
				return
			room.push_history("%s 通过 AI 托管自己保留全部地主名额（独龙）" % room.seat_player_name(seat))
			room.begin_landlord_card_selection()
		"claimGroup":
			if room.phase != "landlordCardSelection":
				broadcast(room)
				return
			var group: Variant = null
			for item in room.landlordGroups:
				if item["id"] == str(plan["groupId"]):
					group = item
					break
			if group == null or group["claimedBy"] != null or room.pending_group_picks(seat) <= 0:
				broadcast(room)
				return
			room.claim_landlord_group(seat, group)
		"firstPlayer":
			if room.phase != "firstPlayerSelection":
				broadcast(room)
				return
			room.start_playing(int(plan["firstSeat"]))
		"play", "pass":
			if room.phase != "playing" or room.turnSeat == null or int(room.turnSeat) != seat:
				broadcast(room)
				return
			var player: Variant = _seat_player(room, seat)
			if player == null:
				broadcast(room)
				return
			var cards: Variant = preview.get("cards", [])
			if str(plan["action"]) == "play" and cards is Array and not cards.is_empty():
				room.commit_play(player, cards, preview["combo"])
			elif room.currentCombo != null and not room.currentCombo.is_empty():
				room.commit_pass(player)
		_:
			broadcast(room)
			return
	broadcast(room)
	schedule_bot_turn(room)


func _run_auto_restart(room: Room) -> void:
	clear_auto_restart(room)
	if room.phase != "ended":
		return
	var host_seat := room.seat_of(room.hostId) if room.hostId != null else -1
	if host_seat < 0 or not room.keepAutoPlaySeats.has(host_seat):
		return
	var required := int(room.mode_of()["playerCount"])
	if room.player_count() != required or room.connected_count() != required:
		return
	room.make_round()
	room.push_history("保持 AI 托管：自动开始下一局")
	broadcast(room)
	schedule_bot_turn(room)


# ---------------------------------------------------------------------------
# 定时驱动：由传输层每帧调用（测试里手动调用）
# ---------------------------------------------------------------------------

## 维护服务端权威的出牌回合截止时间。只有实际行动座位发生变化时才重新计时，
## 广播、聊天、托管预览和重连不会给当前玩家续时。
func _sync_turn_timer(room: Room, now: int = -1) -> void:
	var runtime := _runtime(room)
	var current := Room.now_ms() if now < 0 else now
	if room.phase != "playing" or room.turnSeat == null:
		runtime["turnAt"] = 0
		runtime["turnSeat"] = -1
		room.turnDeadline = 0
		return
	var seat := int(room.turnSeat)
	# 机器人由原有 1.5 秒节奏推进，不占用真人 30 秒超时窗口。
	var player: Variant = _seat_player(room, seat)
	if player == null or bool(player.get("isBot", false)):
		runtime["turnAt"] = 0
		runtime["turnSeat"] = -1
		room.turnDeadline = 0
		return
	if int(runtime["turnSeat"]) != seat or int(runtime["turnAt"]) <= 0:
		runtime["turnSeat"] = seat
		runtime["turnAt"] = current + TURN_TIMEOUT_MS
	room.turnDeadline = int(runtime["turnAt"])


func _handle_turn_timeout(room: Room, now: int) -> void:
	var runtime := _runtime(room)
	if room.phase != "playing" or room.turnSeat == null:
		_sync_turn_timer(room, now)
		return
	var seat := int(room.turnSeat)
	if not AutomationPlanner.should_handle_timeout(
		room.phase,
		room.turnSeat,
		int(runtime["turnSeat"]),
		int(runtime["turnAt"]),
		now,
	):
		return
	var player: Variant = _seat_player(room, seat)
	if player == null:
		runtime["turnAt"] = 0
		runtime["turnSeat"] = -1
		room.turnDeadline = 0
		return
	# 先清掉旧截止时间；动作完成后再由 _sync_turn_timer 为下一位开始完整 30 秒。
	runtime["turnAt"] = 0
	runtime["turnSeat"] = -1
	room.turnDeadline = 0
	var hand: Array = room.hands[seat]
	var legal_moves: Array = []
	if room.currentCombo == null or room.currentCombo.is_empty():
		legal_moves = _sorted_hint_moves(room, hand)
	var timeout_plan := AutomationPlanner.timeout_action(
		room.currentCombo,
		not legal_moves.is_empty(),
	)
	match str(timeout_plan["action"]):
		"pass":
			room.commit_pass(player, str(timeout_plan["reason"]))
		"play":
			var move: Dictionary = legal_moves[0]
			room.commit_play(player, move["cards"], move["combo"])
			room.push_history("%s %s" % [str(player["name"]), str(timeout_plan["reason"])])
		_:
			# 理论上非空手牌一定能领出；保留兜底避免异常牌局永久停表。
			_sync_turn_timer(room, now)
			broadcast(room, now)
			return
	broadcast(room, now)


func tick(now: int = -1) -> void:
	var current := Room.now_ms() if now < 0 else now
	var codes: Array = rooms.keys()
	for code in codes:
		if not rooms.has(code):
			continue
		var room: Room = rooms[code]
		var runtime := _runtime(room)
		_sync_turn_timer(room, current)
		if int(runtime["turnAt"]) > 0 and int(runtime["turnAt"]) <= current:
			_handle_turn_timeout(room, current)
		var guard := 0
		while int(runtime["botAt"]) > 0 and int(runtime["botAt"]) <= current and guard < 500:
			runtime["botAt"] = 0
			guard += 1
			_run_bot_step(room)
			broadcast(room)
			schedule_bot_turn(room, current)
		if int(runtime["autoPlayAt"]) > 0 and int(runtime["autoPlayAt"]) <= current:
			runtime["autoPlayAt"] = 0
			_run_auto_play(room)
			# 托管动作可能把回合交给机器人；马上补排一次，避免同一 tick
			# 结束前这段时间完全没有计时任务，导致下一手无人推进。
			schedule_bot_turn(room, current)
		if int(runtime["autoRestartAt"]) > 0 and int(runtime["autoRestartAt"]) <= current:
			runtime["autoRestartAt"] = 0
			_run_auto_restart(room)


## 计算正常斗地主式“提示”，不落子。
## 有合法压制牌时一定返回可出牌组；只有确实压不过时才返回 pass。
func hint_for(room: Room, seat: int, hint_index: int = 0) -> Variant:
	if room.phase == "landlordCardSelection":
		if room.pending_group_picks(seat) <= 0:
			return null
		var group = Agent.choose_bot_group(room, seat)
		if group == null:
			return null
		return {
			"action": "claimGroup",
			"groupId": group["id"],
			"groupIndex": _group_index(str(group["id"])),
			"cards": Cards.cards_to_dicts(group["cards"]),
			"label": "第 %d 组地主牌" % _group_index(str(group["id"])),
		}
	if room.phase == "firstPlayerSelection":
		if not room.is_landlord_seat(seat):
			return null
		var candidates: Array = room.firstPlayerCandidates
		var first_seat = seat if candidates.has(seat) else (candidates[0] if not candidates.is_empty() else null)
		if first_seat == null:
			return null
		return {
			"action": "firstPlayer",
			"firstSeat": int(first_seat),
			"cards": [],
			"label": "由 %s 先出" % room.seat_player_name(int(first_seat)),
		}
	if room.phase != "playing" or room.turnSeat == null or int(room.turnSeat) != seat:
		return null
	var hand: Array = room.hands[seat] if seat >= 0 and seat < room.hands.size() else []
	var hinted_moves := _sorted_hint_moves(room, hand)
	if hinted_moves.is_empty():
		if room.currentCombo != null and not room.currentCombo.is_empty():
			return {
				"action": "pass", "cards": [], "combo": null, "label": "要不起",
				"hintIndex": 0, "hintCount": 0,
			}
		return null
	var hint_count := hinted_moves.size()
	var safe_index := wrapi(hint_index, 0, hint_count)
	var move: Dictionary = hinted_moves[safe_index]
	return {
		"action": "play",
		"cards": Cards.cards_to_dicts(move["cards"]),
		"combo": Combo.public_combo(move["combo"]),
		"label": str(move["combo"].get("label", "")),
		"hintIndex": safe_index,
		"hintCount": hint_count,
	}


func _hint_moves(room: Room, hand: Array) -> Array:
	var legal: Array = []
	for move in Movegen.generate_moves(hand):
		if room.can_beat_current(move["combo"]):
			legal.append(move)
	return legal


## 生成提示候选：先去重同一组实体牌，再优先保留完整对子/三张/炸弹结构。
## 领出时拆三张或拆炸弹会被显著惩罚，避免把 333 提示成单张 3。
func _sorted_hint_moves(room: Room, hand: Array) -> Array:
	var hand_counts: Dictionary = {}
	for card in hand:
		hand_counts[card.rank] = int(hand_counts.get(card.rank, 0)) + 1
	var unique: Array = []
	var seen: Dictionary = {}
	for move in _hint_moves(room, hand):
		var signature := _cards_signature(move["cards"])
		if seen.has(signature):
			continue
		seen[signature] = true
		unique.append(move)
	var leading: bool = room.currentCombo == null or room.currentCombo.is_empty()
	Util.stable_sort(unique, func(first: Dictionary, second: Dictionary) -> int:
		var first_bomb: bool = first["combo"].get("type") == "bomb"
		var second_bomb: bool = second["combo"].get("type") == "bomb"
		if first_bomb != second_bomb:
			return 1 if first_bomb else -1
		var first_break := _hint_break_penalty(first["cards"], hand_counts)
		var second_break := _hint_break_penalty(second["cards"], hand_counts)
		if first_break != second_break:
			return first_break - second_break
		if leading:
			# 领出先给结构完整的牌型，避免“333+7”越过纯三张 333。
			var first_attached: bool = str(first["combo"].get("attachType", "none")) != "none"
			var second_attached: bool = str(second["combo"].get("attachType", "none")) != "none"
			if first_attached != second_attached:
				return 1 if first_attached else -1
			# 同分时优先自然的大组合，例如完整顺子、连对和飞机，而不是拆开后的小牌。
			var first_structure := _hint_structure_score(first["combo"])
			var second_structure := _hint_structure_score(second["combo"])
			if first_structure != second_structure:
				return second_structure - first_structure
		var first_rank := int(Util.default(first["combo"].get("b"), first["combo"].get("mainRank", 0)))
		var second_rank := int(Util.default(second["combo"].get("b"), second["combo"].get("mainRank", 0)))
		if first_rank != second_rank:
			return first_rank - second_rank
		var first_count: int = first["cards"].size()
		var second_count: int = second["cards"].size()
		if first_count != second_count:
			# 领出时优先完整牌组；跟牌时仍优先更节省牌的合法组合。
			return (second_count - first_count) if leading else (first_count - second_count)
		return str(first["combo"].get("key", "")).naturalnocasecmp_to(str(second["combo"].get("key", "")))
	)
	return unique


func _hint_structure_score(combo: Dictionary) -> int:
	match str(combo.get("type", "")):
		"plane", "straight", "pairStraight":
			return 40
		"bomb":
			return 30
		"attachment":
			return 20 if str(combo.get("attachType", "none")) == "none" else 10
		"pair":
			return 8
		_:
			return 0


func _hint_break_penalty(cards: Array, hand_counts: Dictionary) -> int:
	var used: Dictionary = {}
	for card in cards:
		used[card.rank] = int(used.get(card.rank, 0)) + 1
	var penalty := 0
	for rank in used.keys():
		var total := int(hand_counts.get(rank, 0))
		var count := int(used[rank])
		if count >= total:
			continue
		var remaining := total - count
		if total >= 4:
			penalty += 120 + remaining * 12
		elif total == 3:
			penalty += 80 + remaining * 10
		elif total == 2:
			penalty += 24 + remaining * 6
	return penalty


func _cards_signature(cards: Array) -> String:
	var ids: Array = []
	for card in cards:
		ids.append(str(card.id))
	ids.sort()
	return ",".join(ids)

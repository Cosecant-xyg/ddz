extends RefCounted
## 玩家操作处理：对应网页版 server.js 的 handleAction（去掉 HTTP 读写与广播）。
## 返回 { "ok": bool, "statusCode": int, "error": String, "state"/"combos"/... }。
## 广播、机器人调度与 AI 托管由服务器层在收到结果后处理。

const Cards = preload("res://scripts/core/cards.gd")
const Combo = preload("res://scripts/core/combo.gd")
const LandlordPhaseActions = preload("res://scripts/server/landlord_phase_actions.gd")
const RoomAdmin = preload("res://scripts/server/room_admin.gd")
const RoomSocial = preload("res://scripts/server/room_social.gd")
const Room = preload("res://scripts/room/room.gd")
const State = preload("res://scripts/room/state.gd")



static func _error(message: String, status_code: int = 400, extra: Dictionary = {}) -> Dictionary:
	var result := { "ok": false, "statusCode": status_code, "error": message }
	for key in extra.keys():
		result[key] = extra[key]
	return result


static func _ok(room: Room, player_id, extra: Dictionary = {}) -> Dictionary:
	var result := { "ok": true, "statusCode": 200, "state": State.build_state(room, player_id) }
	for key in extra.keys():
		result[key] = extra[key]
	return result


static func _is_blank(value) -> bool:
	return value == null or (typeof(value) == TYPE_STRING and value == "")


static func _int_or(value, fallback: int = -1) -> int:
	if typeof(value) == TYPE_INT:
		return value
	if typeof(value) == TYPE_FLOAT:
		return int(value)
	if typeof(value) == TYPE_STRING and value.is_valid_int():
		return int(value)
	return fallback


static func normalize_chat_text(input) -> String:
	return RoomSocial.normalize_chat_text(input)


static func cards_from_ids(room: Room, seat: int, ids: Array) -> Dictionary:
	var hand_map: Dictionary = {}
	for card in room.hands[seat]:
		hand_map[card.id] = card
	var cards: Array = []
	for id in ids:
		if not hand_map.has(id):
			return { "error": "选牌不在你的手牌中" }
		cards.append(hand_map[id])
	return { "cards": cards }


static func _finish_action(room: Room, player_id, result: Dictionary) -> Dictionary:
	if not bool(result.get("ok", false)):
		return result
	var extra := result.duplicate()
	extra.erase("ok")
	extra.erase("statusCode")
	return _ok(room, player_id, extra)


static func combo_options(room: Room, combos: Array) -> Array:
	var result: Array = []
	for combo in combos:
		var item = Combo.public_combo(combo)
		item["beatsCurrent"] = room.can_beat_current(combo)
		result.append(item)
	return result


static func handle(room: Room, player_id, body: Dictionary) -> Dictionary:
	var action := str(body.get("action", "")).strip_edges()
	var player = room.players.get(player_id)
	if player == null:
		return _error("玩家未在房间内", 403)
	var seat := int(player["seat"])

	if action == "chat":
		return _finish_action(room, player_id, RoomSocial.chat(room, player, body))

	if action == "gift":
		return _finish_action(room, player_id, RoomSocial.gift(room, player, body))

	if action == "moveSeat":
		return _finish_action(room, player_id, RoomAdmin.move_self(room, player_id, player, body))

	if action == "adminMoveSeat":
		return _finish_action(room, player_id, RoomAdmin.move_seat(room, player_id, body))

	if action == "adminKick":
		return _finish_action(room, player_id, RoomAdmin.kick(room, player_id, seat, body))

	if action == "setTestConfig":
		return _finish_action(room, player_id, RoomAdmin.set_test_config(room, player_id, body))

	if action == "addBots":
		return _finish_action(room, player_id, RoomAdmin.add_bots(room))

	if action == "start" or action == "restart":
		return _finish_action(room, player_id, RoomAdmin.start_round(room, player_id, action))

	if action == "assignLandlord":
		return _finish_action(room, player_id, LandlordPhaseActions.assign_landlord(room, player, body))

	if action == "claimLandlordGroup":
		return _finish_action(room, player_id, LandlordPhaseActions.claim_landlord_group(room, player, str(body.get("groupId", ""))))

	if action == "selectFirstPlayer":
		return _finish_action(room, player_id, LandlordPhaseActions.select_first_player(room, player, body.get("firstSeat")))

	if action == "bid":
		return _finish_action(room, player_id, LandlordPhaseActions.bid(room, player, body.get("score")))
	if action == "preview":
		var ids: Array = body.get("cardIds", [])
		if ids.is_empty():
			return { "ok": true, "statusCode": 200, "combos": [] }
		var unique: Dictionary = {}
		for id in ids:
			unique[id] = true
		if unique.size() != ids.size():
			return _error("不能重复选择同一张牌")
		var picked := cards_from_ids(room, seat, ids)
		if picked.has("error"):
			return _error(str(picked["error"]))
		return { "ok": true, "statusCode": 200, "combos": combo_options(room, Combo.list_combos(picked["cards"])) }

	if action == "play":
		if room.phase != "playing":
			return _error("当前不是出牌阶段", 409)
		if room.turnSeat != seat:
			return _error("还没轮到你出牌", 409)
		var ids: Array = body.get("cardIds", [])
		if ids.is_empty():
			return _error("请选择要出的牌")
		var unique: Dictionary = {}
		for id in ids:
			unique[id] = true
		if unique.size() != ids.size():
			return _error("不能重复选择同一张牌")
		var picked := cards_from_ids(room, seat, ids)
		if picked.has("error"):
			return _error(str(picked["error"]))
		var cards: Array = picked["cards"]

		var combos := Combo.list_combos(cards)
		if combos.is_empty():
			return _error("这组牌型不合法")

		var declared_key := str(body.get("declaredKey", body.get("comboKey", "")))
		var combo = null
		if declared_key != "":
			for item in combos:
				if str(item["key"]) == declared_key:
					combo = item
					break
			if combo == null:
				return _error("声明的牌型与选牌不符", 400, { "combos": combo_options(room, combos) })
		elif combos.size() == 1:
			combo = combos[0]
		else:
			return _error("这组牌有多种解释，请先选择牌型声明", 400, { "combos": combo_options(room, combos) })

		if not room.can_beat_current(combo):
			return _error("这手牌压不过上家")

		room.commit_play(player, cards, combo)
		return _ok(room, player_id)

	if action == "pass":
		if room.phase != "playing":
			return _error("当前不是出牌阶段", 409)
		if room.turnSeat != seat:
			return _error("还没轮到你不要", 409)
		if room.currentCombo == null or room.currentCombo.is_empty():
			return _error("这一轮必须先出牌，不能直接不要", 409)
		room.commit_pass(player)
		return _ok(room, player_id)

	return _error("未知操作")

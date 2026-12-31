extends RefCounted
## 玩家操作校验与处理。
## 返回 { "ok": bool, "statusCode": int, "error": String, "state"/"combos"/... }。
## 广播、机器人调度与 AI 托管由服务器层在收到结果后处理。

const Combo = preload("res://scripts/core/combo.gd")
const LandlordPhaseActions = preload("res://scripts/server/landlord_phase_actions.gd")
const PlayingPhaseActions = preload("res://scripts/server/playing_phase_actions.gd")
const RoomAdmin = preload("res://scripts/server/room_admin.gd")
const OpenHandActions = preload("res://scripts/server/open_hand_actions.gd")
const DoubleCardActions = preload("res://scripts/server/double_card_actions.gd")
const RoomSocial = preload("res://scripts/server/room_social.gd")
const Room = preload("res://scripts/room/room.gd")
const State = preload("res://scripts/room/state.gd")



static func _error(message: String, status_code: int = 400, extra: Dictionary = {}) -> Dictionary:
	var result := { "ok": false, "statusCode": status_code, "error": message }
	for key in extra.keys():
		result[key] = extra[key]
	return result


static func _ok(room: Room, player_id, extra: Dictionary = {}) -> Dictionary:
	var result := { "ok": true, "statusCode": 200, "state": State.build_state(room, player_id, false) }
	for key in extra.keys():
		result[key] = extra[key]
	return result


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

	if action == "exchangeResources":
		return _finish_action(room, player_id, RoomSocial.exchange_resources(room, player, body))

	if action == "moveSeat":
		return _finish_action(room, player_id, RoomAdmin.move_self(room, player_id, player, body))

	if action == "adminMoveSeat":
		return _finish_action(room, player_id, RoomAdmin.move_seat(room, player_id, body))

	if action == "renameBot":
		return _finish_action(room, player_id, RoomAdmin.rename_bot(room, player_id, body))

	if action == "adminKick":
		return _finish_action(room, player_id, RoomAdmin.kick(room, player_id, seat, body))

	if action == "setTestConfig":
		return _finish_action(room, player_id, RoomAdmin.set_test_config(room, player_id, body))

	if action == "addBots":
		return _finish_action(room, player_id, RoomAdmin.add_bots(room, str(body.get("aiLevel", "classic"))))

	if action == "setReady":
		return _finish_action(room, player_id, RoomAdmin.set_ready(room, player_id, body))

	if action == "setAvatar":
		return _finish_action(room, player_id, RoomAdmin.set_avatar(room, player_id, body))

	if action == "setShowHandToSpectators":
		return _finish_action(room, player_id, RoomAdmin.set_show_hand_to_spectators(room, player_id, body))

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
	if action == "declareOpenHand":
		return _finish_action(room, player_id, OpenHandActions.declare(room, player))

	if action == "useDoubleCard":
		return _finish_action(room, player_id, DoubleCardActions.use(room, player))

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

		return _finish_action(room, player_id, PlayingPhaseActions.play(room, player, cards, combo))

	if action == "pass":
		return _finish_action(room, player_id, PlayingPhaseActions.pass_turn(room, player))

	return _error("未知操作")

extends RefCounted
## 玩家操作处理：对应网页版 server.js 的 handleAction（去掉 HTTP 读写与广播）。
## 返回 { "ok": bool, "statusCode": int, "error": String, "state"/"combos"/... }。
## 广播、机器人调度与 AI 托管由服务器层在收到结果后处理。

const Cards = preload("res://scripts/core/cards.gd")
const Combo = preload("res://scripts/core/combo.gd")
const RoomAdmin = preload("res://scripts/server/room_admin.gd")
const Room = preload("res://scripts/room/room.gd")
const Seats = preload("res://scripts/core/seats.gd")
const State = preload("res://scripts/room/state.gd")
const Util = preload("res://scripts/core/util.gd")

const INITIAL_SCORE := 100
const MAX_CHAT_LENGTH := 80

const GIFT_ITEMS: Dictionary = {
	"egg": { "id": "egg", "name": "臭鸡蛋", "price": 1 },
	"tomato": { "id": "tomato", "name": "烂番茄", "price": 10 },
	"flower": { "id": "flower", "name": "鲜花", "price": 100 },
	"silver": { "id": "silver", "name": "白银", "price": 1000 },
	"gold": { "id": "gold", "name": "黄金", "price": 1000000 },
	"diamond": { "id": "diamond", "name": "钻石", "price": 1000000000 },
}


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
	var text := str(input if input != null else "").strip_edges()
	if text.length() > MAX_CHAT_LENGTH:
		text = text.substr(0, MAX_CHAT_LENGTH)
	return text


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


static func _finish_admin(room: Room, player_id, result: Dictionary) -> Dictionary:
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
		var text := normalize_chat_text(body.get("text"))
		if text == "":
			return _error("聊天内容不能为空")
		room.push_chat_message(player, text)
		return _ok(room, player_id)

	if action == "gift":
		var raw_target = body.get("targetSeat")
		if _is_blank(raw_target):
			return _error("请选择礼物接收者")
		var item_id := str(body.get("itemId", ""))
		if not GIFT_ITEMS.has(item_id):
			return _error("礼物不存在")
		var item: Dictionary = GIFT_ITEMS[item_id]
		var raw_target_seat = body.get("targetSeat")
		if not Util.is_int(raw_target_seat) or int(raw_target_seat) == seat:
			return _error("请选择其他玩家作为礼物接收者")
		var target_seat := int(raw_target_seat)
		var target = Seats.player_at(room, target_seat)
		if target == null:
			return _error("接收者不在房间内", 409)
		var sender_score := float(player["score"]) if Util.is_number(player["score"]) else float(INITIAL_SCORE)
		if sender_score < float(item["price"]):
			return _error("分数不足，%s需要 %s 分" % [str(item["name"]), Room.format_score(item["price"])], 409)
		player["score"] = sender_score - float(item["price"])
		target["score"] = (float(target["score"]) if Util.is_number(target["score"]) else float(INITIAL_SCORE)) + float(item["price"])
		room.giftSeq += 1
		var gift := {
			"id": "gift-%d-%d" % [Room.now_ms(), room.giftSeq],
			"fromSeat": seat,
			"fromName": player["name"],
			"toSeat": target_seat,
			"toName": target["name"],
			"itemId": item["id"],
			"itemName": item["name"],
			"price": item["price"],
			"ts": Room.now_ms(),
		}
		room.giftEvents.append(gift)
		if room.giftEvents.size() > 20:
			room.giftEvents.pop_front()
		var event := gift.duplicate()
		event["type"] = "gift"
		room.push_history("%s 向 %s 投掷了 %s（%s 分）" % [
			str(player["name"]),
			str(target["name"]),
			str(item["name"]),
			Room.format_score(item["price"]),
		], event)
		return _ok(room, player_id, { "gift": gift })

	if action == "moveSeat":
		return _finish_admin(room, player_id, RoomAdmin.move_self(room, player_id, player, body))

	if action == "adminMoveSeat":
		return _finish_admin(room, player_id, RoomAdmin.move_seat(room, player_id, body))

	if action == "adminKick":
		return _finish_admin(room, player_id, RoomAdmin.kick(room, player_id, seat, body))

	if action == "setTestConfig":
		return _finish_admin(room, player_id, RoomAdmin.set_test_config(room, player_id, body))

	if action == "addBots":
		return _finish_admin(room, player_id, RoomAdmin.add_bots(room))

	if action == "start" or action == "restart":
		return _finish_admin(room, player_id, RoomAdmin.start_round(room, player_id, action))
	if action == "assignLandlord":
		if room.phase != "landlordAssignment" or room.pendingAssignmentSeat != seat:
			return _error("当前不由你指定地主", 409)
		var raw_target = body.get("targetSeat")
		var has_target: bool = not _is_blank(raw_target)
		if has_target:
			var target_seat := _int_or(raw_target)
			if not Util.is_int(raw_target) or target_seat < 0 or target_seat >= room.seats.size():
				return _error("指定的座位不存在")
			if target_seat == seat or int(room.markerCounts[target_seat]) > 0 or room.is_landlord_seat(target_seat):
				return _error("只能指定没有地主标记牌的玩家")
			room.landlordEntitlements[seat] = int(room.landlordEntitlements[seat]) - 1
			room.landlordEntitlements[target_seat] = int(room.landlordEntitlements[target_seat]) + 1
			room.set_landlord_seats(room.landlordSeats + [target_seat])
			room.push_history("%s 指定 %s 成为地主" % [str(player["name"]), room.seat_player_name(target_seat)])
		else:
			room.push_history("%s 自己保留全部地主名额" % str(player["name"]))

		if has_target and int(room.landlordEntitlements[seat]) > 1:
			room.push_history("%s 还可以继续指定地主" % str(player["name"]))
		else:
			room.begin_landlord_card_selection()
		return _ok(room, player_id)

	if action == "claimLandlordGroup":
		if room.phase != "landlordCardSelection":
			return _error("当前不是选择地主牌阶段", 409)
		if not room.is_landlord_seat(seat) or room.pending_group_picks(seat) <= 0:
			return _error("你没有待选择的地主牌组", 409)
		var group_id := str(body.get("groupId", ""))
		var group = null
		for item in room.landlordGroups:
			if str(item["id"]) == group_id:
				group = item
				break
		if group == null:
			return _error("地主牌组不存在", 404)
		if group["claimedBy"] != null:
			return _error("第 %d 组地主牌已被 %s 选走，请选择另一组" % [
				int(group_id.split("-")[1]),
				room.seat_player_name(int(group["claimedBy"])),
			], 409)
		room.claim_landlord_group(seat, group)
		return _ok(room, player_id)

	if action == "selectFirstPlayer":
		if room.phase != "firstPlayerSelection" or not room.is_landlord_seat(seat):
			return _error("当前不由你决定首次出牌玩家", 409)
		var raw_first = body.get("firstSeat")
		var first_seat := _int_or(raw_first)
		if not Util.is_int(raw_first) or not room.firstPlayerCandidates.has(first_seat):
			return _error("只能从并列候选地主中选择")
		room.push_history("%s 决定了首次出牌玩家" % str(player["name"]))
		room.start_playing(first_seat)
		return _ok(room, player_id)

	if action == "bid":
		if room.phase != "bidding":
			return _error("当前不是叫分阶段", 409)
		if room.bidTurnSeat != seat:
			return _error("还没轮到你叫分", 409)
		var raw_score = body.get("score")
		var score := _int_or(raw_score)
		if not Util.is_int(raw_score) or score < 0 or score > 3:
			return _error("叫分必须是 0 到 3")
		if room.bids[seat] != null:
			return _error("你已经叫过分了", 409)
		room.bids[seat] = score
		room.push_history("%s 选择了 %s" % [str(player["name"]), "不叫" if score == 0 else "%d 分" % score])
		room.bidTurnSeat = (seat + 1) % room.seats.size()
		var all_bid := true
		for bid in room.bids:
			if bid == null:
				all_bid = false
				break
		if all_bid:
			room.resolve_bidding()
		return _ok(room, player_id)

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

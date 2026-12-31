extends RefCounted
## 结算剩余手牌、调试手牌和托管预览的纯快照构建。

const Cards = preload("res://scripts/core/cards.gd")
const Combo = preload("res://scripts/core/combo.gd")


static func remaining(room, viewer_seat: int = -1, is_spectator: bool = false) -> Array:
	var result: Array = []
	if room.phase != "ended":
		return result
	for seat in room.seats.size():
		var player_id = room.seats[seat]
		if player_id == null or player_id == "" or room.hands[seat].is_empty():
			continue
		var player = room.players.get(player_id)
		var visible := not is_spectator or spectator_hand_visible(room, seat)
		var cards: Array = Cards.cards_to_dicts(room.hands[seat]) if visible else hidden_cards(seat, room.hands[seat].size())
		result.append({
			"seat": seat,
			"name": str(player["name"]) if player != null else room.seat_player_name(seat),
			"role": "地主" if room.is_landlord_seat(seat) else "农民",
			"isBot": bool(player != null and player.get("isBot", false)),
			"visible": visible,
			"cards": cards,
		})
	return result


static func hidden_cards(seat: int, count: int) -> Array:
	var result: Array = []
	for index in maxi(0, count):
		result.append({
			"id": "hidden-%d-%d" % [seat, index],
			"hidden": true,
		})
	return result


static func spectator_hand_visible(room, seat: int) -> bool:
	if room == null or seat < 0 or seat >= room.seats.size():
		return false
	var player_id = room.seats[seat]
	if player_id == null or str(player_id) == "":
		return false
	var player = room.players.get(player_id)
	if player != null and bool(player.get("isBot", false)):
		return true
	if player != null and bool(player.get("showHandToSpectators", false)):
		return true
	return room.openHandSeats.has(seat)


static func spectator_hands(room, viewer_seat: int) -> Array:
	var result: Array = []
	if room == null:
		return result
	for seat in room.seats.size():
		var player_id = room.seats[seat]
		if player_id == null or str(player_id) == "":
			continue
		var cards: Array = room.hands[seat] if seat < room.hands.size() else []
		var player = room.players.get(player_id)
		var visible := spectator_hand_visible(room, seat)
		result.append({
			"seat": seat,
			"id": str(player_id),
			"name": str(player["name"]) if player != null else room.seat_player_name(seat),
			"role": "地主" if room.is_landlord_seat(seat) else "农民",
			"isBot": bool(player != null and player.get("isBot", false)),
			"visible": visible,
			"viewerSeat": seat == viewer_seat,
			"cardCount": cards.size(),
			"cards": Cards.cards_to_dicts(cards) if visible else hidden_cards(seat, cards.size()),
		})
	return result


static func sanitize_archive_for_spectator(room, archive: Dictionary) -> Dictionary:
	var result: Dictionary = archive.duplicate(true)
	var archived_players := {}
	for player in result.get("players", []):
		if typeof(player) == TYPE_DICTIONARY:
			archived_players[int(player.get("seat", -1))] = player
	var open_seats := _archive_open_hand_seats(result)
	var hidden_seats: Array = []
	var max_seat: int = room.seats.size() if room != null else 0
	for seat_value in archived_players.keys():
		max_seat = maxi(max_seat, int(seat_value) + 1)
	for seat in max_seat:
		var archived_player: Dictionary = archived_players.get(seat, {})
		var player_id = str(archived_player.get("id", ""))
		var current_player = room.players.get(player_id) if room != null and player_id != "" else null
		var is_bot := bool(archived_player.get("isBot", false)) \
			or bool(current_player != null and current_player.get("isBot", false))
		var visible := is_bot or open_seats.has(seat)
		if not visible and not is_bot:
			if current_player != null:
				visible = bool(current_player.get("showHandToSpectators", false))
			else:
				visible = bool(archived_player.get("showHandToSpectators", false))
		if not visible:
			hidden_seats.append(seat)
	var hidden_set := {}
	for seat in hidden_seats:
		hidden_set[seat] = true
	var remaining_list: Array = result.get("remainingHands", [])
	for hand in remaining_list:
		if typeof(hand) != TYPE_DICTIONARY:
			continue
		var seat := int(hand.get("seat", -1))
		if hidden_set.has(seat):
			var cards: Array = hand.get("cards", []) if typeof(hand.get("cards", [])) == TYPE_ARRAY else []
			hand["cards"] = hidden_cards(seat, cards.size())
	var initial_hands: Array = result.get("initialHands", [])
	for seat in initial_hands.size():
		if hidden_set.has(seat) and typeof(initial_hands[seat]) == TYPE_ARRAY:
			initial_hands[seat] = hidden_cards(seat, initial_hands[seat].size())
	result["openHandSeats"] = open_seats
	result["hiddenHands"] = hidden_seats
	return result


static func sanitize_archives_for_spectator(room, archives: Array) -> Array:
	var result: Array = []
	for archive in archives:
		if typeof(archive) == TYPE_DICTIONARY:
			result.append(sanitize_archive_for_spectator(room, archive))
	return result


static func _archive_open_hand_seats(archive: Dictionary) -> Array:
	var result: Array = []
	var raw = archive.get("openHandSeats", [])
	if typeof(raw) == TYPE_DICTIONARY:
		for seat_value in raw.keys():
			if bool(raw[seat_value]):
				result.append(int(seat_value))
	elif typeof(raw) == TYPE_ARRAY:
		for seat_value in raw:
			result.append(int(seat_value))
	result.sort()
	return result


static func viewer_hand(room, viewer_seat: int, is_player: bool, is_spectator: bool) -> Array:
	if room == null or viewer_seat < 0 or viewer_seat >= room.hands.size():
		return []
	var cards: Array = room.hands[viewer_seat]
	if is_player:
		return Cards.cards_to_dicts(cards)
	if not is_spectator:
		return []
	if spectator_hand_visible(room, viewer_seat):
		return Cards.cards_to_dicts(cards)
	return hidden_cards(viewer_seat, cards.size())


static func open_hands(room, viewer_seat: int) -> Array:
	var result: Array = []
	var seats: Array = room.openHandSeats.keys()
	seats.sort()
	for seat_value in seats:
		var seat := int(seat_value)
		if seat < 0 or seat >= room.seats.size() or seat == viewer_seat:
			continue
		var player_id = room.seats[seat]
		if player_id == null or player_id == "" or room.hands[seat].is_empty():
			continue
		var player = room.players.get(player_id)
		result.append({
			"seat": seat,
			"name": str(player["name"]) if player != null else room.seat_player_name(seat),
			"role": "地主" if room.is_landlord_seat(seat) else "农民",
			"cards": Cards.cards_to_dicts(room.hands[seat]),
		})
	return result


static func debug(room, viewer_seat: int, is_debug_viewer: bool) -> Array:
	var result: Array = []
	if not is_debug_viewer:
		return result
	for seat in room.seats.size():
		var player_id = room.seats[seat]
		if player_id == null or player_id == "" or seat == viewer_seat:
			continue
		var player = room.players.get(player_id)
		if player == null or not player.get("isBot", false):
			continue
		result.append({
			"seat": seat,
			"name": player["name"],
			"role": "地主" if room.is_landlord_seat(seat) else "农民",
			"cards": Cards.cards_to_dicts(room.hands[seat]),
		})
	return result


static func preview(room, viewer_seat: int, is_player: bool = true):
	if not is_player or room.autoPlayPreview == null or int(room.autoPlayPreview["seat"]) != viewer_seat:
		return null
	return {
		"seat": room.autoPlayPreview["seat"],
		"action": room.autoPlayPreview.get("action"),
		"groupId": room.autoPlayPreview.get("groupId"),
		"groupIndex": room.autoPlayPreview.get("groupIndex"),
		"firstSeat": room.autoPlayPreview.get("firstSeat"),
		"label": room.autoPlayPreview.get("label"),
		"cards": Cards.cards_to_dicts(room.autoPlayPreview.get("cards", [])),
		"combo": Combo.public_combo(room.autoPlayPreview.get("combo")),
		"deadline": room.autoPlayPreview.get("deadline"),
		"remainingMs": maxi(0, int(room.autoPlayPreview.get("deadline", 0)) - room.now_ms()),
	}

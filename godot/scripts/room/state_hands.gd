extends RefCounted
## 结算剩余手牌、调试手牌和托管预览的纯快照构建。

const Cards = preload("res://scripts/core/cards.gd")
const Combo = preload("res://scripts/core/combo.gd")


static func remaining(room) -> Array:
	var result: Array = []
	if room.phase != "ended":
		return result
	for seat in room.seats.size():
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

extends RefCounted
## 手牌一览纯模型：把房间快照整理为记牌器条目，不涉及节点与网络。
## 明牌/调试手牌统一以 debugHands 优先、remainingHands 兜底。

const TableExportModel = preload("res://scripts/ui/table_export_model.gd")


static func build(room_state: Dictionary) -> Array:
	var viewer_seat := int(room_state.get("viewerSeat", -1))
	var by_seat: Dictionary = {}
	for hand in room_state.get("debugHands", []):
		if typeof(hand) == TYPE_DICTIONARY:
			by_seat[int(hand.get("seat", -1))] = hand
	for hand in room_state.get("remainingHands", []):
		if typeof(hand) == TYPE_DICTIONARY and not by_seat.has(int(hand.get("seat", -1))):
			by_seat[int(hand.get("seat", -1))] = hand
	var result: Array = []
	for player in room_state.get("players", []):
		if typeof(player) != TYPE_DICTIONARY or bool(player.get("empty", false)):
			continue
		var seat := int(player.get("seat", 0))
		var entry := {
			"seat": seat,
			"name": str(player.get("name", "")),
			"role": "地主" if bool(player.get("isLandlord", false)) else "农民",
			"count": int(player.get("cardCount", 0)),
			"cards": null,
			"cards_text": "",
		}
		var cards = null
		if seat == viewer_seat:
			cards = room_state.get("yourHand", [])
		elif by_seat.has(seat):
			cards = by_seat[seat].get("cards", [])
		if cards != null:
			entry["cards"] = cards
			entry["count"] = (cards as Array).size()
			entry["cards_text"] = _cards_text(cards)
		result.append(entry)
	return result


static func _cards_text(cards) -> String:
	if typeof(cards) != TYPE_ARRAY or (cards as Array).is_empty():
		return "（无手牌）"
	return TableExportModel.cards_display_text(cards)

extends RefCounted
## 开局复盘记录构建：把房间快照转换为历史文本和事件，不修改房间状态。

const Cards = preload("res://scripts/core/cards.gd")


static func build(context: Dictionary) -> Dictionary:
	var seats: Array = context["seats"]
	var players: Dictionary = context["players"]
	var landlord_seats: Array = context["landlordSeats"]
	var landlord_entitlements: Array = context["landlordEntitlements"]
	var landlord_groups: Array = context["landlordGroups"]
	var cards_visible := bool(context["cardsVisible"])
	var name_for: Callable = context["nameFor"]
	var setup_players: Array = []
	var player_parts: PackedStringArray = []
	for seat in seats.size():
		var player_id = seats[seat]
		if player_id == null or player_id == "":
			continue
		var player = players.get(player_id)
		var entitlement := int(landlord_entitlements[seat])
		var name: String = str(player["name"]) if player != null else str(name_for.call(seat))
		var role := "地主" if landlord_seats.has(seat) else "农民"
		setup_players.append({
			"seat": seat,
			"name": name,
			"role": role,
			"entitlement": entitlement,
		})
		player_parts.append("%s（%s%s）" % [
			name,
			role,
			("×%d" % entitlement) if entitlement > 1 else "",
		])
	var group_items: Array = []
	var group_parts: PackedStringArray = []
	for index in landlord_groups.size():
		var group: Dictionary = landlord_groups[index]
		var seat = group["claimedBy"]
		var name = null if seat == null else str(name_for.call(seat))
		group_items.append({
			"groupId": group["id"],
			"index": index + 1,
			"seat": seat,
			"name": name,
			"role": null if seat == null else ("地主" if landlord_seats.has(int(seat)) else "农民"),
			"cards": Cards.cards_to_dicts(group["cards"]) if cards_visible else [],
		})
		group_parts.append("%s 第%d组：%s" % [
			name if name != null else "未选择",
			index + 1,
			Cards.format_cards(group["cards"]) if cards_visible else "已隐藏",
		])
	return {
		"text": "开局身份：%s；地主牌：%s" % ["、".join(player_parts), "；".join(group_parts)],
		"event": {
			"type": "setup",
			"players": setup_players,
			"landlordGroups": group_items,
		},
	}

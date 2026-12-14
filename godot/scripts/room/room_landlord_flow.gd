extends RefCounted
## 地主流程查询：集中构建 AI 计划所需上下文，不执行选组或状态写入。

const Seats = preload("res://scripts/core/seats.gd")
const Planner = preload("res://scripts/game/landlord_group_planner.gd")


static func landlord_bots(room) -> Array:
	var result: Array = []
	for seat in room.landlordSeats:
		result.append(Seats.player_at(room, seat))
	return result


static func all_landlords_are_bots(room) -> bool:
	for player in landlord_bots(room):
		if player == null or not player.get("isBot", false):
			return false
	return true


static func planner_context(room) -> Dictionary:
	var names: Array = []
	for seat in room.seats.size():
		names.append(room.seat_player_name(seat))
	return {
		"landlordSeats": room.landlordSeats,
		"landlordGroups": room.landlordGroups,
		"landlordEntitlements": room.landlordEntitlements,
		"hands": room.hands,
		"cardsVisible": room.cards_visible(),
		"allLandlordsAreBots": all_landlords_are_bots(room),
		"handFeatures": room.handFeatures,
		"seatNames": names,
		"gapInfo": room.landlord_gap_info(),
	}

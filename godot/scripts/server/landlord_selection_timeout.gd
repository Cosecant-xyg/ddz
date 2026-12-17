extends RefCounted
## 地主选牌超时：随机把剩余未领取地主牌组补齐给仍有名额的地主。

const Cards = preload("res://scripts/core/cards.gd")


static func assign_remaining(room) -> Dictionary:
	if room.phase != "landlordCardSelection":
		return { "assigned": 0, "finished": false }
	var assigned := 0
	var guard := 0
	while room.phase == "landlordCardSelection" and guard < room.landlordGroups.size() * room.landlordSeats.size() + 8:
		guard += 1
		var planned: Array = []
		for seat in room.landlordSeats:
			var remaining: int = int(room.pending_group_picks(int(seat)))
			for _index in maxi(0, remaining):
				planned.append(int(seat))
		if planned.is_empty():
			break
		var unclaimed: Array = []
		for group in room.landlordGroups:
			if group["claimedBy"] == null:
				unclaimed.append(group)
		if unclaimed.is_empty():
			break
		var seat_index := Cards.random_int(planned.size())
		var group_index := Cards.random_int(unclaimed.size())
		room.claim_landlord_group(int(planned[seat_index]), unclaimed[group_index])
		assigned += 1
	if assigned > 0:
		room.push_history("地主选牌超时，系统已随机补齐剩余 %d 组地主牌" % assigned)
	return {
		"assigned": assigned,
		"finished": room.phase != "landlordCardSelection",
	}

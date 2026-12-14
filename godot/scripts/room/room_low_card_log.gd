extends RefCounted
## 低牌提醒的纯变化检测；Room 负责写回计数并推送历史。


static func collect_changes(seats: Array, hands: Array, previous: Array,
		player_names: Array, roles: Array) -> Dictionary:
	var counts: Array = previous.duplicate()
	if counts.size() != seats.size():
		counts.resize(seats.size())
		counts.fill(null)
	var events: Array = []
	for seat in seats.size():
		var player_id = seats[seat]
		if player_id == null or player_id == "":
			continue
		var count: int = hands[seat].size()
		if count > 0 and count <= 2:
			if counts[seat] != count:
				counts[seat] = count
				events.append({
					"seat": seat,
					"name": player_names[seat],
					"role": roles[seat],
					"count": count,
				})
		elif count > 2:
			counts[seat] = null
	return { "counts": counts, "events": events }

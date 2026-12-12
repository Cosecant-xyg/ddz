extends RefCounted
## AI 托管执行边界：校验预览是否仍属于当前牌局，并把合法动作写入 Room。
##
## 本模块不广播、不维护计时器、不安排机器人；GameServer 负责这些应用调度。

const Room = preload("res://scripts/room/room.gd")


## 返回 { "handled": bool }。handled=false 表示预览过期、座位不再托管或动作不合法，
## 调用方只需恢复正常广播，不应重试这组预览。
static func execute(room: Room, preview, auto_play_seats: Dictionary) -> Dictionary:
	var plan := _normalized_plan(preview)
	if str(plan["action"]) == "none":
		return { "handled": false }
	var seat := int(plan["seat"])
	if not auto_play_seats.has(seat):
		return { "handled": false }

	match str(plan["action"]):
		"keepLandlordAssignment":
			if room.phase != "landlordAssignment" or room.pendingAssignmentSeat == null \
					or int(room.pendingAssignmentSeat) != seat:
				return { "handled": false }
			room.push_history("%s 通过 AI 托管自己保留全部地主名额（独龙）" % room.seat_player_name(seat))
			room.begin_landlord_card_selection()
			return { "handled": true }
		"claimGroup":
			if room.phase != "landlordCardSelection":
				return { "handled": false }
			var group: Variant = null
			for item in room.landlordGroups:
				if item["id"] == str(plan["groupId"]):
					group = item
					break
			if group == null or group["claimedBy"] != null or room.pending_group_picks(seat) <= 0:
				return { "handled": false }
			room.claim_landlord_group(seat, group)
			return { "handled": true }
		"firstPlayer":
			if room.phase != "firstPlayerSelection":
				return { "handled": false }
			room.start_playing(int(plan["firstSeat"]))
			return { "handled": true }
		"play":
			if room.phase != "playing" or room.turnSeat == null or int(room.turnSeat) != seat:
				return { "handled": false }
			var player: Variant = _seat_player(room, seat)
			if player == null:
				return { "handled": false }
			var cards: Variant = plan.get("cards", [])
			if cards is not Array or cards.is_empty() or plan.get("combo") == null:
				return { "handled": false }
			room.commit_play(player, cards, plan["combo"])
			return { "handled": true }
		"pass":
			if room.phase != "playing" or room.turnSeat == null or int(room.turnSeat) != seat:
				return { "handled": false }
			if room.currentCombo == null or room.currentCombo.is_empty():
				return { "handled": false }
			var player: Variant = _seat_player(room, seat)
			if player == null:
				return { "handled": false }
			room.commit_pass(player)
			return { "handled": true }
	return { "handled": false }


static func _normalized_plan(preview) -> Dictionary:
	if preview == null or typeof(preview) != TYPE_DICTIONARY:
		return { "action": "none", "seat": -1 }
	var action := str(preview.get("action", ""))
	var seat := int(preview.get("seat", -1))
	if seat < 0:
		return { "action": "none", "seat": seat }
	match action:
		"keepLandlordAssignment":
			return { "action": action, "seat": seat }
		"claimGroup":
			return { "action": action, "seat": seat, "groupId": str(preview.get("groupId", "")) }
		"firstPlayer":
			return {
				"action": action,
				"seat": seat,
				"firstSeat": int(preview.get("firstSeat", -1)),
			}
		"play":
			return {
				"action": action,
				"seat": seat,
				"cards": preview.get("cards", []),
				"combo": preview.get("combo"),
			}
		"pass":
			return { "action": action, "seat": seat }
	return { "action": "none", "seat": seat }


static func _seat_player(room: Room, seat: int) -> Variant:
	if seat < 0 or seat >= room.seats.size() or room.seats[seat] == null:
		return null
	return room.players.get(room.seats[seat])

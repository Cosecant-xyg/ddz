extends RefCounted
## 机器人动作执行器：把 BotActionPlanner 的决策安全写入 Room。
##
## 本模块不安排计时、不广播、不发送信号；GameServer 继续负责调度边界。

const Room = preload("res://scripts/room/room.gd")


## 执行一份机器人动作计划。返回 { "handled": bool }。
## 对过期、阶段不符或不属于该玩家的动作一律安全拒绝。
static func execute(room: Room, player: Dictionary, plan) -> Dictionary:
	if typeof(plan) != TYPE_DICTIONARY:
		return { "handled": false }
	var seat := int(player.get("seat", -1))
	if not _player_matches_seat(room, player, seat):
		return { "handled": false }
	if int(plan.get("seat", seat)) != seat:
		return { "handled": false }

	match str(plan.get("action", "")):
		"keepLandlordAssignment":
			if room.phase != "landlordAssignment" or room.pendingAssignmentSeat == null \
					or int(room.pendingAssignmentSeat) != seat:
				return { "handled": false }
			room.push_history("%s 自己保留全部地主名额" % str(player["name"]))
			room.begin_landlord_card_selection()
			return { "handled": true }
		"claimGroup":
			if room.phase != "landlordCardSelection" or room.pending_group_picks(seat) <= 0:
				return { "handled": false }
			var group: Variant = null
			for item in room.landlordGroups:
				if item["id"] == str(plan.get("groupId", "")):
					group = item
					break
			if group == null or group["claimedBy"] != null:
				return { "handled": false }
			room.claim_landlord_group(seat, group)
			return { "handled": true }
		"firstPlayer":
			if room.phase != "firstPlayerSelection":
				return { "handled": false }
			var first_seat := int(plan.get("firstSeat", -1))
			if first_seat < 0 or first_seat >= room.seats.size():
				return { "handled": false }
			room.start_playing(first_seat)
			return { "handled": true }
		"bid":
			if room.phase != "bidding" or room.bidTurnSeat == null \
					or int(room.bidTurnSeat) != seat or seat >= room.bids.size() \
					or room.bids[seat] != null:
				return { "handled": false }
			var score := int(plan.get("score", 0))
			if score < 0 or score > 3:
				return { "handled": false }
			room.bids[seat] = score
			room.push_history("%s 选择了 %s" % [
				str(player["name"]), "不叫" if score == 0 else "%d 分" % score,
			])
			room.bidTurnSeat = (seat + 1) % room.seats.size()
			var all_bid := true
			for bid in room.bids:
				if bid == null:
					all_bid = false
					break
			if all_bid:
				room.resolve_bidding()
			return { "handled": true }
		"play":
			if room.phase != "playing" or room.turnSeat == null or int(room.turnSeat) != seat:
				return { "handled": false }
			var cards: Variant = plan.get("cards", [])
			var combo: Variant = plan.get("combo")
			if not (cards is Array) or cards.is_empty() or combo == null:
				return { "handled": false }
			room.commit_play(player, cards, combo)
			return { "handled": true }
		"pass":
			if room.phase != "playing" or room.turnSeat == null or int(room.turnSeat) != seat:
				return { "handled": false }
			if room.currentCombo == null or room.currentCombo.is_empty():
				return { "handled": false }
			room.commit_pass(player)
			return { "handled": true }
	return { "handled": false }


static func _player_matches_seat(room: Room, player: Dictionary, seat: int) -> bool:
	if seat < 0 or seat >= room.seats.size():
		return false
	if room.seats[seat] == null or room.seats[seat] == "":
		return false
	return room.players.get(room.seats[seat]) == player

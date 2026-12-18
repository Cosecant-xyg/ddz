extends RefCounted
## 机器人动作规划：把机器人当前阶段转换为可执行动作，不修改 Room。
##
## ServerTickController 负责应用动作结果、计时、广播和信号。选组策略会复用 Agent 的随机数，
## 因此本模块只做“决策”，不承诺随机数无关。

const Combo = preload("res://scripts/core/combo.gd")
const Room = preload("res://scripts/room/room.gd")
const Agent = preload("res://scripts/ai/agent.gd")
const BotTurnPlanner = preload("res://scripts/server/bot_turn_planner.gd")


## 为机器人玩家生成当前阶段动作。返回：
## - keepLandlordAssignment
## - claimGroup + groupId/group
## - firstPlayer + firstSeat
## - bid + score
## - play + cards/combo
## - pass
## - null：当前无法决策
static func plan(room: Room, player: Dictionary, prepared: Dictionary = {}) -> Variant:
	var seat := int(player.get("seat", -1))
	if seat < 0:
		return null
	match room.phase:
		"landlordAssignment":
			return { "action": "keepLandlordAssignment", "seat": seat }
		"landlordCardSelection":
			var group: Variant = _planned_group(room, seat)
			if group == null:
				group = Agent.choose_bot_group(room, seat)
			if group == null:
				group = _first_unclaimed_group(room)
			if group == null:
				return null
			return { "action": "claimGroup", "seat": seat, "group": group, "groupId": str(group["id"]) }
		"firstPlayerSelection":
			if room.firstPlayerCandidates.is_empty():
				return null
			var first_seat = seat if room.firstPlayerCandidates.has(seat) else int(room.firstPlayerCandidates[0])
			return { "action": "firstPlayer", "seat": seat, "firstSeat": first_seat }
		"bidding":
			var has_positive := false
			for bid in room.bids:
				if bid != null and int(bid) > 0:
					has_positive = true
					break
			return {
				"action": "bid",
				"seat": seat,
				"score": 0 if has_positive else 1,
			}
		"playing":
			var agent_action: Variant = prepared
			if prepared.is_empty():
				agent_action = Agent.choose_bot_action(room, seat, str(player.get("aiLevel", "classic")))
			if agent_action != null and agent_action.get("action") == "play" \
					and agent_action.get("move") != null:
				return {
					"action": "play",
					"seat": seat,
					"cards": agent_action["move"]["cards"],
					"combo": agent_action["move"]["combo"],
				}
			if room.currentCombo != null and not room.currentCombo.is_empty():
				return { "action": "pass", "seat": seat }
			var card = BotTurnPlanner.choose_bot_card(room, seat)
			if card == null:
				return null
			return {
				"action": "play",
				"seat": seat,
				"cards": [card],
				"combo": Combo.analyze_combo([card]),
			}
	return null


static func _planned_group(room: Room, seat: int) -> Variant:
	if not (room.landlordGroupPlan is Dictionary):
		return null
	for group_id in room.landlordGroupPlan.keys():
		if int(room.landlordGroupPlan[group_id]) != seat:
			continue
		for item in room.landlordGroups:
			if item["id"] == group_id and item["claimedBy"] == null:
				return item
	return null


static func _first_unclaimed_group(room: Room) -> Variant:
	for item in room.landlordGroups:
		if item["claimedBy"] == null:
			return item
	return null

extends RefCounted
## 机器人动作执行器：把 BotActionPlanner 的决策安全写入 Room。
##
## 本模块不安排计时、不广播、不发送信号；GameServer 继续负责调度边界。

const LandlordPhaseActions = preload("res://scripts/server/landlord_phase_actions.gd")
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
			var result: Dictionary = LandlordPhaseActions.keep_landlord_assignment(room, player)
			return { "handled": bool(result["ok"]) }
		"claimGroup":
			var result: Dictionary = LandlordPhaseActions.claim_landlord_group(room, player, str(plan.get("groupId", "")))
			return { "handled": bool(result["ok"]) }
		"firstPlayer":
			var result: Dictionary = LandlordPhaseActions.select_first_player(room, player, plan.get("firstSeat", -1), false)
			return { "handled": bool(result["ok"]) }
		"bid":
			var result: Dictionary = LandlordPhaseActions.bid(room, player, plan.get("score", -1))
			return { "handled": bool(result["ok"]) }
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

extends RefCounted
## 单玩家视角下的座位/玩家公共字段投影。

const Util = preload("res://scripts/core/util.gd")
const StateAbilities = preload("res://scripts/room/state_abilities.gd")

const INITIAL_SCORE := 100


static func build(room, viewer_id) -> Array:
	var settlement = room.settlement
	var result: Array = []
	for seat in room.seats.size():
		var player_id = room.seats[seat]
		if player_id == null or player_id == "":
			result.append({ "seat": seat, "empty": true })
			continue
		var player = room.players.get(player_id)
		var settlement_seat := -1
		if settlement != null and settlement.get("playerIds") != null:
			settlement_seat = settlement["playerIds"].find(player_id)
		var participated := settlement_seat >= 0
		var raw_score = player.get("score", null) if player != null else null
		var score = raw_score if Util.is_number(raw_score) else INITIAL_SCORE
		var charm = _resource_value(player.get("charm", 0) if player != null else 0)
		var beans = _resource_value(player.get("beans", 0) if player != null else 0)
		result.append({
			"seat": seat,
			"id": player_id,
			"name": str(player["name"]) if player != null else "未知玩家",
			"connected": bool(player.get("connected", false)) if player != null else false,
			"cardCount": room.hands[seat].size(),
			"bid": room.bids[seat],
			"isLandlord": room.is_landlord_seat(seat),
			"isOpenHand": room.openHandSeats.has(seat),
			"isDoubleCard": room.doubleCardSeats.has(seat),
			"landlordEntitlement": int(room.landlordEntitlements[seat]),
			"pendingGroupPicks": room.pending_group_picks(seat),
			"markerCount": int(room.markerCounts[seat]),
			"finishedPosition": room.finishedOrder.find(seat) + 1 if room.finishedOrder.has(seat) else null,
			"isYou": player_id == viewer_id,
			"isHost": room.hostId != null and room.hostId == player_id,
			"isDemonPrincess": bool(player.get(
				"isDemonPrincess",
				room.hostId != null and room.hostId == player_id
			)) if player != null else false,
			"isReady": StateAbilities.player_is_ready(room, player_id),
			"isBot": bool(player != null and player.get("isBot", false)),
			"isDebug": bool(player != null and player.get("isDebug", false)),
			"showHandToSpectators": bool(player != null and player.get("showHandToSpectators", false)),
			"score": score,
			"charm": charm,
			"beans": beans,
			"roundStartScore": settlement["startScores"][settlement_seat] if participated else score,
			"roundDelta": settlement["deltas"][settlement_seat] if participated else null,
			"cardsPlayed": settlement["cardsPlayed"][settlement_seat] if participated else int(room.cardsPlayed[seat]),
			"bombsPlayed": int(room.bombsPlayed[seat]),
			"finishBonus": settlement["finishBonus"][settlement_seat] if participated else 0,
		})
	return result


static func _resource_value(value) -> int:
	if not Util.is_number(value) or not is_finite(float(value)):
		return 0
	return maxi(0, int(value))

static func avatars(room) -> Dictionary:
	var result := {}
	for id in room.seats:
		var player: Dictionary = room.players.get(id, {})
		var avatar := str(player.get("avatar", ""))
		if not avatar.is_empty():
			result[id] = avatar
	return result

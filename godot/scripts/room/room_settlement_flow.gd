extends RefCounted
## 局末结算与归档：只读取牌局快照并写回玩家积分、结算结果和归档记录。
## 胜负判定、积分公式仍由 game/round_settlement.gd 与 game/round_archive.gd 负责。

const Seats = preload("res://scripts/core/seats.gd")
const Util = preload("res://scripts/core/util.gd")
const RoundSettlement = preload("res://scripts/game/round_settlement.gd")
const RoundArchive = preload("res://scripts/game/round_archive.gd")


static func apply_settlement(room, winner_seat: int):
	if room.landlordSeats.is_empty():
		return null
	var remaining_cards: Array = []
	for seat in room.seats.size():
		remaining_cards.append(room.hands[seat].size())
	var current_scores: Array = []
	var has_players: Array = []
	var seat_names: Array = []
	for seat in room.seats.size():
		var player = Seats.player_at(room, seat)
		current_scores.append(player["score"] if player != null else room.INITIAL_SCORE)
		has_players.append(player != null)
		seat_names.append(room.seat_player_name(seat))
	var built := RoundSettlement.build({
		"winnerSeat": winner_seat,
		"landlordSeats": room.landlordSeats,
		"playerIds": room.seats,
		"seatNames": seat_names,
		"poolScore": room.scoreState["total"],
		"finishedOrder": room.finishedOrder,
		"cardsPlayed": room.cardsPlayed,
		"remainingCards": remaining_cards,
		"baseScore": room.baseScore,
		"multiplier": room.multiplier,
		"bombCount": room.bombCount,
		"startScores": room.roundStartScores,
		"currentScores": current_scores,
		"hasPlayers": has_players,
	})
	if built.is_empty():
		return null
	var settlement_snapshot: Dictionary = built["settlement"]
	var deltas: Array = settlement_snapshot["deltas"]
	for seat in room.seats.size():
		var player = Seats.player_at(room, seat)
		if player != null:
			var current = player["score"] if Util.is_number(player["score"]) else room.INITIAL_SCORE
			player["score"] = float(current) + float(deltas[seat])
	room.settlement = settlement_snapshot
	room.push_history(built["historyText"], built["historyEvent"])
	return room.settlement


static func remaining_hands_snapshot(room) -> Array:
	return RoundArchive.build_remaining_hands(room.seats, room.hands, room.players, room.landlordSeats)


## 每局结束时保存一份完整快照，供“历史对局”逐页查看；只保存已结束的对局。
static func archive_round(room):
	if room.phase != "ended" or room.round == 0:
		return null
	if room.roundArchived == room.round:
		return null
	var archive := RoundArchive.build({
		"round": room.round,
		"roomCode": room.code,
		"archivedAt": room.now_ms(),
		"mode": room.mode_of(),
		"winnerSeat": room.winnerSeat,
		"settlement": room.settlement,
		"seats": room.seats,
		"hands": room.hands,
		"initialHands": room.roundInitialHands,
		"players": room.players,
		"landlordSeats": room.landlordSeats,
		"landlordEntitlements": room.landlordEntitlements,
		"cardsPlayed": room.cardsPlayed,
		"bombsPlayed": room.bombsPlayed,
		"finishedOrder": room.finishedOrder,
		"history": room.history,
		"historyLimit": room.HISTORY_LIMIT,
		"openHandSeats": room.openHandSeats.keys(),
		"initialScore": room.INITIAL_SCORE,
	})
	room.append_round_archive(archive)
	room.roundArchived = room.round
	return archive

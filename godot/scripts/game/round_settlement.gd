extends RefCounted
## Builds the immutable settlement snapshot for one finished round.
##
## The builder receives explicit game data and never mutates Room. Room remains
## responsible for the ended-state guard, applying score changes, writing the
## settlement field, and pushing the returned history entry.

const Scoring = preload("res://scripts/core/scoring.gd")
const Util = preload("res://scripts/core/util.gd")

const INITIAL_SCORE := 100


static func build(input: Dictionary) -> Dictionary:
	var landlord_seats: Array = input.get("landlordSeats", [])
	if landlord_seats.is_empty():
		return {}
	var player_ids: Array = input.get("playerIds", [])
	var seat_count := player_ids.size()
	var winner_seat := int(input.get("winnerSeat", -1))
	var landlord_won := landlord_seats.has(winner_seat)
	var farmers: Array = []
	for seat in seat_count:
		if not landlord_seats.has(seat):
			farmers.append(seat)
	var winner_seats := landlord_seats.duplicate() if landlord_won else farmers
	var loser_seats := farmers if landlord_won else landlord_seats.duplicate()
	var cards_played: Array = input.get("cardsPlayed", [])
	var remaining_cards: Array = input.get("remainingCards", [])
	var result := Scoring.compute_settlement({
		"poolScore": input.get("poolScore", 0),
		"seatCount": seat_count,
		"winnerSeats": winner_seats,
		"loserSeats": loser_seats,
		"finishedOrder": input.get("finishedOrder", []),
		"cardsPlayed": cards_played,
		"remainingCards": remaining_cards,
	})

	var start_scores: Array = input.get("startScores", []).duplicate()
	var current_scores: Array = input.get("currentScores", [])
	var has_players: Array = input.get("hasPlayers", Util.filled(seat_count, true))
	var deltas: Array = result["deltas"]
	var end_scores: Array = []
	for seat in seat_count:
		var current = current_scores[seat] if seat < current_scores.size() else INITIAL_SCORE
		end_scores.append(current if Util.is_number(current) else INITIAL_SCORE)
	for seat in seat_count:
		if seat >= has_players.size() or not bool(has_players[seat]):
			continue
		var current = current_scores[seat] if seat < current_scores.size() else INITIAL_SCORE
		var numeric_current = current if Util.is_number(current) else INITIAL_SCORE
		end_scores[seat] = float(numeric_current) + float(deltas[seat])

	var settlement := {
		"winnerSeat": winner_seat,
		"landlordWon": landlord_won,
		"baseScore": input.get("baseScore", Scoring.BASE_SCORE),
		"multiplier": input.get("multiplier", 1),
		"bombCount": input.get("bombCount", 0),
		"unitScore": result["poolScore"],
		"poolScore": result["poolScore"],
		"deltas": deltas,
		"winnerWeights": result["winnerWeights"],
		"loserWeights": result["loserWeights"],
		"finishBonus": result["finishBonus"],
		"cardsPlayed": cards_played.duplicate(),
		"finishedOrder": input.get("finishedOrder", []).duplicate(),
		"playerIds": player_ids.duplicate(),
		"startScores": start_scores,
		"endScores": end_scores,
	}

	var seat_names: Array = input.get("seatNames", [])
	var summary_parts: PackedStringArray = []
	for seat in deltas.size():
		var delta := float(deltas[seat])
		var seat_name := str(seat_names[seat]) if seat < seat_names.size() else "空位"
		summary_parts.append("%s %s%s" % [
			seat_name,
			"+" if delta >= 0 else "",
			_format_score(delta),
		])
	var history_text := "本局结算：本局总分 %s，倍率 x%s，%s，%s" % [
		_format_score(result["poolScore"]),
		_format_score(input.get("multiplier", 1)),
		"地主阵营获胜" if landlord_won else "农民阵营获胜",
		"，".join(summary_parts),
	]
	return {
		"settlement": settlement,
		"historyText": history_text,
		"historyEvent": {
			"type": "victory",
			"camp": "地主" if landlord_won else "农民",
			"winnerSeat": winner_seat,
			"name": str(seat_names[winner_seat]) if winner_seat >= 0 and winner_seat < seat_names.size() else "空位",
			"unitScore": result["poolScore"],
		},
	}


static func _format_score(value) -> String:
	if typeof(value) == TYPE_INT:
		return str(value)
	var number := float(value)
	if is_equal_approx(number, roundf(number)):
		return str(int(number))
	return str(snappedf(number, 0.01))
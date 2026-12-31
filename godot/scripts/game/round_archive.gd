extends RefCounted
## Builds a finished-round archive from explicit snapshots.
##
## This module never guards archive uniqueness or appends to Room state. Room
## keeps those lifecycle responsibilities and only stores the returned snapshot.

const Cards = preload("res://scripts/core/cards.gd")
const Util = preload("res://scripts/core/util.gd")
const Modes = preload("res://scripts/core/modes.gd")

const INITIAL_SCORE := 100
const HISTORY_LIMIT := 300


static func build_remaining_hands(
		seats: Array,
		hands: Array,
		players: Dictionary,
		landlord_seats: Array
) -> Array:
	var result: Array = []
	for seat in seats.size():
		var player_id = seats[seat]
		if player_id == null or player_id == "" or hands[seat].is_empty():
			continue
		var player = players.get(player_id)
		result.append({
			"seat": seat,
			"name": str(player["name"]) if player != null else "空位",
			"role": "地主" if landlord_seats.has(seat) else "农民",
			"isBot": bool(player != null and player.get("isBot", false)),
			"cards": Cards.cards_to_dicts(hands[seat]),
		})
	return result


static func build(input: Dictionary) -> Dictionary:
	var round_number := int(input.get("round", 0))
	var events: Array = []
	for entry in input.get("history", []):
		if int(entry["round"]) == round_number:
			events.append({
				"ts": entry["ts"],
				"round": entry["round"],
				"text": entry["text"],
				"event": entry.get("event", null),
			})
	var history_limit := int(input.get("historyLimit", HISTORY_LIMIT))
	if events.size() > history_limit:
		events = events.slice(events.size() - history_limit)

	var seats: Array = input.get("seats", [])
	var hands: Array = input.get("hands", [])
	var initial_hands: Array = input.get("initialHands", [])
	var players: Dictionary = input.get("players", {})
	var landlord_seats: Array = input.get("landlordSeats", [])
	var landlord_entitlements: Array = input.get("landlordEntitlements", [])
	var cards_played: Array = input.get("cardsPlayed", [])
	var bombs_played: Array = input.get("bombsPlayed", [])
	var finished_order: Array = input.get("finishedOrder", [])
	var settlement = input.get("settlement")
	var initial_score = input.get("initialScore", INITIAL_SCORE)
	var archived_players: Array = []
	for seat in seats.size():
		var player_id = seats[seat]
		if player_id == null or player_id == "":
			continue
		var player = players.get(player_id)
		var raw_score = player["score"] if player != null else initial_score
		var participated := false
		if settlement != null and settlement.get("playerIds") != null:
			participated = settlement["playerIds"][seat] == player_id
		var entitlement = landlord_entitlements[seat] if seat < landlord_entitlements.size() else null
		archived_players.append({
			"id": player_id,
			"seat": seat,
			"name": str(player["name"]) if player != null else "空位",
			"role": "地主" if landlord_seats.has(seat) else "农民",
			"entitlement": int(entitlement) if entitlement != null else 0,
			"isBot": bool(player != null and player.get("isBot", false)),
			"showHandToSpectators": bool(player != null and player.get("showHandToSpectators", false)),
			"score": raw_score if Util.is_number(raw_score) else initial_score,
			"roundStartScore": settlement["startScores"][seat] if participated else raw_score,
			"roundDelta": settlement["deltas"][seat] if participated else null,
			"cardsPlayed": settlement["cardsPlayed"][seat] if participated else int(cards_played[seat] if seat < cards_played.size() else 0),
			"bombsPlayed": int(bombs_played[seat] if seat < bombs_played.size() else 0),
			"finishBonus": settlement["finishBonus"][seat] if participated else 0,
			"remainingCards": hands[seat].size() if seat < hands.size() else 0,
			"finishedPosition": finished_order.find(seat) + 1 if finished_order.has(seat) else null,
		})

	var raw_open_hand_seats = input.get("openHandSeats", [])
	var open_hand_seats: Array = []
	if typeof(raw_open_hand_seats) == TYPE_DICTIONARY:
		for seat_value in raw_open_hand_seats.keys():
			if bool(raw_open_hand_seats[seat_value]):
				open_hand_seats.append(int(seat_value))
	elif typeof(raw_open_hand_seats) == TYPE_ARRAY:
		for seat_value in raw_open_hand_seats:
			open_hand_seats.append(int(seat_value))
	open_hand_seats.sort()
	var mode: Dictionary = input.get("mode", {})
	var archived_at := int(input.get("archivedAt", 0))
	var room_code := str(input.get("roomCode", ""))
	return {
		"archiveId": "%s:%d:%d" % [room_code, round_number, archived_at],
		"favorite": false,
		"round": round_number,
		"archivedAt": archived_at,
		"mode": {
			"id": mode["id"],
			"name": mode["name"],
			"playerCount": mode["playerCount"],
			"deckCount": mode["deckCount"],
			"landlordSlots": mode["landlordSlots"],
			"farmerHandCount": mode["farmerHandCount"],
			"landlordGroupSize": mode["landlordGroupSize"],
			"landlordGroupSizes": Modes.landlord_group_sizes_for(mode),
		},
		"winnerSeat": input.get("winnerSeat"),
		"winnerCamp": ("landlord" if settlement["landlordWon"] else "farmer") if settlement != null else null,
		"settlement": settlement.duplicate(true) if settlement != null else null,
		"players": archived_players,
		"events": events,
		"remainingHands": build_remaining_hands(seats, hands, players, landlord_seats),
		"initialHands": initial_hands.duplicate(true),
		"openHandSeats": open_hand_seats,
		"historyText": events.map(func(entry): return str(entry["text"])),
	}

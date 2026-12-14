extends RefCounted
## Creates the deterministic initial data for a round.
##
## This module only deals cards and derives the opening phase hint. It does not
## mutate Room state, write history, schedule AI, or touch scoring. The caller
## applies the returned data so Room remains responsible for orchestration.

const Cards = preload("res://scripts/core/cards.gd")
const Modes = preload("res://scripts/core/modes.gd")


## Returns the opening snapshot for `mode`. RNG call order is part of the replay
## contract: classic deals once then selects a bid seat; marker mode shuffles the
## full deck, marker candidates, and dealt cards in that exact order.
static func create_round(mode: Dictionary, seat_count: int) -> Dictionary:
	if bool(mode.get("markerFlow", false)):
		return _create_marker_round(mode, seat_count)
	return _create_classic_round(mode, seat_count)


static func _create_classic_round(mode: Dictionary, seat_count: int) -> Dictionary:
	var deck := Cards.shuffle(Cards.create_deck(int(mode["deckCount"])))
	var bottom_cards := deck.slice(51)
	var bid_turn_seat := Cards.random_int(seat_count)
	return {
		"markerFlow": false,
		"phaseHint": "bidding",
		"hands": [
			Cards.sort_cards(deck.slice(0, 17)),
			Cards.sort_cards(deck.slice(17, 34)),
			Cards.sort_cards(deck.slice(34, 51)),
		],
		"bottomCards": bottom_cards,
		"landlordGroups": [{ "id": "group-1", "cards": bottom_cards, "claimedBy": null }],
		"markerCounts": _filled(seat_count, 0),
		"landlordEntitlements": _filled(seat_count, 0),
		"landlordSeats": [],
		"bidTurnSeat": bid_turn_seat,
		"turnSeat": bid_turn_seat,
		"pendingAssignmentSeat": null,
	}


static func _create_marker_round(mode: Dictionary, seat_count: int) -> Dictionary:
	var full_deck := Cards.shuffle(Cards.create_deck(int(mode["deckCount"])))
	var group_sizes := Modes.landlord_group_sizes_for(mode)
	var landlord_card_count := 0
	for group_size in group_sizes:
		landlord_card_count += int(group_size)
	var landlord_cards := full_deck.slice(0, landlord_card_count)
	var remaining := full_deck.slice(landlord_card_count)

	var landlord_groups: Array = []
	var group_offset := 0
	for index in group_sizes.size():
		var group_size := int(group_sizes[index])
		landlord_groups.append({
			"id": "group-%d" % (index + 1),
			"cards": Cards.sort_cards_desc(landlord_cards.slice(group_offset, group_offset + group_size)),
			"claimedBy": null,
		})
		group_offset += group_size
	var bottom_cards: Array = []
	for group in landlord_groups:
		bottom_cards.append_array(group["cards"])

	var marker_ids: Dictionary = {}
	for card in Cards.shuffle(remaining).slice(0, int(mode["landlordSlots"])):
		marker_ids[card.id] = true
	for card in remaining:
		if marker_ids.has(card.id):
			card.isLandlordMarker = true

	var dealt := Cards.shuffle(remaining)
	var farmer_hand_count := int(mode["farmerHandCount"])
	var hands: Array = []
	for seat in seat_count:
		hands.append(Cards.sort_cards(dealt.slice(seat * farmer_hand_count, (seat + 1) * farmer_hand_count)))

	var marker_counts: Array = []
	var marked_seats: Array = []
	for seat in seat_count:
		var count := 0
		for card in hands[seat]:
			if card.isLandlordMarker:
				count += 1
		marker_counts.append(count)
		if count > 0:
			marked_seats.append(seat)

	var pending_assignment_seat = null
	var phase_hint := "landlordCardSelection"
	if marked_seats.size() == 1 and int(marker_counts[marked_seats[0]]) > 1:
		pending_assignment_seat = marked_seats[0]
		phase_hint = "landlordAssignment"

	return {
		"markerFlow": true,
		"phaseHint": phase_hint,
		"hands": hands,
		"bottomCards": bottom_cards,
		"landlordGroups": landlord_groups,
		"markerCounts": marker_counts,
		"landlordEntitlements": marker_counts.duplicate(),
		"landlordSeats": marked_seats,
		"bidTurnSeat": null,
		"turnSeat": null,
		"pendingAssignmentSeat": pending_assignment_seat,
	}


static func _filled(size: int, value) -> Array:
	var result: Array = []
	result.resize(size)
	result.fill(value)
	return result

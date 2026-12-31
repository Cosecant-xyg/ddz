extends RefCounted
## 房间与牌谱共用的牌桌状态模型。
## 服务器状态直接进入牌桌，牌谱只通过这里把某一步转换成同样的状态快照。

const Cards = preload("res://scripts/core/cards.gd")
const FinishTrick = preload("res://scripts/core/finish_trick.gd")
const TableExportModel = preload("res://scripts/ui/table_export_model.gd")
const Util = preload("res://scripts/core/util.gd")

static func normalize_live(state: Dictionary) -> Dictionary:
	return state.duplicate(true)


# 旧牌谱只有牌面文字。每次出牌分配独立 ID，同花色同点数的多副牌也能逐张回退。
static func prepare_archive(source: Dictionary) -> Dictionary:
	var archive := source.duplicate(true)
	var faces := {}
	var active := []
	var pass_seats := {}
	for player in archive.get("players", []):
		active.append(int(player.seat))
		var pass_text := str(player.get("name", "")) + " 选择不要"
		pass_seats[pass_text] = -1 if pass_seats.has(pass_text) else int(player.seat)
	var boundaries: Array[int] = [0]
	var last_seat = null
	var passes := 0
	var events: Array = archive.get("events", [])
	for index in events.size():
		var event = events[index].get("event")
		if event == null:
			var pass_seat := int(pass_seats.get(str(events[index].get("text", "")), -1))
			if pass_seat >= 0:
				event = {"type": "pass", "seat": pass_seat}
				events[index].event = event
		if not event is Dictionary:
			continue
		var seat := int(event.get("seat", -1))
		match event.get("type"):
			"play":
				passes = 0
				last_seat = seat
				if not event.get("cards", []).is_empty():
					continue
				if faces.is_empty():
					for card in Cards.create_deck():
						faces[card.display] = card.to_dict()
				var cards := []
				for face in str(event.get("cardText", "")).split(" ", false):
					if faces.has(face):
						var card: Dictionary = faces[face].duplicate()
						card.id = "replay-%d-%d" % [index, cards.size()]
						cards.append(card)
				event.cards = cards
			"finish":
				active.erase(seat)
			"pass":
				passes += 1
				if last_seat != null and passes >= FinishTrick.required_passes(active, last_seat):
					boundaries.append(index + 1)
					last_seat = null
	archive["trickBoundaries"] = boundaries
	return archive


static func from_archive(archive: Dictionary, step: int, viewer_seat: int) -> Dictionary:
	if not archive.has("trickBoundaries"):
		archive = prepare_archive(archive)
	var players: Array = []
	var viewer_hand := []
	for player in archive.get("players", []):
		if typeof(player) != TYPE_DICTIONARY:
			continue
		var item: Dictionary = player.duplicate(true)
		var seat := int(item.get("seat", players.size()))
		var role := str(item.get("role", "")).to_lower()
		item["seat"] = seat
		item["isLandlord"] = role == "地主" or role == "landlord" or bool(item.get("isLandlord", false))
		var step_hand := hand_for_step(archive, seat, step)
		if seat == viewer_seat:
			viewer_hand = step_hand
		item["cardCount"] = step_hand.size()
		if not step_hand.is_empty():
			item["finishedPosition"] = null
		item["connected"] = true
		players.append(item)

	var events: Array = archive.get("events", [])
	var played_counts := {}
	var current_seat = null
	var last_play_seat = null
	var current_action := {}
	var current_cards: Array = []
	var last_play_event: Dictionary = {}
	var boundaries: Array = archive.trickBoundaries
	for index in events.size():
		var entry = events[index]
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var event: Dictionary = entry.get("event", {}) if typeof(entry.get("event", {})) == TYPE_DICTIONARY else {}
		if event.is_empty():
			continue
		var event_type := str(event.get("type", ""))
		if event_type not in ["play", "pass"]:
			continue
		if index >= step:
			current_seat = int(event.seat)
			break
		current_action = event.duplicate(true)
		if event_type == "play":
			current_cards = event.get("cards", []) if typeof(event.get("cards", [])) == TYPE_ARRAY else []
			last_play_seat = int(event.seat)
			for card in current_cards:
				var rank := int(card.rank)
				played_counts[rank] = int(played_counts.get(rank, 0)) + 1
			last_play_event = event.duplicate(true)

		elif boundaries.has(index + 1):
			current_cards = []
			last_play_seat = null

	var current_combo: Dictionary = {}
	if not current_cards.is_empty():
		var combo_label := str(last_play_event.get("comboLabel", ""))
		if not combo_label.is_empty():
			current_combo = {"label": combo_label}

	var state := {
		"roomCode": "replay",
		"round": int(archive.get("round", 0)),
		"phase": "playing",
		"mode": archive.get("mode", {"name": "牌局", "deckCount": 1}),
		"viewerSeat": viewer_seat,
		"turnSeat": current_seat,
		"yourHand": viewer_hand,
		"players": players,
		"history": [],
		"chatMessages": [],
		"playedCounts": played_counts,
		"currentCards": current_cards,
		"lastPlaySeat": last_play_seat,
		"currentCombo": current_combo if not current_combo.is_empty() else null,
		"lastAction": current_action,
		"isReplay": true,
		"viewerRole": "spectator",
		"canChat": false,
		"canSendGift": false,
		"canChangeAvatar": false,
		"canLeaveSeatToSpectate": false,
		"canSetSpectatorPolicy": false,
		"canManageRoom": false,
		"isSpectator": true,
		"spectatorViewSeat": viewer_seat,
	}
	return state


static func hand_for_seat(archive: Dictionary, seat: int) -> Array:
	for hand in archive.get("remainingHands", []):
		if typeof(hand) == TYPE_DICTIONARY and int(hand.get("seat", -1)) == seat:
			var cards = hand.get("cards", [])
			return cards.duplicate(true) if typeof(cards) == TYPE_ARRAY else []
	return []


static func hand_for_step(archive: Dictionary, seat: int, step: int) -> Array:
	if not archive.has("trickBoundaries"):
		archive = prepare_archive(archive)
	var events: Array = archive.get("events", [])
	var start := clampi(step, 0, events.size())
	var hidden := _is_hidden_seat(archive, seat)
	var hand := hand_for_seat(archive, seat)
	var initial: Array = archive.get("initialHands", [])
	# 对终局余牌补回尚未发生的出牌，同时兼容初始快照没包含地主底牌的版本。
	if archive.has("remainingHands"):
		for index in range(start, events.size()):
			var event = events[index].get("event")
			if event is Dictionary and event.get("type") == "play" and int(event.seat) == seat:
				var played_cards: Array = event.get("cards", []) if typeof(event.get("cards", [])) == TYPE_ARRAY else []
				if hidden:
					hand.append_array(_hidden_replay_cards(seat, played_cards.size()))
				else:
					hand.append_array(played_cards)
		return _sort_hand(hand)
	if seat < 0 or seat >= initial.size():
		return []
	if hidden:
		var played_count := 0
		for index in start:
			var event = events[index].get("event")
			if event is Dictionary and event.get("type") == "play" and int(event.seat) == seat:
				played_count += (event.get("cards", []) as Array).size() if typeof(event.get("cards", [])) == TYPE_ARRAY else 0
		return _hidden_replay_cards(seat, maxi(0, initial[seat].size() - played_count))
	var played := {}
	for index in start:
		var event = events[index].get("event")
		if event is Dictionary and event.get("type") == "play" and int(event.seat) == seat:
			for card in event.get("cards", []):
				played[card.id] = true
	return _sort_hand(initial[seat].filter(func(card): return not played.has(card.id)))


static func _is_hidden_seat(archive: Dictionary, seat: int) -> bool:
	for value in archive.get("hiddenHands", []):
		if int(value) == seat:
			return true
	return false


static func _hidden_replay_cards(seat: int, count: int) -> Array:
	var result: Array = []
	for index in maxi(0, count):
		result.append({ "id": "hidden-replay-%d-%d" % [seat, index], "hidden": true })
	return result


static func _sort_hand(cards: Array) -> Array:
	Util.stable_sort(cards, func(a, b) -> int:
		var rank_a := int(a.get("rank", 0)) if typeof(a) == TYPE_DICTIONARY else int(a.rank)
		var rank_b := int(b.get("rank", 0)) if typeof(b) == TYPE_DICTIONARY else int(b.rank)
		if rank_a != rank_b:
			return rank_a - rank_b
		var suit_a := str(a.get("suit", "")) if typeof(a) == TYPE_DICTIONARY else str(a.suit)
		var suit_b := str(b.get("suit", "")) if typeof(b) == TYPE_DICTIONARY else str(b.suit)
		return Cards.suit_order(suit_a) - Cards.suit_order(suit_b))
	return cards


static func event_text(entry: Dictionary) -> String:
	return TableExportModel.history_event_text(entry)

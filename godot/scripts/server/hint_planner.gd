extends RefCounted
## 斗地主提示候选：只读取房间快照和手牌，不修改牌局、不广播、不触发随机数。
##
## 负责选地主牌、选首家、出牌提示、候选去重与稳定排序。
## GameServer 门面保留 hint_for() 代理以兼容旧调用。

const Cards = preload("res://scripts/core/cards.gd")
const Combo = preload("res://scripts/core/combo.gd")
const Util = preload("res://scripts/core/util.gd")
const Room = preload("res://scripts/room/room.gd")
const Agent = preload("res://scripts/ai/agent.gd")
const Movegen = preload("res://scripts/ai/movegen.gd")


static func group_index(group_id: String) -> int:
	var parts := group_id.split("-")
	if parts.size() < 2:
		return 0
	return int(parts[1])


## 计算正常斗地主式“提示”，不落子。
## 有合法压制牌时一定返回可出牌组；只有确实压不过时才返回 pass。
static func hint_for(room: Room, seat: int, hint_index: int = 0) -> Variant:
	if room.phase == "landlordCardSelection":
		if room.pending_group_picks(seat) <= 0:
			return null
		var group = Agent.choose_bot_group(room, seat)
		if group == null:
			return null
		return {
			"action": "claimGroup",
			"groupId": group["id"],
			"groupIndex": group_index(str(group["id"])),
			"cards": Cards.cards_to_dicts(group["cards"]),
			"label": "第 %d 组地主牌" % group_index(str(group["id"])),
		}
	if room.phase == "firstPlayerSelection":
		if not room.is_landlord_seat(seat):
			return null
		var candidates: Array = room.firstPlayerCandidates
		var first_seat = seat if candidates.has(seat) else (candidates[0] if not candidates.is_empty() else null)
		if first_seat == null:
			return null
		return {
			"action": "firstPlayer",
			"firstSeat": int(first_seat),
			"cards": [],
			"label": "由 %s 先出" % room.seat_player_name(int(first_seat)),
		}
	if room.phase != "playing" or room.turnSeat == null or int(room.turnSeat) != seat:
		return null
	var hand: Array = room.hands[seat] if seat >= 0 and seat < room.hands.size() else []
	var hinted_moves := sorted_hint_moves(room, hand)
	if hinted_moves.is_empty():
		if room.currentCombo != null and not room.currentCombo.is_empty():
			return {
				"action": "pass", "cards": [], "combo": null, "label": "要不起",
				"hintIndex": 0, "hintCount": 0,
			}
		return null
	var hint_count := hinted_moves.size()
	var safe_index := wrapi(hint_index, 0, hint_count)
	var move: Dictionary = hinted_moves[safe_index]
	return {
		"action": "play",
		"cards": Cards.cards_to_dicts(move["cards"]),
		"combo": Combo.public_combo(move["combo"]),
		"label": str(move["combo"].get("label", "")),
		"hintIndex": safe_index,
		"hintCount": hint_count,
	}


static func _hint_moves(room: Room, hand: Array) -> Array:
	var legal: Array = []
	for move in Movegen.generate_moves(hand):
		if room.can_beat_current(move["combo"]):
			legal.append(move)
	return legal


## 生成提示候选：先去重同一组实体牌，再优先保留完整对子/三张/炸弹结构。
## 领出时拆三张或拆炸弹会被显著惩罚，避免把 333 提示成单张 3。
static func sorted_hint_moves(room: Room, hand: Array) -> Array:
	var hand_counts: Dictionary = {}
	for card in hand:
		hand_counts[card.rank] = int(hand_counts.get(card.rank, 0)) + 1
	var unique: Array = []
	var seen: Dictionary = {}
	for move in _hint_moves(room, hand):
		var signature := _cards_signature(move["cards"])
		if seen.has(signature):
			continue
		seen[signature] = true
		unique.append(move)
	var leading: bool = room.currentCombo == null or room.currentCombo.is_empty()
	Util.stable_sort(unique, func(first: Dictionary, second: Dictionary) -> int:
		var first_bomb: bool = first["combo"].get("type") == "bomb"
		var second_bomb: bool = second["combo"].get("type") == "bomb"
		if first_bomb != second_bomb:
			return 1 if first_bomb else -1
		var first_break := _hint_break_penalty(first["cards"], hand_counts, leading)
		var second_break := _hint_break_penalty(second["cards"], hand_counts, leading)
		if first_break != second_break:
			return first_break - second_break
		if leading:
			var first_type := str(first["combo"].get("type", ""))
			var second_type := str(second["combo"].get("type", ""))
			var first_is_three := first_type == "attachment" and int(first["combo"].get("n", 0)) == 3
			var second_is_three := second_type == "attachment" and int(second["combo"].get("n", 0)) == 3

			# 三张领出时先提示带牌，而不是“三不带”；其他自然大组合仍按结构分优先。
			if first_is_three and second_is_three:
				var first_attached: bool = str(first["combo"].get("attachType", "none")) != "none"
				var second_attached: bool = str(second["combo"].get("attachType", "none")) != "none"
				if first_attached != second_attached:
					return -1 if first_attached else 1
				# 三带优先使用点数最小的带牌。最小点可成对时，对子先于单张。
				var first_attach_rank := _hint_attachment_rank(first["cards"], first["combo"])
				var second_attach_rank := _hint_attachment_rank(second["cards"], second["combo"])
				if first_attach_rank != second_attach_rank:
					return first_attach_rank - second_attach_rank
				var first_pair_attachment: bool = str(first["combo"].get("attachType", "")) == "pair"
				var second_pair_attachment: bool = str(second["combo"].get("attachType", "")) == "pair"
				if first_pair_attachment != second_pair_attachment:
					return -1 if first_pair_attachment else 1

			# 同分时优先自然的大组合，例如完整顺子、连对和飞机，而不是拆开后的小牌。
			var first_structure := _hint_structure_score(first["combo"])
			var second_structure := _hint_structure_score(second["combo"])
			if first_structure != second_structure:
				return second_structure - first_structure
		var first_rank := int(Util.default(first["combo"].get("b"), first["combo"].get("mainRank", 0)))
		var second_rank := int(Util.default(second["combo"].get("b"), second["combo"].get("mainRank", 0)))
		if first_rank != second_rank:
			return first_rank - second_rank
		var first_count: int = first["cards"].size()
		var second_count: int = second["cards"].size()
		if first_count != second_count:
			# 领出时优先完整牌组；跟牌时仍优先更节省牌的合法组合。
			return (second_count - first_count) if leading else (first_count - second_count)
		return str(first["combo"].get("key", "")).naturalnocasecmp_to(str(second["combo"].get("key", "")))
	)
	return unique


static func _hint_structure_score(combo: Dictionary) -> int:
	match str(combo.get("type", "")):
		"plane", "straight", "pairStraight":
			return 40
		"bomb":
			return 30
		"attachment":
			# 带牌三张比三不带更完整；没有可带牌时才回退为三不带。
			return 10 if str(combo.get("attachType", "none")) == "none" else 30
		"pair":
			return 8
		_:
			return 0


## 取 N 带/飞机候选里最小的实际带牌点数；没有带牌时返回一个很大的稳定值。
static func _hint_attachment_rank(cards: Array, combo: Dictionary) -> int:
	if str(combo.get("attachType", "none")) == "none":
		return 999

	var excluded: Dictionary = {}
	if str(combo.get("type", "")) == "attachment":
		excluded[int(combo.get("mainRank", 0))] = true
	elif str(combo.get("type", "")) == "plane":
		var end_rank := int(combo.get("b", 0))
		var group_count := int(combo.get("a", 0))
		for rank in range(end_rank - group_count + 1, end_rank + 1):
			excluded[rank] = true

	var result := 999
	for card in cards:
		if not excluded.has(int(card.rank)):
			result = mini(result, int(card.rank))

	return result


static func _hint_break_penalty(cards: Array, hand_counts: Dictionary, ignore_attachment_break: bool = false) -> int:
	var used: Dictionary = {}
	for card in cards:
		used[card.rank] = int(used.get(card.rank, 0)) + 1
	var penalty := 0
	for rank in used.keys():
		var total := int(hand_counts.get(rank, 0))
		var count := int(used[rank])
		if count >= total:
			continue
		var remaining := total - count
		if ignore_attachment_break:
			continue
		if total >= 4:
			penalty += 120 + remaining * 12
		elif total == 3:
			penalty += 80 + remaining * 10
		elif total == 2:
			penalty += 24 + remaining * 6
	return penalty


static func _cards_signature(cards: Array) -> String:
	var ids: Array = []
	for card in cards:
		ids.append(str(card.id))
	ids.sort()
	return ",".join(ids)

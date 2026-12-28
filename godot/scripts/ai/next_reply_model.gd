extends RefCounted
## 只用公开观测推断下一名行动者。每个候选共用同一批样本，避免抽样差异影响比较。
const Cards = preload("res://scripts/core/cards.gd")
const Combo = preload("res://scripts/core/combo.gd")
const Movegen = preload("res://scripts/ai/movegen.gd")
const Evaluate = preload("res://scripts/ai/evaluate.gd")

const SAMPLE_COUNT := 16
const MAX_SAMPLE_HAND := 6

var _hands: Array = []
var _cache := {}
var _size: int
var _unknown: Array = []
var _known: Array = []
var _draw_count: int


func _init(obs: Dictionary, seat: int, max_hand: int = MAX_SAMPLE_HAND) -> void:
	_size = int(obs.players[seat].count)
	var held := Evaluate.counts_from_cards(obs.hand)
	var public_cards: Dictionary = obs.get("knownHands", {})
	_known = public_cards.get(seat, [])
	_draw_count = _size - _known.size()
	for cards in public_cards.values():
		for card in cards:
			held[card.rank] += 1
	for rank in range(3, 18):
		var total := int(obs.deckCount) * (1 if rank >= 16 else 4)
		var count := total - int(held[rank]) - int(obs.playedCounts.get(rank, 0))
		for i in count:
			_unknown.append(rank)
	if _size < 2 or _size > max_hand or _draw_count < 0 or _draw_count > _unknown.size():
		return
	var random := RandomNumberGenerator.new()
	random.seed = hash([_unknown, seat, _size, obs.playedCards.size()])
	var pool := _unknown.duplicate()
	# 已明牌或已知整手时只求一次。抽样不调用发牌、经典 AI 或全局随机数源。
	for sample in (1 if _draw_count == 0 else SAMPLE_COUNT):
		var hand := _known.duplicate()
		for index in _draw_count:
			var pick := random.randi_range(index, pool.size() - 1)
			var rank: int = pool[pick]
			pool[pick] = pool[index]
			pool[index] = rank
			hand.append(Cards.Card.new("sample-%d" % index, rank))
		_hands.append(Movegen.generate_moves(hand))


## 返回可压牌概率与一次出完概率。单张按无放回抽样公式精确计算（不含额外炸弹）。
func _higher_single(rank: int) -> float:
	for card in _known:
		if card.rank > rank:
			return 1.0
	var lower := _unknown.bsearch(rank, false)
	var miss := 1.0
	for index in _draw_count:
		if index >= lower:
			return 1.0
		miss *= float(lower - index) / (_unknown.size() - index)
	return 1.0 - miss


func chances(combo: Dictionary) -> Vector2:
	var key: String = combo.key
	if _cache.has(key):
		return _cache[key]
	var result := Vector2.ZERO
	if not _hands.is_empty():
		for moves in _hands:
			var can_play := false
			for move in moves:
				if not Combo.can_beat(move.combo, combo):
					continue
				can_play = true
				if move.cards.size() == _size:
					result.y += 1.0
					break
			if can_play:
				result.x += 1.0
		result /= float(_hands.size())
	elif combo.type == "single":
		result.x = _higher_single(int(combo.mainRank))
		if _size == 1:
			result.y = result.x
	_cache[key] = result
	return result

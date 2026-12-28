extends RefCounted
## 按公开信息采样敌方手牌，统计至少一人能用同型牌接住领出的样本比例。
const Pimc = preload("res://scripts/ai/pimc.gd")
const Evaluate = preload("res://scripts/ai/evaluate.gd")
const SAMPLES := 8

var _samples: Array
var _cache := {}


func _init(obs: Dictionary) -> void:
	_samples = sample_hands(obs)
	for hands in _samples:
		for i in hands.size():
			var cards: Array = hands[i]
			hands[i] = { "counts": Evaluate.counts_from_cards(cards), "size": cards.size() }


func chance(combo: Dictionary) -> float:
	if _samples.is_empty():
		return 0.0
	if not _cache.has(combo.key):
		_cache[combo.key] = _risk(_samples, combo)
	return _cache[combo.key]


static func sample_hands(obs: Dictionary) -> Array:
	var unseen := Pimc.unseen_cards(obs)
	var start := Pimc.hash_observation(obs)
	var samples := []
	for index in SAMPLES:
		var world = Pimc.build_world(obs, unseen, start + index, obs.get("knownHands", {}))
		if world == null:
			return []
		var hands := []
		for player in obs.players:
			if player.role != obs.role and not player.finished:
				hands.append(world.hands[player.seat])
		samples.append(hands)
	return samples


# 只统计同型接牌。中盘不假设敌方会为普通领出交炸。
static func _ordinary(counts: Array, size: int, combo: Dictionary) -> bool:
	if size < combo.cardCount:
		return false
	if combo.type == "attachment":
		for rank in range(3, 16):
			var need: int = combo.n + int(rank <= combo.mainRank)
			if counts[rank] < need or (combo.n == 3 and rank <= combo.mainRank):
				continue
			if combo.attachType == "none":
				if counts[rank] == 3:
					return true
			elif combo.attachType == "single":
				if size - counts[rank] >= 1 and size >= need + combo.m:
					return true
			else:
				var pairs := 0
				for other in range(3, 16):
					if other != rank:
						pairs += counts[other] / 2
				if pairs >= combo.m or (pairs == 1 and combo.m == 2 and counts[rank] >= need + 2):
					return true
		return false
	var width := 1 if combo.type == "straight" else 2
	var length: int = combo.cardCount / width
	var start: int = combo.mainRank + 1
	if combo.type == "plane":
		width = 3
		length = combo.a
		start = combo.b - length + 2
	for first in range(start, 16 - length):
		var end := first
		while end < first + length and counts[end] >= width:
			end += 1
		if end != first + length:
			continue
		if width != 3 or combo.attachType != "pair":
			return true
		var pairs := 0
		for rank in range(3, 16):
			pairs += (counts[rank] - (3 if rank >= first and rank < end else 0)) / 2
		if pairs >= length:
			return true
	return false


static func _risk(samples: Array, combo: Dictionary) -> float:
	var hit := 0
	for hands in samples:
		for hand in hands:
			if _ordinary(hand.counts, hand.size, combo):
				hit += 1
				break
	return float(hit) / samples.size()

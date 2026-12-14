extends RefCounted
## 房间聊天存储的纯过滤与追加规则；计时和序列由 Room 显式传入。


static func prune(messages: Array, now: int) -> Array:
	var kept: Array = []
	for message in messages:
		if int(message["expiresAt"]) > now:
			kept.append(message)
	return kept


static func append(messages: Array, chat_seq: int, player: Dictionary, text: String,
		now: int, visible_ms: int, limit: int) -> Dictionary:
	var next_seq := chat_seq + 1
	var entries := prune(messages, now)
	entries.append({
		"id": "chat-%d-%d" % [now, next_seq],
		"ts": now,
		"expiresAt": now + visible_ms,
		"seat": player["seat"],
		"playerId": player["id"],
		"name": player["name"],
		"text": text,
	})
	if entries.size() > limit:
		entries = entries.slice(entries.size() - limit)
	return { "entries": entries, "seq": next_seq }

extends RefCounted
## 房间聊天存储：聊天保留至退出房间，不做时间过期；仅按条目上限截断。


static func prune(messages: Array, _now: int = 0) -> Array:
	return messages.duplicate()


static func append(messages: Array, chat_seq: int, player: Dictionary, text: String,
		now: int, _visible_ms: int = 0, limit: int = 500) -> Dictionary:
	var next_seq := chat_seq + 1
	var entries := prune(messages)
	entries.append({
		"id": "chat-%d-%d" % [now, next_seq],
		"ts": now,
		"seat": player["seat"],
		"playerId": player["id"],
		"name": player["name"],
		"text": text,
	})
	var max_entries := maxi(1, limit)
	if entries.size() > max_entries:
		entries = entries.slice(entries.size() - max_entries)
	return { "entries": entries, "seq": next_seq }

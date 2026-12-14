extends RefCounted
## 房间历史的纯存储与增量投影；Room 负责持有字段和触发写入。


static func append(history: Array, history_seq: int, timestamp_ms: int, round_number: int,
		text: String, event = null, limit: int = 300) -> Dictionary:
	var next_seq := history_seq + 1
	var entry := {
		"seq": next_seq,
		"ts": timestamp_ms,
		"round": round_number,
		"text": text,
	}
	if event != null:
		entry["event"] = event
	var entries := history.duplicate()
	entries.append(entry)
	if entries.size() > limit:
		entries = entries.slice(entries.size() - limit)
	return { "entries": entries, "seq": next_seq }


static func delta(history: Array, history_seq: int, cursors: Dictionary, viewer_id,
		round_number: int) -> Dictionary:
	var cursor = cursors.get(viewer_id)
	var oldest := int(history[0]["seq"]) if history.size() > 0 else history_seq + 1
	var reset: bool = cursor == null or int(cursor) < oldest - 1
	var entries: Array = []
	for entry in history:
		if int(entry["round"]) != round_number:
			continue
		if reset or int(entry["seq"]) > int(cursor):
			entries.append(entry)
	return {
		"entries": entries,
		"reset": reset,
		"cursors": cursors.duplicate(),
	}

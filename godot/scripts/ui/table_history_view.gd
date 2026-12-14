extends RefCounted
## 历史记录视图：按序号增量合并文本，不持有牌桌状态。


static func append(
	log: RichTextLabel,
	entries: Array,
	last_seq: int,
	text: String
) -> Dictionary:
	for entry in entries:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = entry
		var seq := int(data.get("seq", 0))
		if seq <= last_seq:
			continue
		last_seq = seq
		text += str(data.get("text", "")) + "\n"
	if log != null:
		log.text = text if not text.is_empty() else "等待开局……"
	return { "lastSeq": last_seq, "text": text }
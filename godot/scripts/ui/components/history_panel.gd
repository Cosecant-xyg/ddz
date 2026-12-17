extends MarginContainer
## 历史记录面板：管理增量游标和完整事件流，只负责显示，不访问网络或牌局状态。

const TableHistoryView = preload("res://scripts/ui/table_history_view.gd")

var _last_seq := 0
var _text := ""
var _entries: Array = []

@onready var _history_log: RichTextLabel = %HistoryLog


func reset() -> void:
	_last_seq = 0
	_text = ""
	_entries = []
	if _history_log != null:
		_history_log.text = "等待开局……"


func append_entries(entries: Array) -> void:
	if _history_log == null:
		return
	var old_last_seq := _last_seq
	var result := TableHistoryView.append(_history_log, entries, _last_seq, _text)
	_last_seq = int(result["lastSeq"])
	_text = str(result["text"])
	for entry in entries:
		if typeof(entry) != TYPE_DICTIONARY:
			continue
		var data: Dictionary = entry
		if int(data.get("seq", 0)) > old_last_seq:
			_entries.append(data)


func get_entries() -> Array:
	return _entries.duplicate(true)

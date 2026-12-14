extends RefCounted
## 历史记录视图纯计算测试：覆盖序号去重与文本合并。

const TableHistoryView = preload("res://scripts/ui/table_history_view.gd")


static func title() -> String:
	return "历史记录视图"


static func run(t) -> bool:
	var first := TableHistoryView.append(null, [
		{ "seq": 2, "text": "第二条" },
		{ "seq": 1, "text": "第一条" },
		{ "seq": 2, "text": "重复" },
		{ "text": "无序号" },
	], 0, "")
	t.eq(first["lastSeq"], 2, "按已接收最大序号记录进度")
	t.eq(first["text"], "第二条\n", "只接收序号高于进度的条目")

	var second := TableHistoryView.append(null, [
		{ "seq": 2, "text": "重复" },
		{ "seq": 4, "text": "第四条" },
		{ "seq": 3, "text": "第三条" },
	], int(first["lastSeq"]), str(first["text"]))
	t.eq(second["lastSeq"], 4, "下一次合并继续推进序号")
	t.eq(second["text"], "第二条\n第四条\n", "新条目按输入顺序追加")
	return true
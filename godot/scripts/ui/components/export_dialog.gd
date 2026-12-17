extends FileDialog
## 导出对话框组件：原生保存文件窗口的固定配置、默认文件名与文件写入。

const TableExportModel = preload("res://scripts/ui/table_export_model.gd")


func _ready() -> void:
	file_mode = FILE_MODE_SAVE_FILE
	access = ACCESS_FILESYSTEM
	use_native_dialog = true
	title = "导出对局记录"
	filters = PackedStringArray(["*.txt ; 文本文件"])


func open_for_room(room_state: Dictionary) -> void:
	current_file = TableExportModel.export_filename(room_state)
	popup_centered(Vector2i(760, 520))


func write_text(path: String, text: String) -> String:
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return "导出失败：%s" % error_string(FileAccess.get_open_error())
	file.store_string(text)
	file.close()
	return "对局记录已导出：%s" % path

extends RefCounted
## 牌室 JSON 持久化。文件写入使用临时文件替换，避免中途写入留下半份牌室数据。

const DEFAULT_PATH := "user://mfl_house.json"


static func save_house(house: Dictionary, path: String = DEFAULT_PATH) -> Error:
	var target := ProjectSettings.globalize_path(path)
	var temporary := target + ".tmp"
	var parent := target.get_base_dir()
	if not DirAccess.dir_exists_absolute(parent):
		var mkdir_error := DirAccess.make_dir_recursive_absolute(parent)
		if mkdir_error != OK:
			return mkdir_error
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(house, "\t"))
	file.close()
	if FileAccess.file_exists(target):
		DirAccess.remove_absolute(target)
	return DirAccess.rename_absolute(temporary, target)


static func load_house(path: String = DEFAULT_PATH) -> Dictionary:
	var target := ProjectSettings.globalize_path(path)
	if not FileAccess.file_exists(target):
		return {}
	var file := FileAccess.open(target, FileAccess.READ)
	if file == null:
		return {}
	var parsed: Variant = JSON.parse_string(file.get_as_text())
	file.close()
	return parsed if parsed is Dictionary else {}


static func export_house(house: Dictionary, path: String) -> Error:
	if str(house.get("houseId", "")).is_empty() or not house.has("members"):
		return ERR_INVALID_DATA
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	file.store_string(JSON.stringify(house, "\t"))
	file.close()
	return OK


static func import_house(path: String) -> Dictionary:
	var house := load_house(path)
	if str(house.get("houseId", "")).is_empty() or not house.has("members") or not house.has("ownerAccountId"):
		return {"ok": false, "error": "牌室文件格式无效。"}
	return {"ok": true, "house": house}

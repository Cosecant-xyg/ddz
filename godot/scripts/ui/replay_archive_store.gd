extends RefCounted
## 客户端牌谱缓存。服务器保留更多牌谱，客户端默认按房间保存最近 50 局，收藏局不参与裁剪。

const DEFAULT_LIMIT := 50
const MIN_LIMIT := 10
const MAX_LIMIT := 500
const STORE_PATH := "user://mfl_replay_archives.json"


static func get_limit() -> int:
	var all := _read()
	var settings = all.get("_settings", {})
	var value := DEFAULT_LIMIT
	if typeof(settings) == TYPE_DICTIONARY:
		value = int(settings.get("replayLimit", DEFAULT_LIMIT))
	return clampi(value, MIN_LIMIT, MAX_LIMIT)


static func set_limit(value: int) -> int:
	var all := _read()
	var settings = all.get("_settings", {})
	if typeof(settings) != TYPE_DICTIONARY:
		settings = {}
	var effective := clampi(value, MIN_LIMIT, MAX_LIMIT)
	settings["replayLimit"] = effective
	all["_settings"] = settings
	_write(all)
	return effective


static func load_for_room(room_code: String) -> Array:
	var all := _read()
	var value = all.get(room_code, [])
	return value.duplicate(true) if typeof(value) == TYPE_ARRAY else []


static func load_all() -> Array:
	var all := _read()
	var result: Array = []
	for room_code in all.keys():
		if str(room_code).begins_with("_"):
			continue
		var archives = all[room_code]
		if typeof(archives) != TYPE_ARRAY:
			continue
		for archive in archives:
			if typeof(archive) == TYPE_DICTIONARY:
				result.append(archive.duplicate(true))
	result.sort_custom(func(a, b): return int(a.get("archivedAt", 0)) > int(b.get("archivedAt", 0)))
	return result


static func update_archive(archive_id: String, updater: Callable) -> bool:
	var all := _read()
	var changed := false
	for room_code in all.keys():
		var archives = all[room_code]
		if typeof(archives) != TYPE_ARRAY:
			continue
		for index in archives.size():
			if typeof(archives[index]) == TYPE_DICTIONARY and str(archives[index].get("archiveId", "")) == archive_id:
				var archive: Dictionary = archives[index]
				updater.call(archive)
				archives[index] = archive
				changed = true
	if changed:
		_write(all)
	return changed


static func delete_archive(archive_id: String) -> bool:
	var all := _read()
	var changed := false
	for room_code in all.keys():
		var archives = all[room_code]
		if typeof(archives) != TYPE_ARRAY:
			continue
		var kept: Array = []
		for archive in archives:
			if typeof(archive) == TYPE_DICTIONARY and str(archive.get("archiveId", "")) == archive_id:
				changed = true
				continue
			kept.append(archive)
		all[room_code] = kept
	if changed:
		_write(all)
	return changed


static func merge(room_code: String, archives: Array, limit: int = -1) -> Array:
	var effective_limit := get_limit() if limit < 0 else clampi(limit, MIN_LIMIT, MAX_LIMIT)
	var merged := load_for_room(room_code)
	var by_id: Dictionary = {}
	var source_index := 0
	for archive in merged + archives:
		if typeof(archive) != TYPE_DICTIONARY:
			source_index += 1
			continue
		var archive_id := str(archive.get("archiveId", ""))
		if archive_id.is_empty():
			archive_id = "%s:%d:%d:%d" % [room_code, int(archive.get("round", 0)), int(archive.get("archivedAt", 0)), source_index]
			archive["archiveId"] = archive_id
		if by_id.has(archive_id):
			var old: Dictionary = by_id[archive_id]
			archive["favorite"] = bool(archive.get("favorite", false)) or bool(old.get("favorite", false))
		by_id[archive_id] = archive.duplicate(true)
		source_index += 1
	var result: Array = by_id.values()
	result.sort_custom(func(a, b) -> bool: return int(a.get("archivedAt", 0)) < int(b.get("archivedAt", 0)))
	var favorites: Array = result.filter(func(item): return bool(item.get("favorite", false)))
	var ordinary: Array = result.filter(func(item): return not bool(item.get("favorite", false)))
	var keep_count := maxi(0, effective_limit - favorites.size())
	if ordinary.size() > keep_count:
		ordinary = ordinary.slice(ordinary.size() - keep_count)
	favorites.append_array(ordinary)
	favorites.sort_custom(func(a, b) -> bool: return int(a.get("archivedAt", 0)) < int(b.get("archivedAt", 0)))
	var all := _read()
	all[room_code] = favorites
	_write(all)
	return favorites.duplicate(true)


static func _read() -> Dictionary:
	if not FileAccess.file_exists(STORE_PATH):
		return {}
	var file := FileAccess.open(STORE_PATH, FileAccess.READ)
	if file == null:
		return {}
	var parsed = JSON.parse_string(file.get_as_text())
	return parsed if typeof(parsed) == TYPE_DICTIONARY else {}


static func _write(data: Dictionary) -> void:
	var file := FileAccess.open(STORE_PATH, FileAccess.WRITE)
	if file != null:
		file.store_string(JSON.stringify(data))

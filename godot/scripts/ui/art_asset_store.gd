extends RefCounted
## 美术资产包存储与运行时加载。
## 资产包只读取图片、字体和音频资源，不执行包内脚本。外部包需要提供根目录 manifest.json。

const Manifest = preload("res://scripts/ui/art_manifest.gd")

enum FontMode { READABLE, PACK, CLASSIC, CUSTOM }

const UI_SCALE_OPTIONS := [90, 100, 110, 120]
const HAND_DISPLAY_MODES := ["normal", "overlap", "fan", "grouped"]
const CUSTOM_FONT_PATH := "user://mfl_ui_font.ttf"
const MAX_FONT_BYTES := 32 * 1024 * 1024
const AvatarPreference = preload("res://scripts/core/avatar_preference.gd")
const CONFIG_PATH := "user://mfl_art_pack.cfg"
const PACKS_PATH := "user://mfl_art_packs"
const EDITS_PATH := "user://mfl_theme_edits"
const DEFAULT_MANIFEST_PATH := "res://art/packs/default/manifest.json"
const BUILTIN_THEME_MANIFESTS := ["res://art/packs/winter-snowman/manifest.json"]
const DEFAULT_VOICE_DIR := "res://audio/voice"
const DEFAULT_EFFECTS_DIR := "res://audio/effects"
const DEFAULT_MUSIC_PATH := "res://audio/music/peach-table.ogg"
const RECOVERY_MANIFEST := {
	"id": "default", "name": "默认桃花牌桌", "version": 1,
	"background": "res://art/background/background.png",
	"card_faces": {"SJ": "res://art/small king.png", "BJ": "res://art/king.png"},
	"avatars": {"farmer": "res://art/Farmer-nobg.png", "bot": "res://art/New Asset-nobg.png"},
	"fonts": {"latin": "res://art/word/Romance-Frances-2.ttf", "cjk": "res://art/word/YeZiGongChangYouLongXingKai-2.ttf"},
	"audio": {"voice_dir": DEFAULT_VOICE_DIR, "effects_dir": DEFAULT_EFFECTS_DIR, "music": DEFAULT_MUSIC_PATH},
	"root": "res://art/packs/default",
}
const MAX_PACK_FILES := 512
const MAX_PACK_BYTES := 128 * 1024 * 1024
const PACK_EXTENSIONS := Manifest.IMAGES + Manifest.FONTS + Manifest.AUDIO

static var _initialized := false
static var _current: Dictionary = {}
static var _warning := ""
static var _custom_voice_files: PackedStringArray = []
static var _texture_cache: Dictionary = {}
static var _font_cache: Dictionary = {}
static var _audio_cache: Dictionary = {}
static var _voice_variants: Dictionary = {}
static var _voice_rng := RandomNumberGenerator.new()
static var _music_enabled := true
static var _music_key := ""
static var _music_stream: AudioStream
static var _font_mode := FontMode.READABLE
static var _ui_scale := 100
static var _hand_display_mode := "normal"
static var _experimental_seat_layout := false
static var _invert_name_emphasis := false
static var _avatar_mode := AvatarPreference.AUTO
static var _custom_font: FontFile


static func initialize() -> void:
	if _initialized:
		return
	_initialized = true
	_load_config()
	_load_saved_selection()


static func reload_selection() -> void:
	initialize()
	_load_saved_selection()


static func _load_saved_selection() -> void:
	var selected := str(_read_config_value("pack", "id", "default"))
	for pack in available_packs():
		if pack.id == selected:
			_load_selection(pack)
			_clear_cache()
			return
	_current = _builtin()
	_warning = "已选主题的清单无法读取，已回退到默认主题。"
	_clear_cache()


static func available_packs() -> Array:
	initialize()
	var result: Array = []
	var seen := {}
	result.append(_builtin())
	seen["default"] = true
	for path in BUILTIN_THEME_MANIFESTS:
		var pack := _load_manifest(path)
		if not pack.is_empty():
			result.append(pack)
			seen[str(pack.id).to_lower()] = true
	var dir := DirAccess.open(PACKS_PATH)
	if dir == null:
		return result
	for folder in dir.get_directories():
		if dir.is_link(folder):
			continue
		var manifest_path := PACKS_PATH.path_join(folder).path_join("manifest.json")
		var manifest := _load_manifest(manifest_path)
		var pack_id := str(manifest.get("id", "")).to_lower()
		if pack_id.is_empty() or seen.has(pack_id):
			continue
		result.append(manifest)
		seen[pack_id] = true
	return result


static func current_pack() -> Dictionary:
	initialize()
	return _current.duplicate(true)


static func current_pack_id() -> String:
	initialize()
	return str(_current.get("id", "default"))


static func select_pack(pack_id: String) -> bool:
	for pack in available_packs():
		if pack.id != pack_id:
			continue
		var previous := _current
		var previous_warning := _warning
		_load_selection(pack)
		if _save_config() != OK:
			_current = previous
			_warning = previous_warning
			return false
		_clear_cache()
		return true
	return false


static func _load_selection(base: Dictionary) -> void:
	_current = base
	_warning = ""
	var path := _edit_manifest_path(base.id)
	if not FileAccess.file_exists(path):
		if base.id == "default":
			if _load_manifest(DEFAULT_MANIFEST_PATH).is_empty():
				_warning = "默认主题的清单无法读取，已使用内置设置。"
		else:
			var error := Manifest.validate(base, base.root, "", true)
			if not error.is_empty():
				_current = _builtin()
				_warning = "已选主题资源无法读取，已回退到默认主题。%s" % error
		return
	var result := Manifest.read(path)
	var edited: Dictionary = result.get("manifest", {})
	var error := str(result.get("error", ""))
	if error.is_empty():
		error = Manifest.validate(edited, base.root, _local_assets_root(base.id), true)
	if error.is_empty() and edited.get("id") == base.id:
		edited.erase("card_back")
		edited["root"] = base.root
		_current = edited
	else:
		_current = _builtin()
		if error.is_empty():
			error = "主题 ID 与原清单不一致。"
		_warning = "本地主题清单无法读取，已回退到默认主题。%s" % error


static func theme_warning() -> String:
	initialize()
	return _warning


static func manifest_data() -> Dictionary:
	var data := current_pack()
	data.erase("root")
	return data


static func manifest_text() -> String:
	var data := manifest_data()
	if _warning.is_empty():
		var path := _edit_manifest_path(_current.id)
		if not FileAccess.file_exists(path):
			path = _current.root.path_join("manifest.json")
		var file := FileAccess.open(path, FileAccess.READ)
		if file != null and file.get_length() <= Manifest.MAX_TEXT_BYTES:
			var text := file.get_as_text()
			var parsed := Manifest.parse(text)
			if parsed.has("manifest") and not parsed.manifest.has("card_back"):
				return text
	return JSON.stringify(data, "  ", false) + "\n"


static func apply_manifest(text: String) -> String:
	initialize()
	var result := Manifest.parse(text)
	if result.has("error"):
		return result.error
	var edited: Dictionary = result.manifest
	if edited.get("id") != current_pack_id():
		return "主题 ID 固定。导入其他主题请使用 ZIP。"
	# 旧主题中的牌背字段继续可导入，下一次保存时移除。
	if edited.erase("card_back"):
		text = ""
	return _save_manifest(edited, true, text)


static func set_manifest_value(field: String, value: Variant) -> String:
	var edited := manifest_data()
	Manifest.set_value(edited, field, value)
	return _save_manifest(edited, false)


static func set_manifest_metadata(title: String, version: int) -> String:
	var edited := manifest_data()
	edited["name"] = title
	edited["version"] = version
	return _save_manifest(edited, false)


static func set_palette(key: String, color: Color) -> String:
	var edited := manifest_data()
	Manifest.set_value(edited, "table_ui/" + key, "#" + color.to_html(false))
	Manifest.set_value(edited, "table_ui/" + key + "_opacity", snappedf(color.a, 0.001))
	return _save_manifest(edited, false)


static func reset_manifest_value(field: String) -> String:
	var edited := manifest_data()
	var base := _load_manifest(_current.root.path_join("manifest.json"))
	if _current.id == "default" and base.is_empty():
		base = _builtin()
	var value: Variant = Manifest.get_value(base, field)
	if value == null:
		Manifest.erase_value(edited, field)
	else:
		var resolved := _resolve_path(str(value))
		var available := Manifest.directory_exists(resolved) if field.ends_with("_dir") \
			else Manifest.validate_file(resolved, Manifest.extensions(field))
		if value != "" and not available:
			return "主题原文件无法读取，已保留当前资源。"
		Manifest.set_value(edited, field, value)
	return _save_manifest(edited, false)


static func _save_manifest(edited: Dictionary, check_files: bool, text: String = "") -> String:
	var error := Manifest.validate(edited, _current.root, _local_assets_root(_current.id), check_files)
	if not error.is_empty():
		return error
	if edited.has("root"):
		return "root 是程序保留字段，请从清单中移除。"
	var serialized := JSON.stringify(edited, "  ", false) + "\n" if text.is_empty() else text
	if serialized.to_utf8_buffer().size() > Manifest.MAX_TEXT_BYTES:
		return "manifest.json 超过 512 KiB。"
	if _read_config_value("pack", "id", "default") != _current.id and _save_config() != OK:
		return "无法保存主题选择，原设置已保留。"
	var path := _edit_manifest_path(_current.id)
	if DirAccess.make_dir_recursive_absolute(path.get_base_dir()) != OK:
		return "无法创建本地主题目录。"
	var temporary := path + ".tmp"
	var file := FileAccess.open(temporary, FileAccess.WRITE)
	if file == null:
		return "无法写入主题清单，原设置已保留。"
	var written := file.store_string(serialized)
	file.close()
	if not written:
		DirAccess.remove_absolute(temporary)
		return "无法写入主题清单，原设置已保留。"
	if DirAccess.rename_absolute(temporary, path) != OK:
		DirAccess.remove_absolute(temporary)
		return "无法替换主题清单，原设置已保留。"
	edited["root"] = _current.root
	_current = edited
	_warning = ""
	_clear_cache()
	return ""


static func restore_default_theme() -> String:
	initialize()
	var path := _edit_manifest_path("default")
	var backup := path + ".reset"
	var had_override := FileAccess.file_exists(path)
	if had_override and DirAccess.rename_absolute(path, backup) != OK:
		return "无法移除默认主题的本地修改。"
	if not select_pack("default"):
		if had_override and DirAccess.rename_absolute(backup, path) != OK:
			return "无法保存默认主题，旧清单已保存在 %s。" % backup
		return "无法保存默认主题。"
	if had_override:
		DirAccess.remove_absolute(backup)
	return ""


static func install_asset(field: String, path: String) -> String:
	initialize()
	var formats := Manifest.extensions(field)
	if formats.is_empty():
		return "无法识别该资源类型。"
	var directory := field.ends_with("_dir")
	if not directory and not Manifest.validate_file(path, formats):
		return "无法使用「%s」。支持 %s，请检查文件内容及尺寸。原设置已保留。" % [
			path.get_file(), " / ".join(formats).to_upper()]
	var relative := str(Time.get_unix_time_from_system()).replace(".", "-") + "-" + str(Time.get_ticks_usec())
	var root := _local_assets_root(current_pack_id()).path_join(relative)
	if DirAccess.make_dir_recursive_absolute(root) != OK:
		return "无法创建本地资源目录。"
	var value := Manifest.LOCAL_PREFIX + relative
	var error := ""
	var source_name := path.trim_suffix("/").get_file()
	var asset_name := source_name if Manifest.safe_relative(source_name) else "asset"
	if directory:
		value = value.path_join(asset_name)
		var target := root.path_join(asset_name)
		if DirAccess.make_dir_absolute(target) != OK:
			error = "无法创建音频目录。"
		else:
			error = _copy_audio_directory(path, target, field)
	else:
		var file_name := asset_name.get_basename() + "." + path.get_extension().to_lower()
		var target := root.path_join(file_name)
		if DirAccess.copy_absolute(path, target) != OK:
			error = "无法复制资源，已保留原设置。"
		elif not Manifest.validate_file(target, formats):
			error = "资源无法读取，已保留原设置。"
		value = value.path_join(file_name)
	if error.is_empty():
		error = set_manifest_value(field, value)
	if not error.is_empty():
		_remove_staging(root)
	return error


static func _copy_audio_directory(source: String, target: String, field: String) -> String:
	var dir := DirAccess.open(source)
	if dir == null:
		return "无法读取音频目录。"
	var total := 0
	var count := 0
	var matches := false
	var output_names := {}
	var expected := _audio_names(field)
	for name in dir.get_files():
		if name.get_extension().to_lower() not in Manifest.AUDIO:
			continue
		var path := source.path_join(name)
		count += 1
		var file := FileAccess.open(path, FileAccess.READ)
		if not Manifest.safe_relative(name) or dir.is_link(name) or file == null:
			return "无法读取音频：%s" % name
		total += file.get_length()
		if count > MAX_PACK_FILES or total > MAX_PACK_BYTES:
			return "音频目录超过 512 个文件或 128 MiB。"
		if not Manifest.validate_file(path, Manifest.AUDIO):
			return "音频格式不匹配或文件不可读：%s" % name
		var stem := name.get_basename()
		var destination := stem + "." + name.get_extension().to_lower()
		if output_names.has(destination.to_lower()):
			return "音频目录包含重复文件：%s" % destination
		output_names[destination.to_lower()] = true
		matches = matches or expected.has(stem)
		if not matches and field == "audio/voice_dir":
			var separator := stem.rfind("_")
			if separator != -1:
				var suffix := stem.substr(separator + 1)
				matches = suffix.is_valid_int() and int(suffix) > 0 and expected.has(stem.left(separator))
		if DirAccess.copy_absolute(path, target.path_join(destination)) != OK:
			return "无法复制音频：%s" % name
	return "" if matches else "目录中没有可识别的%s文件。请沿用游戏音频文件名。" % ("语音" if field == "audio/voice_dir" else "音效")


static func _audio_names(field: String) -> Dictionary:
	var voice := field == "audio/voice_dir"
	var root := DEFAULT_VOICE_DIR if voice else DEFAULT_EFFECTS_DIR
	var known := {}
	for file in ResourceLoader.list_directory(root):
		if file.get_extension() not in Manifest.AUDIO:
			continue
		var stem := file.get_basename()
		known[stem] = true
		if voice:
			var separator := stem.rfind("_")
			if separator != -1 and stem.substr(separator + 1).is_valid_int():
				known[stem.left(separator)] = true
	return known


static func _edit_manifest_path(id: String) -> String:
	return EDITS_PATH.path_join(id + ".json")


static func _local_assets_root(id: String) -> String:
	return EDITS_PATH.path_join(id)


static func import_zip(zip_path: String) -> Dictionary:
	initialize()
	var archive := FileAccess.open(zip_path, FileAccess.READ)
	if archive == null or archive.get_length() > MAX_PACK_BYTES:
		return {"error": "无法读取 ZIP，或文件超过 128 MiB。"}
	archive.close()
	var zip := ZIPReader.new()
	var error := zip.open(zip_path)
	if error != OK:
		return {"error": "无法打开美术包（%s）" % error_string(error)}
	var staging := "user://mfl_art_import_%d" % Time.get_ticks_usec()
	if DirAccess.make_dir_absolute(staging) != OK:
		zip.close()
		return {"error": "无法创建导入目录。请稍后重试。"}
	var result := _install_zip(zip, staging)
	zip.close()
	if result.has("error"):
		_remove_staging(staging)
	return result


static func _install_zip(zip: ZIPReader, staging: String) -> Dictionary:
	var files := zip.get_files()
	if files.size() > MAX_PACK_FILES:
		return {"error": "美术包文件数量超过 %d。" % MAX_PACK_FILES}
	var paths := {}
	var total_bytes := 0
	for name in files:
		var relative := name.replace("\\", "/")
		if not Manifest.safe_relative(relative.trim_suffix("/")):
			return {"error": "美术包包含非法路径。"}
		if relative.ends_with("/"):
			continue
		if relative != "manifest.json" and relative.get_extension().to_lower() not in PACK_EXTENSIONS:
			continue
		if paths.has(relative.to_lower()):
			return {"error": "美术包包含重复文件。"}
		paths[relative.to_lower()] = true
		var data := zip.read_file(name)
		total_bytes += data.size()
		if total_bytes > MAX_PACK_BYTES:
			return {"error": "美术包解压后的资源超过 128 MiB。"}
		var target := staging.path_join(relative)
		if DirAccess.make_dir_recursive_absolute(target.get_base_dir()) != OK:
			return {"error": "无法创建美术包目录。"}
		var file := FileAccess.open(target, FileAccess.WRITE)
		if file == null or not file.store_buffer(data):
			return {"error": "无法写入美术包文件。"}
	var result := Manifest.read(staging.path_join("manifest.json"))
	if result.has("error"):
		return {"error": "ZIP 根目录需要有效的 manifest.json。%s" % result.error}
	var manifest: Dictionary = result.manifest
	var validation_error := Manifest.validate(manifest, staging, "", true)
	if not validation_error.is_empty():
		return {"error": validation_error}
	for pack in available_packs():
		if str(pack.id).to_lower() == str(manifest.id).to_lower():
			return {"error": "已安装同 ID 的美术包（%s）。" % manifest.id}
	var destination := PACKS_PATH.path_join(manifest.id)
	if DirAccess.make_dir_recursive_absolute(PACKS_PATH) != OK \
			or DirAccess.rename_absolute(staging, destination) != OK:
		return {"error": "无法安装美术包。"}
	manifest["root"] = destination
	return {"ok": true, "pack": manifest}


static func _remove_staging(path: String) -> void:
	var dir := DirAccess.open(path)
	if dir == null:
		return
	dir.include_hidden = true
	for child in dir.get_directories():
		_remove_staging(path.path_join(child))
	for file in dir.get_files():
		dir.remove(file)
	DirAccess.remove_absolute(path)


static func get_texture(kind: String, fallback: Texture2D = null) -> Texture2D:
	initialize()
	var path := _asset_path(kind)
	if path == "":
		return fallback
	if _texture_cache.has(path):
		return _texture_cache[path]
	if path.begins_with("res://"):
		var imported = load(path)
		if imported is Texture2D:
			_texture_cache[path] = imported
			return imported
		if not FileAccess.file_exists(path):
			return fallback
	var image := Image.new()
	if image.load(path) != OK:
		return fallback
	var texture := ImageTexture.create_from_image(image)
	_texture_cache[path] = texture
	return texture


static func get_card_texture(card: Dictionary, fallback: Texture2D = null) -> Texture2D:
	initialize()
	var faces = _current.get("card_faces", {})
	if typeof(faces) != TYPE_DICTIONARY:
		return fallback
	var id := str(card.get("id", ""))
	var suit := str(card.get("suit", ""))
	var rank := str(card.get("rank", ""))
	var rank_suit := rank + suit
	for candidate in [id, rank_suit, suit, "default"]:
		if candidate != "" and faces.has(candidate):
			var texture := get_texture_path(str(faces[candidate]))
			if texture != null:
				return texture
	return fallback


static func get_avatar_texture(kind: String, fallback: Texture2D = null) -> Texture2D:
	initialize()
	var avatars = _current.get("avatars", {})
	if typeof(avatars) != TYPE_DICTIONARY:
		return fallback
	return get_texture_path(str(avatars.get(kind, "")), fallback)


static func get_texture_path(path: String, fallback: Texture2D = null) -> Texture2D:
	var resolved := _resolve_path(path)
	if resolved == "":
		return fallback
	if _texture_cache.has(resolved):
		return _texture_cache[resolved]
	if resolved.begins_with("res://"):
		var imported = load(resolved)
		if imported is Texture2D:
			_texture_cache[resolved] = imported
			return imported
		if not FileAccess.file_exists(resolved):
			return fallback
	var image := Image.new()
	if image.load(resolved) != OK:
		return fallback
	var texture := ImageTexture.create_from_image(image)
	_texture_cache[resolved] = texture
	return texture


static func load_font(role: String) -> Font:
	initialize()
	var path := _asset_path("fonts/%s" % role)
	if path == "":
		return null
	if _font_cache.has(path):
		return _font_cache[path]
	var font: Font
	if path.begins_with("res://"):
		font = load(path) as Font
	else:
		var external := FontFile.new()
		if external.load_dynamic_font(path) == OK:
			font = external
	if font != null:
		_font_cache[path] = font
	return font


static func load_voice(clip_name: String) -> AudioStream:
	initialize()
	var directory := str(_current.get("audio", {}).get("voice_dir", ""))
	if _resolve_path(directory) != DEFAULT_VOICE_DIR:
		var custom: AudioStream = _load_audio_from_directory(directory, clip_name)
		if custom != null:
			return custom
		if _custom_voice_files.is_empty():
			var resolved := _resolve_path(directory)
			if not resolved.is_empty():
				_custom_voice_files = DirAccess.get_files_at(resolved)
		var prefix := clip_name + "_"
		var alternatives := PackedStringArray()
		for name in _custom_voice_files:
			var suffix := name.get_basename().trim_prefix(prefix)
			if name.get_extension() in Manifest.AUDIO and name.begins_with(prefix) \
					and suffix.is_valid_int() and int(suffix) > 0:
				alternatives.append(name)
		if not alternatives.is_empty():
			var stream = _load_audio_path(_resolve_path(directory.path_join(alternatives[_voice_rng.randi_range(0, alternatives.size() - 1)])))
			if stream != null:
				return stream

	var variants := default_voice_variant_paths(clip_name)
	if not variants.is_empty():
		return _load_audio_path(variants[_voice_rng.randi_range(0, variants.size() - 1)])
	return _load_audio_path(DEFAULT_VOICE_DIR.path_join(clip_name + ".wav"))


static func default_voice_variant_paths(clip_name: String) -> PackedStringArray:
	if not _voice_variants.has(clip_name):
		var paths := PackedStringArray()
		var prefix := clip_name + "_"
		# 枚举导入后的资源，导出的 PCK 也能使用同一个路径查找和加载变体。
		for file_name in ResourceLoader.list_directory(DEFAULT_VOICE_DIR):
			if not file_name.begins_with(prefix) or not file_name.ends_with(".wav"):
				continue
			var number := file_name.trim_prefix(prefix).trim_suffix(".wav")
			if number.is_valid_int() and int(number) > 0:
				paths.append(DEFAULT_VOICE_DIR.path_join(file_name))
		_voice_variants[clip_name] = paths
	return _voice_variants[clip_name]


static func load_effect(item: String) -> AudioStream:
	initialize()
	var directory := str(_current.get("audio", {}).get("effects_dir", ""))
	return _load_audio_from_directory(directory, item)


static func load_music() -> AudioStream:
	var path := _music_path()
	var key := path if path.begins_with("res://") else "%s:%d" % [path, FileAccess.get_modified_time(path)]
	if key != _music_key:
		_music_key = key
		_music_stream = _read_audio_path(path)
		if _music_stream == null:
			_music_stream = _read_audio_path(DEFAULT_MUSIC_PATH)
	return _music_stream


static func music_title() -> String:
	var path := _music_path()
	return "桃花牌桌" if path == DEFAULT_MUSIC_PATH else path.get_file().get_basename()


static func _music_path() -> String:
	initialize()
	var path := _asset_path("audio/music")
	if path.is_empty() or (not path.begins_with("res://") and not FileAccess.file_exists(path)):
		return DEFAULT_MUSIC_PATH
	return path


static func font_mode() -> int:
	initialize()
	return _font_mode


static func set_font_mode(mode: int) -> void:
	initialize()
	_font_mode = mode
	_save_config()


static func hand_display_mode() -> String:
	initialize()
	return _hand_display_mode


static func experimental_seat_layout() -> bool:
	initialize()
	return _experimental_seat_layout


static func set_experimental_seat_layout(enabled: bool) -> void:
	initialize()
	_experimental_seat_layout = enabled
	_save_config()


static func invert_name_emphasis() -> bool:
	initialize()
	return _invert_name_emphasis


static func set_invert_name_emphasis(value: bool) -> void:
	initialize()
	_invert_name_emphasis = value
	_save_config()


static func should_emphasize_team(player_is_landlord: bool, viewer_is_landlord: bool) -> bool:
	var same_team := player_is_landlord == viewer_is_landlord
	return not same_team if _invert_name_emphasis else same_team


static func set_hand_display_mode(mode: String) -> void:
	initialize()
	if mode not in HAND_DISPLAY_MODES:
		return
	_hand_display_mode = mode
	_save_config()


static func avatar_mode() -> String:
	initialize()
	return _avatar_mode


static func set_avatar_mode(mode: String) -> void:
	initialize()
	if mode in AvatarPreference.MODES:
		_avatar_mode = mode
		_save_config()


static func ui_scale_percent() -> int:
	initialize()
	return _ui_scale


static func set_ui_scale_percent(percent: int) -> void:
	initialize()
	_ui_scale = percent if percent in UI_SCALE_OPTIONS else 100
	_save_config()


static func custom_font() -> FontFile:
	initialize()
	if _custom_font == null and FileAccess.file_exists(CUSTOM_FONT_PATH):
		_custom_font = _read_custom_font(CUSTOM_FONT_PATH)
	return _custom_font


static func import_font(path: String) -> String:
	initialize()
	if path.get_extension().to_lower() not in ["ttf", "otf"]:
		return "请选择 TTF 或 OTF 字体。"
	var font := _read_custom_font(path)
	if font == null:
		return "无法读取字体，或文件超过 32 MiB。"
	var file := FileAccess.open(CUSTOM_FONT_PATH, FileAccess.WRITE)
	if file == null or not file.store_buffer(font.data):
		return "无法保存字体。"
	file.close()
	_custom_font = font
	set_font_mode(FontMode.CUSTOM)
	return ""


static func _read_custom_font(path: String) -> FontFile:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_FONT_BYTES:
		return null
	var font := FontFile.new()
	font.data = file.get_buffer(file.get_length())
	return font if not font.get_supported_chars().is_empty() else null


static func music_enabled() -> bool:
	initialize()
	return _music_enabled


static func set_music_enabled(enabled: bool) -> void:
	initialize()
	_music_enabled = enabled
	_save_config()


static func _load_audio_from_directory(directory: String, stem: String):
	if directory == "" or stem == "":
		return null
	for extension in ["wav", "ogg", "mp3"]:
		var stream = _load_audio_path(_resolve_path(directory.path_join(stem + "." + extension)))
		if stream != null:
			return stream
	return null


static func _load_audio_path(path: String):
	if path == "":
		return null
	if _audio_cache.has(path):
		return _audio_cache[path]
	var stream := _read_audio_path(path)
	if stream != null:
		_audio_cache[path] = stream
	return stream


static func _read_audio_path(path: String) -> AudioStream:
	if path.begins_with("res://"):
		if ResourceLoader.exists(path, "AudioStream"):
			return load(path) as AudioStream
		# 从工程运行时可读取原始音频；导出包仍优先使用已导入的资源。
		return Manifest.read_audio(path) if FileAccess.file_exists(path) else null
	return Manifest.read_audio(path) if FileAccess.file_exists(path) else null


static func _asset_path(key: String) -> String:
	var parts := key.split("/")
	var value: Variant = _current
	for part in parts:
		if typeof(value) != TYPE_DICTIONARY or not value.has(part):
			return ""
		value = value[part]
	return _resolve_path(str(value))


static func _resolve_path(path: String) -> String:
	return Manifest.resolve(path, str(_current.get("root", "")), _local_assets_root(str(_current.get("id", "default"))))


static func _load_manifest(path: String) -> Dictionary:
	var result := Manifest.read(path)
	if result.has("error"):
		return {}
	var pack: Dictionary = result.manifest
	var root := path.get_base_dir()
	if not Manifest.validate(pack, root, "", false).is_empty():
		return {}
	pack.erase("card_back")
	pack["name"] = pack.get("name", pack.id)
	pack["root"] = root
	return pack


static func _builtin() -> Dictionary:
	var base := _load_manifest(DEFAULT_MANIFEST_PATH)
	return base if base.get("id") == "default" else RECOVERY_MANIFEST.duplicate(true)


static func _load_config() -> void:
	_music_enabled = bool(_read_config_value("audio", "musicEnabled", true))
	_font_mode = clampi(int(_read_config_value("display", "fontMode", FontMode.READABLE)),
		FontMode.READABLE, FontMode.CUSTOM)
	var scale := int(_read_config_value("display", "uiScalePercent", 100))
	_ui_scale = scale if scale in UI_SCALE_OPTIONS else 100
	var display_mode := str(_read_config_value("display", "handDisplayMode", "normal"))
	_hand_display_mode = display_mode if display_mode in HAND_DISPLAY_MODES else "normal"
	_experimental_seat_layout = bool(_read_config_value("display", "experimentalSeatLayout", false))
	_invert_name_emphasis = bool(_read_config_value("display", "invertNameEmphasis", false))
	var preferred_avatar := str(_read_config_value("display", "avatarMode", AvatarPreference.AUTO))
	_avatar_mode = preferred_avatar if preferred_avatar in AvatarPreference.MODES else AvatarPreference.AUTO


static func _read_config_value(section: String, key: String, fallback):
	var config := ConfigFile.new()
	if config.load(CONFIG_PATH) != OK:
		return fallback
	return config.get_value(section, key, fallback)


static func _save_config() -> Error:
	var config := ConfigFile.new()
	config.load(CONFIG_PATH)
	config.set_value("pack", "id", current_pack_id())
	config.set_value("audio", "musicEnabled", _music_enabled)
	config.set_value("display", "fontMode", _font_mode)
	config.set_value("display", "uiScalePercent", _ui_scale)
	config.set_value("display", "handDisplayMode", _hand_display_mode)
	config.set_value("display", "experimentalSeatLayout", _experimental_seat_layout)
	config.set_value("display", "invertNameEmphasis", _invert_name_emphasis)
	config.set_value("display", "avatarMode", _avatar_mode)
	return config.save(CONFIG_PATH)


static func _clear_cache() -> void:
	_texture_cache.clear()
	_font_cache.clear()
	_audio_cache.clear()
	_custom_voice_files.clear()
	_voice_variants.clear()
	_music_stream = null
	_music_key = ""

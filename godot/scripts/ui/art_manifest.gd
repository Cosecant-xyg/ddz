extends RefCounted
## 主题清单的已知字段、资源路径和文件类型规则。

const IMAGES := ["png", "jpg", "jpeg", "webp"]
const FONTS := ["ttf", "otf"]
const AUDIO := ["wav", "ogg", "mp3"]
const LOCAL_PREFIX := "@local/"
const MAX_BYTES := 128 * 1024 * 1024
const MAX_TEXT_BYTES := 512 * 1024
const FIELDS := {
	"background": "图片",
	"card_faces": "图片",
	"avatars": "图片",
	"fonts": "字体",
	"audio/music": "音频",
	"audio/voice_dir": "目录",
	"audio/effects_dir": "目录",
}
const DEFAULT_PALETTE := {"surface": "#fff5f0", "accent": "#7c3547",
	"surface_opacity": 0.92, "accent_opacity": 0.92}


static func read(path: String) -> Dictionary:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_TEXT_BYTES:
		return {"error": "无法读取 manifest.json，或文件过大。"}
	return parse(file.get_as_text())


static func parse(text: String) -> Dictionary:
	if text.to_utf8_buffer().size() > MAX_TEXT_BYTES:
		return {"error": "manifest.json 超过 512 KiB。"}
	var json := JSON.new()
	if json.parse(text) != OK:
		return {"error": "第 %d 行：%s" % [json.get_error_line(), json.get_error_message()]}
	if not json.data is Dictionary:
		return {"error": "manifest.json 的根需要是 JSON 对象。"}
	return {"manifest": json.data}


static func get_value(manifest: Dictionary, field: String, fallback: Variant = null) -> Variant:
	var keys := field.split("/", true, 1)
	if keys.size() == 1:
		return manifest.get(field, fallback)
	var section: Variant = manifest.get(keys[0], {})
	return section.get(keys[1], fallback) if section is Dictionary else fallback


static func set_value(manifest: Dictionary, field: String, value: Variant) -> void:
	var keys := field.split("/", true, 1)
	if keys.size() == 1:
		manifest[field] = value
	else:
		var section: Dictionary = manifest.get(keys[0], {})
		section[keys[1]] = value
		manifest[keys[0]] = section


static func erase_value(manifest: Dictionary, field: String) -> void:
	var keys := field.split("/", true, 1)
	if keys.size() == 1:
		manifest.erase(field)
	elif manifest.has(keys[0]):
		manifest[keys[0]].erase(keys[1])


static func extensions(field: String) -> Array:
	match FIELDS.get(field, FIELDS.get(field.get_slice("/", 0))):
		"图片": return IMAGES
		"字体": return FONTS
		"音频", "目录": return AUDIO
	return []


static func palette_color(manifest: Dictionary, key: String) -> Color:
	var hex := str(get_value(manifest, "table_ui/" + key, DEFAULT_PALETTE[key]))
	var opacity: Variant = get_value(manifest, "table_ui/" + key + "_opacity", DEFAULT_PALETTE[key + "_opacity"])
	return Color(Color.html(hex), clampf(float(opacity), 0.0, 1.0))


static func validate(manifest: Dictionary, root: String, local_root: String, check_files: bool) -> String:
	var id: Variant = manifest.get("id")
	if not id is String or RegEx.create_from_string("^[A-Za-z0-9_-]{1,48}$").search(id) == null:
		return "id 需要 1～48 位字母、数字、下划线或连字符。"
	var title: Variant = manifest.get("name", id)
	if not title is String or title.strip_edges().is_empty() or title.length() > 80:
		return "name 需要 1～80 个字符。"
	var version: Variant = manifest.get("version", 1)
	if not (version is int or version is float) or version < 1 or version > 9007199254740991 or floor(version) != version:
		return "version 需要是 JSON 可精确表示的正整数。"
	for section in ["card_faces", "avatars", "fonts", "audio", "table_ui"]:
		if not manifest.get(section, {}) is Dictionary:
			return "「%s」需要是 JSON 对象。" % section
	var palette: Dictionary = manifest.get("table_ui", {})
	for key in ["surface", "accent"]:
		var hex: Variant = palette.get(key, DEFAULT_PALETTE[key])
		if not hex is String or hex.length() != 7 or not hex.begins_with("#") or not Color.html_is_valid(hex):
			return "table_ui.%s 需要 #RRGGBB 格式。" % key
		var opacity: Variant = palette.get(key + "_opacity", 0.92)
		if not (opacity is int or opacity is float) or not is_finite(opacity) or opacity < 0 or opacity > 1:
			return "table_ui.%s_opacity 需要 0～1 的数值。" % key
	var fields := ["background", "avatars/farmer", "avatars/bot", "fonts/latin", "fonts/cjk",
		"audio/music", "audio/voice_dir", "audio/effects_dir"]
	for key in manifest.get("card_faces", {}):
		fields.append("card_faces/" + str(key))
	for field in fields:
		var value: Variant = get_value(manifest, field, "")
		if not value is String:
			return "「%s」需要是文件路径文本。" % field
		if value.is_empty():
			continue
		var path := resolve(value, root, local_root)
		if path.is_empty():
			return "「%s」的路径超出主题目录。" % field
		if field.ends_with("_dir"):
			if check_files and not directory_exists(path):
				return "找不到「%s」的目录：%s" % [field, value]
		elif path.get_extension().to_lower() not in extensions(field):
			return "「%s」的文件类型不匹配：%s" % [field, value]
		elif check_files and not validate_file(path, extensions(field)):
			return "无法读取「%s」的资源：%s" % [field, value]
	return ""


static func directory_exists(path: String) -> bool:
	if path.is_empty():
		return false
	return DirAccess.dir_exists_absolute(path) \
		or (path.begins_with("res://") and not ResourceLoader.list_directory(path).is_empty())


static func safe_relative(path: String) -> bool:
	if path.is_empty():
		return false
	for invalid in [":", "\\", "*", "?", "<", ">", "|", '"']:
		if path.contains(invalid):
			return false
	for part in path.split("/"):
		if part.is_empty() or part.ends_with(".") or part.ends_with(" ") or part != part.strip_escapes():
			return false
	return true


static func resolve(path: String, root: String, local_root: String) -> String:
	if path.begins_with(LOCAL_PREFIX):
		return _contained(local_root, path.trim_prefix(LOCAL_PREFIX))
	if root.begins_with("res://") and (path.begins_with("res://art/") or path.begins_with("res://audio/")):
		return "res://" + path.trim_prefix("res://") if safe_relative(path.trim_prefix("res://")) else ""
	return _contained(root, path)


static func _contained(root: String, relative: String) -> String:
	if root.is_empty() or not safe_relative(relative):
		return ""
	var parent := root
	for part in relative.split("/"):
		var dir := DirAccess.open(parent)
		if dir != null and dir.is_link(part):
			return ""
		parent = parent.path_join(part)
	return parent


static func validate_file(path: String, formats: Array) -> bool:
	var extension := path.get_extension().to_lower()
	if extension not in formats:
		return false
	if path.begins_with("res://"):
		var type := "Texture2D" if extension in IMAGES else ("FontFile" if extension in FONTS else "AudioStream")
		if ResourceLoader.exists(path, type):
			return true
		if not FileAccess.file_exists(path):
			return false
		var pack_bytes := FileAccess.get_file_as_bytes(path)
		if pack_bytes.is_empty() or pack_bytes.size() > MAX_BYTES:
			return false
		if extension in IMAGES:
			var image := Image.new()
			return image.load_png_from_buffer(pack_bytes) == OK and image.get_width() <= 8192 and image.get_height() <= 8192
		if extension in FONTS:
			var font := FontFile.new()
			font.data = pack_bytes
			return pack_bytes.size() <= 32 * 1024 * 1024 and not font.get_supported_chars().is_empty()
		var audio := read_audio(path)
		return audio != null and audio.get_length() > 0.0
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() <= 0 or file.get_length() > MAX_BYTES:
		return false
	if extension in IMAGES:
		var image := Image.new()
		return image.load(path) == OK and image.get_width() <= 8192 and image.get_height() <= 8192
	if extension in FONTS:
		var font := FontFile.new()
		return file.get_length() <= 32 * 1024 * 1024 \
			and font.load_dynamic_font(path) == OK and not font.get_supported_chars().is_empty()
	var audio := read_audio(path)
	return audio != null and audio.get_length() > 0.0


static func read_audio(path: String) -> AudioStream:
	match path.get_extension().to_lower():
		"wav": return AudioStreamWAV.load_from_file(path)
		"ogg": return AudioStreamOggVorbis.load_from_file(path)
		"mp3": return AudioStreamMP3.load_from_file(path)
	return null

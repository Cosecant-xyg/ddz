extends Node
## 启动前核对导入缓存；二进制发布版不携带编辑器，跳过这一步。
## 导入只写入项目的 .godot 缓存，不改源码、用户设置或存档。

const MAIN_SCENE := "res://scenes/main.tscn"
const MAX_REPORTED_ISSUES := 6
const MAX_OUTPUT_LINES := 12
const IMPORTABLE_EXTENSIONS := [
	"png", "jpg", "jpeg", "webp", "svg", "bmp", "tga", "dds", "ktx", "exr", "hdr",
	"ttf", "otf", "woff", "woff2",
	"wav", "ogg", "mp3", "flac",
	"glb", "gltf", "fbx", "obj", "dae", "blend", "mp4", "ogv", "webm",
]

var _started := false
var _invalid_outputs: Array[String] = []


func _ready() -> void:
	call_deferred("_start")


func _start() -> void:
	if _started:
		return
	_started = true
	if not OS.has_feature("template"):
		var problems := _scan_import_cache()
		if not problems.is_empty():
			print("Godot 资源缓存缺失或不完整，正在重新导入……")
			var failure := _repair_import_cache()
			if not failure.is_empty():
				_show_failure(failure)
				return
	var main_scene := load(MAIN_SCENE) as PackedScene
	if main_scene == null:
		_show_failure("无法加载主场景：%s" % MAIN_SCENE)
		return
	var error := get_tree().change_scene_to_packed(main_scene)
	if error != OK:
		_show_failure("无法进入主场景：%s（错误码 %d）" % [MAIN_SCENE, error])


func _scan_import_cache() -> Array[String]:
	_invalid_outputs.clear()
	var problems: Array[String] = []
	_scan_directory("res://", problems)
	return problems


func _scan_directory(directory_path: String, problems: Array[String]) -> void:
	var directory := DirAccess.open(directory_path)
	if directory == null:
		problems.append("无法读取资源目录：%s" % directory_path)
		return
	for file_name in directory.get_files():
		var source_path := directory_path.path_join(file_name)
		if file_name.ends_with(".import"):
			_check_import(source_path, problems)
		elif IMPORTABLE_EXTENSIONS.has(file_name.get_extension().to_lower()):
			if not directory.file_exists(file_name + ".import"):
				problems.append("缺少导入配置：%s" % source_path)
	for child_name in directory.get_directories():
		if child_name.begins_with("."):
			continue
		_scan_directory(directory_path.path_join(child_name), problems)


func _check_import(import_path: String, problems: Array[String]) -> void:
	var import_config := ConfigFile.new()
	if import_config.load(import_path) != OK:
		problems.append("导入配置无法读取：%s" % import_path)
		return
	var source_path := import_path.trim_suffix(".import")
	if not FileAccess.file_exists(source_path):
		return
	var primary_path := str(import_config.get_value("remap", "path", ""))
	var destinations: Variant = import_config.get_value("remap", "dest_files", [])
	if primary_path.is_empty() or typeof(destinations) != TYPE_ARRAY:
		problems.append("导入配置不完整：%s" % import_path)
		return
	var outputs: Array[String] = [primary_path]
	for destination in destinations:
		var destination_path := str(destination)
		if not destination_path.is_empty() and not outputs.has(destination_path):
			outputs.append(destination_path)
	for output_path in outputs:
		if not _is_cache_file_ready(output_path):
			problems.append("导入缓存缺失或为空：%s" % output_path)
			if not _invalid_outputs.has(output_path):
				_invalid_outputs.append(output_path)
	if _is_cache_file_ready(primary_path):
		_check_import_checksum(primary_path, source_path, problems)


func _check_import_checksum(primary_path: String, source_path: String, problems: Array[String]) -> void:
	var checksum_path := primary_path.get_basename() + ".md5"
	if not _is_cache_file_ready(checksum_path):
		problems.append("缺少导入缓存校验文件：%s" % checksum_path)
		if not _invalid_outputs.has(primary_path):
			_invalid_outputs.append(primary_path)
		return
	var checksum_text := FileAccess.get_file_as_string(checksum_path)
	var expected_source := _checksum_field(checksum_text, "source_md5")
	var expected_destination := _checksum_field(checksum_text, "dest_md5")
	if expected_source.is_empty() or expected_destination.is_empty():
		problems.append("导入缓存校验文件不完整：%s" % checksum_path)
		_mark_invalid_primary(primary_path)
	elif FileAccess.get_md5(source_path) != expected_source.to_lower():
		problems.append("源资源与导入缓存不一致：%s" % source_path)
		_mark_invalid_primary(primary_path)
	elif FileAccess.get_md5(primary_path) != expected_destination.to_lower():
		problems.append("导入缓存校验失败：%s" % primary_path)
		_mark_invalid_primary(primary_path)


func _mark_invalid_primary(primary_path: String) -> void:
	if not _invalid_outputs.has(primary_path):
		_invalid_outputs.append(primary_path)


func _checksum_field(text: String, key: String) -> String:
	var prefix := key + "=\""
	for line in text.split("\n"):
		var entry := line.strip_edges()
		if entry.begins_with(prefix) and entry.ends_with("\""):
			return entry.substr(prefix.length(), entry.length() - prefix.length() - 1)
	return ""


func _is_cache_file_ready(path: String) -> bool:
	var file := FileAccess.open(ProjectSettings.globalize_path(path), FileAccess.READ)
	if file == null:
		return false
	var length := file.get_length()
	file.close()
	return length > 0


func _repair_import_cache() -> String:
	var project_path := ProjectSettings.globalize_path("res://")
	# 让编辑器重新扫描；否则只补文件时，缓存仍可能引用已经失效的导入记录。
	_invalidate_broken_outputs()
	_clear_editor_scan_cache()
	var output: Array = []
	var exit_code := OS.execute(
		OS.get_executable_path(),
		PackedStringArray(["--headless", "--path", project_path, "--import"]),
		output,
		true
	)
	var remaining := _scan_import_cache()
	if remaining.is_empty():
		if exit_code != 0:
			print("Godot 资源缓存已恢复（导入命令返回 %d）。" % exit_code)
		else:
			print("Godot 资源缓存已恢复。")
		return ""
	var report: Array[String] = []
	report.append("有 %d 项资源的导入缓存缺失或损坏，自动重新导入后仍未恢复。" % remaining.size())
	var shown: int = min(remaining.size(), MAX_REPORTED_ISSUES)
	for index in range(shown):
		report.append("• " + remaining[index])
	if remaining.size() > shown:
		report.append("……另有 %d 项" % (remaining.size() - shown))
	var output_lines := _collect_output(output)
	if not output_lines.is_empty():
		report.append("")
		report.append("导入进程最后的输出：")
		var first: int = max(0, output_lines.size() - MAX_OUTPUT_LINES)
		for index in range(first, output_lines.size()):
			report.append(output_lines[index])
	report.append("导入进程退出码：%d" % exit_code)
	report.append("请确认 Godot 安装完整、项目目录可写，然后重新运行。")
	return "\n".join(PackedStringArray(report))


func _collect_output(output: Array) -> Array[String]:
	var lines: Array[String] = []
	for chunk in output:
		for line in str(chunk).split("\n"):
			var entry := line.strip_edges()
			if not entry.is_empty():
				lines.append(entry)
	return lines


func _invalidate_broken_outputs() -> void:
	var cache_paths: Array[String] = []
	for output_path in _invalid_outputs:
		if not output_path.begins_with("res://"):
			continue
		cache_paths.append(output_path)
		cache_paths.append(output_path.get_basename() + ".md5")
	for cache_path in cache_paths:
		var absolute_path := ProjectSettings.globalize_path(cache_path)
		if FileAccess.file_exists(absolute_path):
			DirAccess.remove_absolute(absolute_path)


func _clear_editor_scan_cache() -> void:
	var editor_cache_dir := ProjectSettings.globalize_path("res://.godot/editor")
	if not DirAccess.dir_exists_absolute(editor_cache_dir):
		return
	for file_name in DirAccess.get_files_at(editor_cache_dir):
		if file_name.begins_with("filesystem_cache") or file_name.begins_with("filesystem_update"):
			DirAccess.remove_absolute(editor_cache_dir.path_join(file_name))


func _show_failure(message: String) -> void:
	push_error(message)
	if DisplayServer.get_name() == "headless":
		get_tree().quit(1)
		return
	var dialog := AcceptDialog.new()
	dialog.title = "Godot 资源缓存重新导入失败"
	dialog.dialog_text = message
	dialog.dialog_autowrap = true
	dialog.min_size = Vector2i(720, 300)
	dialog.confirmed.connect(_exit_after_failure)
	dialog.close_requested.connect(_exit_after_failure)
	add_child(dialog)
	dialog.popup_centered()


func _exit_after_failure() -> void:
	get_tree().quit(1)

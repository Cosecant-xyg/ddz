extends HBoxContainer
## 大厅与牌桌共用的局外资源条：只负责展示欢乐豆与魅力。

const LOBBY_PILL_HEIGHT := 42.0
const COMPACT_PILL_HEIGHT := 28.0
const LOBBY_SEPARATION := 10
const COMPACT_SEPARATION := 6

var _resources: Dictionary = {}
var _compact := false


func _ready() -> void:
	_apply_style()


func render(resources: Dictionary) -> void:
	_resources = {
		"beans": maxi(0, int(resources.get("beans", 0))),
		"charm": maxi(0, int(resources.get("charm", 0))),
	}
	%BeansValue.text = _format_value(_resources["beans"])
	%CharmValue.text = _format_value(_resources["charm"])


func set_compact(enabled: bool) -> void:
	_compact = enabled
	if is_node_ready():
		_apply_style()


func is_compact() -> bool:
	return _compact


func _apply_style() -> void:
	add_theme_constant_override("separation", COMPACT_SEPARATION if _compact else LOBBY_SEPARATION)
	var height := COMPACT_PILL_HEIGHT if _compact else LOBBY_PILL_HEIGHT
	%BeansPill.custom_minimum_size = Vector2(126, height) if _compact else Vector2(166, height)
	%CharmPill.custom_minimum_size = Vector2(104, height) if _compact else Vector2(132, height)
	var name_size := 11 if _compact else 14
	var value_size := 13 if _compact else 18
	for name_label in [%BeansName, %CharmName]:
		name_label.add_theme_font_size_override("font_size", name_size)
	for value_label in [%BeansValue, %CharmValue]:
		value_label.add_theme_font_size_override("font_size", value_size)
	for content in [%BeansContent, %CharmContent]:
		content.add_theme_constant_override("separation", 4 if _compact else 8)


func get_resources() -> Dictionary:
	return _resources.duplicate()


func get_beans_label() -> Label:
	return %BeansValue


func get_charm_label() -> Label:
	return %CharmValue


func get_beans_pill() -> PanelContainer:
	return %BeansPill


func get_charm_pill() -> PanelContainer:
	return %CharmPill


static func _format_value(value: int) -> String:
	var text := str(absi(value))
	var grouped := ""
	while text.length() > 3:
		grouped = "," + text.right(3) + grouped
		text = text.left(text.length() - 3)
	grouped = text + grouped
	return ("-" if value < 0 else "") + grouped

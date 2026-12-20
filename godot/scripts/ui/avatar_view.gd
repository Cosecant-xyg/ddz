extends Control
## 牌桌默认头像模块：只负责方形容器内的线描小人绘制，后续可替换为图片资源。

const UiTheme = preload("res://scripts/ui/ui_theme.gd")

var _player: Dictionary = {}
var _display_size := 30.0
var _accent := UiTheme.TABLE_ACCENT


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	size_flags_vertical = Control.SIZE_SHRINK_BEGIN
	resized.connect(queue_redraw)


func configure(player: Dictionary, display_size: float) -> void:
	_player = player.duplicate(true)
	_display_size = maxf(12.0, display_size)
	custom_minimum_size = Vector2(_display_size, _display_size)
	size = custom_minimum_size
	var identity := str(player.get("id", "")) + str(player.get("name", "")) + str(player.get("seat", 0))
	var palette := [UiTheme.TABLE_ACCENT, Color("#c86b7a"), Color("#a95b73"), Color("#b86575")]
	_accent = palette[posmod(identity.hash(), palette.size())]
	queue_redraw()


func _draw() -> void:
	var side := minf(size.x, size.y)
	if side <= 1.0:
		return
	var box := Rect2(Vector2.ZERO, Vector2(side, side))
	var background := StyleBoxFlat.new()
	background.bg_color = Color(1.0, 0.94, 0.95, 0.96)
	background.border_color = Color(UiTheme.TABLE_LINE, 0.92)
	background.set_border_width_all(1)
	background.set_corner_radius_all(8)
	draw_style_box(background, box)

	var cx := side * 0.5
	var line_width := maxf(1.25, side * 0.055)
	var person_color := Color(_accent, 0.92)
	var head_radius := side * 0.135
	var head_center := Vector2(cx, side * 0.34)
	draw_arc(head_center, head_radius, 0.0, TAU, 20, person_color, line_width, true)
	draw_line(Vector2(cx, side * 0.48), Vector2(cx, side * 0.70), person_color, line_width, true)
	draw_line(Vector2(side * 0.28, side * 0.55), Vector2(side * 0.72, side * 0.55), person_color, line_width, true)
	draw_line(Vector2(cx, side * 0.70), Vector2(side * 0.34, side * 0.86), person_color, line_width, true)
	draw_line(Vector2(cx, side * 0.70), Vector2(side * 0.66, side * 0.86), person_color, line_width, true)
	if bool(_player.get("isDoubleCard", false)):
		draw_circle(Vector2(side * 0.80, side * 0.82), side * 0.10, UiTheme.LANDLORD)

extends VBoxContainer
## 设置弹窗内容组件：只负责音量滑块的渲染、百分比更新与信号提交。

signal volume_changed(percent: int)
signal effects_changed(percent: int)

@onready var _effects_slider: HSlider = %EffectsSlider
@onready var _effects_label: Label = %EffectsValueLabel

@onready var _volume_slider: HSlider = %VolumeSlider
@onready var _volume_value_label: Label = %VolumeValueLabel

var _rendering := false


func _ready() -> void:
	_volume_slider.value_changed.connect(_on_volume_changed)
	_effects_slider.value_changed.connect(func(value: float) -> void:
		_effects_label.text = "%d%%" % int(value)
		effects_changed.emit(int(value)))


func render(volume_percent: int, effects_percent: int) -> void:
	_effects_slider.set_value_no_signal(effects_percent)
	_effects_label.text = "%d%%" % int(_effects_slider.value)
	_rendering = true
	_volume_slider.set_value_no_signal(float(clampi(volume_percent, 0, 100)))
	_rendering = false
	_refresh_label(int(_volume_slider.value))


func _on_volume_changed(value: float) -> void:
	_refresh_label(int(value))
	if _rendering:
		return
	volume_changed.emit(int(value))


func _refresh_label(value: int) -> void:
	_volume_value_label.text = "%d%%" % clampi(value, 0, 100)


func get_volume_slider() -> HSlider:
	return _volume_slider


func get_volume_value_label() -> Label:
	return _volume_value_label

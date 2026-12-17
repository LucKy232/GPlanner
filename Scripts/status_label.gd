class_name StatusLabel extends Label

@onready var tween_show_hide: TweenShowHide = $TweenShowHide
@onready var hide_timer: Timer = $HideTimer


func show_message_then_hide(message: String, bg_color: Color) -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	show_status_label()
	set_label_text(message)
	set_color(bg_color)
	set_border(0, Color.TRANSPARENT)
	start_hide_timer()


func show_message_stay_visible(message: String, bg_color: Color) -> void:
	mouse_filter = Control.MOUSE_FILTER_PASS
	show_status_label()
	set_label_text(message)
	set_color(bg_color)
	set_border(2, Color.WHITE)


func set_label_text(new_text: String) -> void:
	text = new_text


func set_color(bg_color: Color) -> void:
	get_theme_stylebox("normal").bg_color = bg_color


func set_border(border_size: int, border_color: Color) -> void:
	get_theme_stylebox("normal").border_color = border_color
	get_theme_stylebox("normal").border_width_left = border_size
	get_theme_stylebox("normal").border_width_top = border_size
	get_theme_stylebox("normal").border_width_right = border_size
	get_theme_stylebox("normal").border_width_bottom = border_size


func start_hide_timer() -> void:
	hide_timer.start()


func show_status_label() -> void:
	tween_show_hide.toggle(true)


func hide_status_label() -> void:
	tween_show_hide.toggle(false)


func _on_timer_timeout() -> void:
	hide_status_label()


func _on_gui_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and event.is_released():
		if !hide_timer.is_stopped():
			hide_timer.stop()
		visible = false

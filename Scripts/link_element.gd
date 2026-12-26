class_name LinkElement extends TextElement

@export var show_link_button_icon: Texture2D
@export var show_description_button_icon: Texture2D
@onready var link_text_edit: TextEdit = %LinkTextEdit
@onready var show_link_text_button: Button = %ShowLinkTextButton
@onready var open_link_button: Button = %OpenLinkButton
var old_link: String
var trusted_link: bool = false

signal request_open_link
signal link_changed


func init_margin_sizes() -> void:
	total_horizontal_margin = (text_margin_container.get_theme_constant("margin_left")
							+ text_margin_container.get_theme_constant("margin_right")
							+ show_link_text_button.size.x + open_link_button.size.x
							+ 4.0)	# VBox separation (=2.0) * 2.0
	total_vertical_margin = (text_margin_container.get_theme_constant("margin_top")
							+ text_margin_container.get_theme_constant("margin_bottom"))


# Always goes back to description on deselect
func deselect() -> void:
	super()
	toggle_link_input(false)
	set_toggle_link_input_button_pressed(false)


func to_json() -> Dictionary:
	var dict: Dictionary = super()
	dict["link"] = link_text_edit.text
	dict["trusted_link"] = trusted_link
	return dict


func toggle_link_input(toggled_on) -> void:
	if toggled_on:
		show_link_text_button.icon = show_description_button_icon
		show_link_text_button.tooltip_text = "Toggle Deskcription Input"
		link_text_edit.visible = true
		text_edit.visible = false
		link_text_edit.grab_focus()	# Auto enter edit link
	else:
		show_link_text_button.icon = show_link_button_icon
		show_link_text_button.tooltip_text = "Toggle Link Input"
		link_text_edit.visible = false
		text_edit.visible = true


func set_toggle_link_input_button_pressed(toggled_on: bool) -> void:
	show_link_text_button.set_pressed_no_signal(toggled_on)


func enter_text_edit() -> void:
	if text_edit.visible:
		text_edit.grab_focus()
	if link_text_edit.visible:
		link_text_edit.grab_focus()


func exit_text_edit() -> void:
	if text_edit.visible:
		text_edit.release_focus()
	if link_text_edit.visible:
		link_text_edit.release_focus()


func is_editing_text() -> bool:
	return (text_edit.has_focus() or link_text_edit.has_focus())


func set_link(link: String) -> void:
	link_text_edit.text = link
	old_link = link
	update_open_link_button()


func get_link() -> String:
	return link_text_edit.text


func set_link_trusted(is_trusted: bool) -> void:
	trusted_link = is_trusted


func change_style_preset(preset: PresetStyle) -> void:
	super(preset)
	link_text_edit.theme = preset.text_edit_theme


func copy_style_preset(preset: PresetStyle) -> void:
	super(preset)
	link_text_edit.theme = preset.text_edit_theme


func unassign_style_preset() -> void:
	super()
	link_text_edit.theme = individual_style.text_edit_theme


func update_open_link_button() -> void:
	if link_text_edit.text == "":
		open_link_button.tooltip_text = "Empty Link"
		open_link_button.disabled = true
	else:
		open_link_button.tooltip_text = ("Open \"%s\"" % [link_text_edit.text])
		open_link_button.disabled = false


func _on_show_link_text_button_toggled(toggled_on: bool) -> void:
	toggle_link_input(toggled_on)


func _on_open_link_button_pressed() -> void:
	request_open_link.emit(self)


func _on_link_text_edit_text_changed() -> void:
	link_changed.emit(id, old_link, get_link())
	old_text = get_link()
	update_open_link_button()
	trusted_link = false


func _on_link_text_edit_gui_input(event: InputEvent) -> void:
	if event.is_action_pressed("exit_text_edit", false, true):
		exit_text_edit()


func _on_link_text_edit_focus_entered() -> void:
	became_selected.emit()

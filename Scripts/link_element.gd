class_name LinkElement extends TextElement

@export var show_link_button_icon: Texture2D
@export var show_description_button_icon: Texture2D
@onready var link_line_edit: LineEdit = %LinkLineEdit
@onready var show_link_text_button: Button = %ShowLinkTextButton
@onready var open_link_button: Button = %OpenLinkButton

var trusted_link: bool = false


func deselect() -> void:
	super()


func to_json() -> Dictionary:
	var dict: Dictionary = super()
	return dict


func toggle_link_input(toggled_on) -> void:
	if toggled_on:
		show_link_text_button.icon = show_description_button_icon
		show_link_text_button.tooltip_text = "Toggle Deskcription Input"
		link_line_edit.visible = true
		text_edit.visible = false
	else:
		show_link_text_button.icon = show_link_button_icon
		show_link_text_button.tooltip_text = "Toggle Link Input"
		link_line_edit.visible = false
		text_edit.visible = true


func _on_show_link_text_button_toggled(toggled_on: bool) -> void:
	toggle_link_input(toggled_on)


func _on_open_link_button_pressed() -> void:
	OS.shell_open(link_line_edit.text)


func _on_link_line_edit_text_changed(new_text: String) -> void:
	if new_text == "":
		open_link_button.tooltip_text = "Empty Link"
		open_link_button.disabled = true
	else:
		open_link_button.tooltip_text = ("Open \"%s\"" % [new_text])
		open_link_button.disabled = false
	trusted_link = false

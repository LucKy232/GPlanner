class_name StatusBar extends Control

@onready var status_label_file: StatusLabel = %StatusLabelFile
@export var status_labels: Dictionary[int, StatusLabel]
var active: Array[int]
var inactive: Array[int]


func _ready() -> void:
	add_inactive_label_ids()


func add_inactive_label_ids() -> void:
	for id in status_labels:
		inactive.append(id)
		status_labels[id].hidden.connect(_on_status_label_hidden.bind(id))


func update_status_file(new_text: String, bg_color := Color(0.6, 0.6, 0.6, 0.45)) -> void:
	status_label_file.show_message_then_hide(new_text, bg_color)
	status_label_file.move_to_front()


func update_status_file_stay_visible(new_text: String, bg_color := Color(0.6, 0.6, 0.6, 0.45)) -> void:
	status_label_file.show_message_stay_visible(new_text, bg_color)
	status_label_file.move_to_front()


func add_status_message(new_text: String, bg_color := Color(0.6, 0.6, 0.6, 0.45)) -> void:
	var id: int = inactive.pop_back() if inactive.size() > 0 else active.pop_front()
	active.append(id)
	status_labels[id].move_to_front()
	status_labels[id].show_message_then_hide(new_text, bg_color)


func _on_status_label_hidden(id: int) -> void:
	if active.has(id):
		active.erase(id)
	inactive.append(id)

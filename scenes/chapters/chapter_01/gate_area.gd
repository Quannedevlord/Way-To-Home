
extends Area2D

@export var target_scene_path := "res://scenes/chapters/chapter_01/chapter1.tscn"

@onready var player = $"../kien"
@onready var enter_button: Button = $"../CanvasLayer/EnterButton"
@onready var gate_shape: CollisionShape2D = $CollisionShape2D

func _ready() -> void:
	enter_button.hide()

	body_entered.connect(_on_body_entered)
	body_exited.connect(_on_body_exited)

	enter_button.pressed.connect(_on_enter_button_pressed)


# Khi Kiên tiến vào vùng cổng trường
func _on_body_entered(body: Node2D) -> void:
	if body == player:
		enter_button.show()


# Khi Kiên rời khỏi vùng cổng trường
func _on_body_exited(body: Node2D) -> void:
	if body == player:
		enter_button.hide()


# Khi nhấn nút Vào trường
func _on_enter_button_pressed() -> void:
	enter_button.disabled = true
	var target_x := gate_shape.global_position.x
	player.move_to_x(target_x, _enter_target_scene)


func _enter_target_scene() -> void:
	GameManager.change_scene(target_scene_path)

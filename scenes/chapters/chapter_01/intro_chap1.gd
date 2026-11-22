extends Node2D

@export var chapter_name := "Chương 1 · Người lạ trong giấc mơ"


func _ready() -> void:
	MusicManager.play_event({
		"path": "res://assets/backgrounds/audio/bgm/intro.mp3",
		"loop": true,
	})

class_name ChapterBase
extends Control
## Lớp dùng chung cho các chương: nạp truyện, hiển thị hội thoại, chạy sự kiện và lưu tiến trình.
## StoryChapter bổ sung luật riêng cho chiến dịch; chapter_base.tscn cung cấp các thành phần giao diện.
## Từ khóa chung: chapter, JSON truyện, hội thoại, lựa chọn, sự kiện, minigame, lưu game, tiếp tục.

# Các node giao diện được gán trong Inspector và dùng chung bởi những scene kế thừa.
@export var chat_feed: VBoxContainer
@export var scroll_container: ScrollContainer
@export var location_label: Label
@export var choice_container: VBoxContainer
@export var continue_hint: Control

@onready var background: TextureRect = $Background
var bgm_player: AudioStreamPlayer:
	get:
		return MusicManager.active_player
@onready var choice_overlay: Control = $ChoiceOverlay

## Báo cho GameManager khi chương kết thúc; tín hiệu chỉ được phát một lần.
signal chapter_completed
## Trả kết quả minigame cho sự kiện đang chờ, hoặc báo sự kiện bị hủy khi rời chương.
signal minigame_completed(event_id: String, result: Dictionary)

@export_group("Chapter")
## ID cố định của chương; dùng tạo ID cảnh cho định dạng JSON cũ.
@export var chapter_id := ""
## Tên hiển thị mặc định nếu cảnh chưa có địa điểm hoặc giờ.
@export var chapter_name := ""
## File truyện bắt đầu chương; current_story_path đổi nếu truyện chuyển sang file khác.
@export_file("*.json") var story_path := ""
## Đường dẫn ảnh đại diện tương ứng với tên từng nhân vật.
@export var avatar_paths: Dictionary = {}
## Căn bong bóng thoại sang phải nếu người nói có trong danh sách này.
@export var protagonist_speakers: Array[String] = []
## Tên hiển thị cho câu trả lời người chơi chọn.
@export var choice_speaker := ""
## Nền và nhạc lúc bắt đầu; sự kiện trong truyện có thể thay đổi chúng.
@export var default_background: Texture2D
@export var default_music: AudioStream
@export var default_music_id := ""
var _music_event: Dictionary = {}

@onready var minigame_container: Control = $MinigameContainer

const CHAT_MESSAGE_SCENE := preload("res://scenes/ui/chat/chat_message.tscn")
const CHAT_FONT := preload("res://assets/backgrounds/fonts/Roboto-Light.ttf")
const SettingsScript = preload("res://scenes/settings/settings.gd")

var current_story_path := ""
# minigame_state lưu kết quả theo ID; _pending_minigame lưu ván chưa hoàn tất để tiếp tục sau.
var minigame_state: Dictionary = {}
var _active_minigame: Node
var _active_minigame_id := ""
var _pending_minigame: Dictionary = {}
# Chạy sự kiện lần lượt và khóa thao tác khi đang chờ hiệu ứng hoặc minigame.
var _event_queue: Array = []
var _events_running := false
# Khi dựng lại lịch sử, chỉ khôi phục nội dung và trình bày; không chạy lại hiệu ứng gameplay.
var _rebuilding_history := false
var _chat_history: Array = []
# Lưu lời thoại riêng của lựa chọn đang chọn, nếu lựa chọn đó có dialogues.
var _dialogue_override: Array = []
var _has_dialogue_override := false
# Chỉ lưu sau khi nạp truyện; _exiting ngăn tác vụ đang chờ tiếp tục dùng chương đã đóng.
var _progress_initialized := false
var _continue_hint_dismissed := false
var _exiting := false
# Bộ đếm Auto tính bằng giây: 0 là tắt, 1 là tốc độ thường, 2 là nhanh gấp đôi.
var _auto_elapsed := 0.0
var _auto_speed := 0

var story_data: Dictionary = {}
# Các vị trí bắt đầu từ 0: tập truyện, cảnh trong tập và dòng thoại trong cảnh.
var episode_index := 0
var scene_index := 0
var dialogue_index := 0
var current_dialogues: Array = []
var story_finished := false
var selected_choice_index := -1
var _current_scene_id := ""
# Đếm số dòng đã hiển thị để show_current_line() không thêm trùng.
var _lines_shown := 0
var _last_speaker := ""
var _last_avatar_path := ""
var _inline_choice_resolved := false
# Tween và lớp phủ chỉ dùng khi hiển thị; save chỉ lưu độ mờ cuối cùng của hiệu ứng fade.
var _background_tween: Tween
var _background_transition_layer: TextureRect
var _fade_tween: Tween
var _fade_overlay: ColorRect
var _fade_target_alpha := 0.0


# --- Vòng đời chương ---
## Từ khóa: khởi tạo chương, nạp save, bắt đầu truyện, tiếp tục chơi.
## Khởi tạo giao diện, âm thanh và hiệu ứng khi chương được mở.
## Ưu tiên Default Music ID; dùng Default Music nếu scene còn dùng cấu hình cũ.
## Bắt đầu truyện mới hoặc khôi phục save. Hàm ghi đè ở lớp con phải gọi super._ready().
func _ready() -> void:
	SettingsScript.apply_saved_audio_settings()
	_create_fade_overlay()
	call_deferred("_register_current_chapter")
	chapter_completed.connect(GameManager.on_chapter_completed.bind(self))
	location_label.text = chapter_name
	choice_overlay.hide()
	minigame_container.hide()
	if default_background != null:
		background.texture = default_background
	if not default_music_id.is_empty():
		_music_event = {"id": default_music_id}
	elif default_music != null:
		_music_event = {"path": default_music.resource_path, "loop": true}
	continue_hint.hide()
	if story_path.is_empty():
		return

	var save_data: Dictionary = GameManager.load_game()
	# Nếu đã có save thì không hiện lại hướng dẫn tiếp tục lần đầu.
	_continue_hint_dismissed = bool(save_data.get("continue_hint_dismissed", not save_data.is_empty()))
	var has_saved_progress: bool = save_data.get("current_scene", "") == scene_file_path and save_data.has("dialogue_index") and not bool(save_data.get("completed", false))
	var path := str(save_data.get("current_story_path", story_path)) if has_saved_progress else story_path
	if path.is_empty():
		path = story_path
	# Nếu save trỏ tới file truyện đã bị xóa, bắt đầu lại từ file gốc của chương.
	if has_saved_progress and path != story_path and not FileAccess.file_exists(path):
		path = story_path
		has_saved_progress = false
	if not load_story(path):
		# Nếu không nạp được file đã lưu, thử nạp file gốc và bỏ vị trí cũ.
		if path == story_path or not load_story(story_path):
			return
		has_saved_progress = false
	_progress_initialized = true
	if not has_saved_progress:
		load_scene_dialogues(true)
		show_current_line()
		MusicManager.play_event(_music_event)
		save_progress()
		return

	restore_progress()
	var saved_dialogue_index := dialogue_index
	var inline_choice_resolved := bool(save_data.get("inline_choice_resolved", false))
	load_scene_dialogues(false)
	dialogue_index = clampi(saved_dialogue_index, 0, maxi(current_dialogues.size() - 1, 0))
	_inline_choice_resolved = inline_choice_resolved
	_rebuild_chat_history()
	# Khôi phục trạng thái nhạc cuối cùng, không phát lại nhạc của từng dòng trong lịch sử.
	if save_data.get("music_state") is Dictionary:
		_music_event = save_data["music_state"].duplicate(true)
	MusicManager.restore(_music_event)
	restore_chapter_state(save_data.get("chapter_state", {}))
	# Chỉ mở lại minigame chưa xong sau khi lịch sử hội thoại đã được dựng.
	if not _pending_minigame.is_empty():
		_queue_json_events([_pending_minigame["event"]])
	elif dialogue_index < current_dialogues.size():
		var events: Variant = current_dialogues[dialogue_index].get("events", current_dialogues[dialogue_index].get("event", []))
		if events is Dictionary:
			events = [events]
		if events is Array:
			for event in events:
				if event is Dictionary and str(event.get("type", "")) == "minigame":
					_queue_json_events([event])
	if save_data.has("fade_alpha"):
		_fade_overlay.color.a = clampf(float(save_data["fade_alpha"]), 0.0, 1.0)
		_fade_target_alpha = _fade_overlay.color.a
	save_progress()


## Từ khóa: đăng ký chương, scene hiện tại, chạy scene trực tiếp, F6.
## Đăng ký chương hiện tại với GameManager, kể cả khi chạy scene trực tiếp bằng F6.
## Chạy sau khi scene khởi tạo để current_scene đã cập nhật chính xác.
func _register_current_chapter() -> void:
	# Bỏ qua nếu scene đã đóng hoặc không phải scene hiện tại.
	if not is_inside_tree() or _exiting:
		return
	if get_tree().current_scene == self and not story_finished:
		GameManager.current_scene_path = scene_file_path
		save_progress()


## Từ khóa: đóng chương, thoát scene, hủy minigame đang chờ.
## Đánh dấu chương đã đóng và giải phóng tác vụ đang chờ minigame.
## Kết quả hủy chỉ kết thúc thao tác chờ, không tính là thắng hay thua.
func _exit_tree() -> void:
	_exiting = true
	if is_instance_valid(_active_minigame):
		minigame_completed.emit(_active_minigame_id, {"cancelled": true})


## Từ khóa: lớp phủ, fade, khởi tạo hiệu ứng màn hình.
## Tạo lớp phủ toàn màn hình, ban đầu trong suốt.
## fade_screen() dùng lớp phủ này để làm tối hoặc sáng màn hình.
func _create_fade_overlay() -> void:
	_fade_overlay = ColorRect.new()
	_fade_overlay.name = "FadeOverlay"
	_fade_overlay.color = Color(0, 0, 0, 0)
	_fade_overlay.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_fade_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade_overlay.z_index = 100
	add_child(_fade_overlay)


# --- Nạp và chuẩn hóa dữ liệu truyện ---
## Từ khóa: nạp JSON, load_story, file truyện, episodes, scenes.
## Đọc file truyện dạng mảng cũ hoặc dạng episodes/scenes.
## Trả true nếu nạp thành công và cập nhật current_story_path; nếu lỗi, giữ dữ liệu hiện tại.
## Việc đặt lại vị trí đọc khi chuyển file được thực hiện trong _trigger_next_file().
func load_story(path: String) -> bool:
	if not FileAccess.file_exists(path):
		push_error("[ChapterBase] Không tìm thấy file: %s" % path)
		return false
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("[ChapterBase] Không thể đọc file: %s" % path)
		return false
	var result: Variant = JSON.parse_string(file.get_as_text())
	var normalized: Dictionary = {}
	if result is Array:
		normalized = {"episodes": [{"title": chapter_name, "scenes": [{
			"id": chapter_id + ".1", "location": chapter_name,
			"dialogues": _normalize_script(result),
		}]}]}
	elif result is Dictionary and result.get("episodes") is Array:
		normalized = result.duplicate(true)
	else:
		push_error("[ChapterBase] JSON không hợp lệ: %s" % path)
		return false
	if normalized["episodes"].is_empty():
		push_error("[ChapterBase] Story không có episode: %s" % path)
		return false
	for episode in normalized["episodes"]:
		if not episode is Dictionary or not episode.get("scenes") is Array or episode["scenes"].is_empty():
			push_error("[ChapterBase] Episode không có scenes hợp lệ: %s" % path)
			return false
		for scene in episode["scenes"]:
			if not scene is Dictionary:
				return false
			if scene.has("dialogues"):
				if not scene["dialogues"] is Array:
					return false
				scene["dialogues"] = _normalize_script(scene["dialogues"])
			if scene.has("choices"):
				if not scene["choices"] is Array:
					return false
				scene["choices"] = _normalize_choices(scene["choices"])
	story_data = normalized
	current_story_path = path.simplify_path()
	return true


## Từ khóa: chuẩn hóa lựa chọn, choice, dialogues trong JSON.
## Sao chép lựa chọn hợp lệ và chuẩn hóa lời thoại riêng của lựa chọn.
## Dữ liệu gốc không bị sửa đổi.
func _normalize_choices(choices: Array) -> Array:
	var out: Array = []
	for item in choices:
		if not item is Dictionary:
			continue
		var choice: Dictionary = item.duplicate(true)
		if choice.has("avatar"):
			choice["avatar"] = _remap_asset(str(choice["avatar"]))
		if choice.get("dialogues") is Array:
			choice["dialogues"] = _normalize_script(choice["dialogues"])
		out.append(choice)
	return out


## Từ khóa: chuẩn hóa hội thoại, narration, dialogue, avatar, illustration.
## Chuẩn hóa các dòng JSON: bổ sung message/type và xử lý đường dẫn ảnh.
## Trả về bản sao, đồng thời chuẩn hóa các lựa chọn có lời thoại riêng.
func _normalize_script(lines: Array) -> Array:
	var out: Array = []
	for item in lines:
		if typeof(item) != TYPE_DICTIONARY:
			continue
		var line: Dictionary = item.duplicate(true)
		if line.has("text") and not line.has("message"):
			line["message"] = line["text"]
		if line.has("illustration"):
			line["illustration"] = _remap_asset(str(line["illustration"]))
		if line.has("avatar"):
			line["avatar"] = _remap_asset(str(line["avatar"]))
		if line.get("choices") is Array:
			line["choices"] = _normalize_choices(line["choices"])
		if not line.has("type"):
			line["type"] = "narration" if not line.has("speaker") else "dialogue"
		out.append(line)
	return out


## Từ khóa: tìm asset, đường dẫn avatar, đổi đường dẫn ảnh cũ.
## Tìm ảnh theo tên file, ưu tiên ảnh đại diện đã cấu hình trong Inspector.
## Trả chuỗi rỗng nếu không tìm thấy để giao diện dùng ảnh mặc định.
func _remap_asset(path: String) -> String:
	if path.is_empty():
		return ""
	var file_name := path.get_file()
	for avatar_path in avatar_paths.values():
		if str(avatar_path).get_file() == file_name and ResourceLoader.exists(str(avatar_path)):
			return str(avatar_path)
	if ResourceLoader.exists(path):
		return path
	var alt := "res://assets/avatars/" + file_name
	if ResourceLoader.exists(alt):
		return alt
	return ""


## Từ khóa: đường dẫn file truyện, đường dẫn tương đối, res://.
## Tạo đường dẫn đầy đủ cho file truyện.
## Đường dẫn tương đối được tính từ thư mục chứa current_story_path.
func _resolve_story_path(path: String) -> String:
	if path.begins_with("res://"):
		return path.simplify_path()
	return current_story_path.get_base_dir().path_join(path).simplify_path()


# --- Nạp cảnh và dựng lại lịch sử hội thoại ---
## Từ khóa: cảnh hiện tại, dữ liệu scene, episode_index, scene_index.
## Trả dữ liệu cảnh hiện tại theo episode_index và scene_index.
## Kết quả là Dictionary trong JSON, không phải một scene Godot.
func get_current_scene() -> Dictionary:
	return story_data["episodes"][episode_index]["scenes"][scene_index]


## Từ khóa: nạp hội thoại, địa điểm, lựa chọn của cảnh.
## Nạp lời thoại và địa điểm của cảnh hiện tại.
## Nếu show_location là true, thêm dòng phân cách địa điểm vào khung chat.
## Dùng lời thoại của lựa chọn đã chọn nếu có; nếu không, hiển thị các lựa chọn.
func load_scene_dialogues(show_location: bool = true) -> void:
	var scene := get_current_scene()
	_current_scene_id = scene.get("id", "")
	_last_speaker = ""
	_inline_choice_resolved = false

	choice_overlay.visible = false
	for child in choice_container.get_children():
		child.queue_free()

	location_label.text = scene.get("location", chapter_name)

	if _has_dialogue_override:
		current_dialogues = _dialogue_override
	elif scene.has("dialogues"):
		current_dialogues = scene["dialogues"]
	elif scene.has("choices"):
		current_dialogues = []
		if selected_choice_index >= 0 and selected_choice_index < scene["choices"].size():
			current_dialogues = scene["choices"][selected_choice_index].get("dialogues", [])
		else:
			show_choices(scene["choices"])
	else:
		current_dialogues = []

	if show_location and _current_scene_id != "":
		_append_location_divider(scene.get("location", ""))


## Từ khóa: Continue, khôi phục chat, dựng lại lịch sử, không phát lại sự kiện.
## Khôi phục nội dung chat khi tiếp tục chơi.
## Không chạy lại âm thanh, hoạt ảnh, minigame hoặc sự kiện gameplay.
## Nếu save cũ chưa lưu lịch sử, dựng lại các dòng đã đọc từ file truyện.
func _rebuild_chat_history() -> void:
	for child in chat_feed.get_children():
		child.queue_free()
	_lines_shown = 0
	_last_speaker = ""
	if _chat_history.is_empty():
		# Save cũ chỉ lưu vị trí đọc nên dựng lịch sử từ file đã nạp trong _ready().
		_append_location_divider(get_current_scene().get("location", ""))
		for i in range(mini(dialogue_index + 1, current_dialogues.size())):
			if _can_restore_line(current_dialogues[i]):
				_append_line(current_dialogues[i], false, false, false)
	else:
		_rebuilding_history = true
		for entry in _chat_history:
			if entry.has("location_divider"):
				_append_location_divider(str(entry["location_divider"]))
			else:
				_append_line(entry, false, false, false)
		_rebuilding_history = false
	_lines_shown = mini(dialogue_index + 1, current_dialogues.size())
	_try_show_inline_choices()
	_update_continue_hint()
	call_deferred("_scroll_to_bottom")


## Từ khóa: khôi phục dòng thoại, lọc when, lịch sử save.
func _can_restore_line(_line: Dictionary) -> bool:
	return true


## Từ khóa: hiển thị dòng truyện, hội thoại, lời dẫn, ảnh, SFX.
## Hiển thị một dòng JSON dưới dạng thoại, lời dẫn hoặc ảnh.
## Các tham số điều khiển cuộn chat, âm thanh và hiệu ứng/sự kiện.
## Khi khôi phục lịch sử, tắt các hiệu ứng để không chạy lại gameplay.
func _append_line(line: Dictionary, scroll: bool = true, play_sound: bool = true, animate: bool = true) -> void:
	if not _rebuilding_history:
		_chat_history.append(line.duplicate(true))
	_process_json_events(line, animate)

	if str(line.get("time", "")) != "":
		location_label.text = str(line["time"])
		
	if play_sound and line.has("sfx") and str(line["sfx"]) != "":
		var sfx_path = "res://assets/sound_effect/" + str(line["sfx"]) + ".mp3" # Tìm file âm thanh theo tên trong thư mục này.
		if ResourceLoader.exists(sfx_path):
			play_sfx(load(sfx_path) as AudioStream)

	var line_type: String = line.get("type", "narration" if not line.has("speaker") else "dialogue")
	var message: String = str(line.get("message", line.get("text", "")))
	var illustration: String = str(line.get("illustration", ""))

	match line_type:
		"narration":
			_last_speaker = ""
			if illustration != "" and ResourceLoader.exists(illustration):
				_append_image(load(illustration), HORIZONTAL_ALIGNMENT_CENTER, animate)
			if message != "":
				_append_narration(message, animate)
		"image":
			_last_speaker = ""
			var image_path: String = str(line.get("path", illustration))
			if image_path != "" and ResourceLoader.exists(image_path):
				var alignment := HORIZONTAL_ALIGNMENT_LEFT
				match str(line.get("align", "left")):
					"center": alignment = HORIZONTAL_ALIGNMENT_CENTER
					"right": alignment = HORIZONTAL_ALIGNMENT_RIGHT
				_append_image(load(image_path), alignment, animate)
		_:
			var speaker: String = str(line.get("speaker", "???"))
			var avatar_path: String = str(line.get("avatar", avatar_paths.get(speaker, "")))
			_append_dialogue(speaker, message, avatar_path, animate)
			_last_speaker = speaker

	if scroll:
		call_deferred("_scroll_to_bottom")


# --- Xử lý sự kiện và hiệu ứng ---
## Từ khóa: event, events, đổi nền, nhạc, sự kiện khi dựng lịch sử.
## Lấy sự kiện từ dòng thoại và thêm sự kiện đổi nền nếu ảnh được dùng làm nền.
## Khi animate bật, sự kiện được xếp hàng; khi tắt, chỉ khôi phục hình ảnh và nhạc.
## Đặt use_as_background thành false nếu ảnh chỉ để minh họa trong khung chat.
func _process_json_events(line: Dictionary, animate: bool) -> void:
	var events_to_run: Array = []
	var line_type := str(line.get("type", "narration" if not line.has("speaker") else "dialogue"))
	var background_path := str(line.get("path", line.get("illustration", ""))) if line_type == "image" else str(line.get("illustration", ""))
	if not background_path.is_empty() and bool(line.get("use_as_background", true)):
		events_to_run.append({"type": "change_background", "path": background_path})

	var events: Variant = line.get("events", line.get("event", []))
	if events is Dictionary:
		events_to_run.append(events)
	elif events is Array:
		events_to_run.append_array(events.duplicate(true))
	elif events != null and events != "":
		push_error("[ChapterBase] Trường event/events phải là object hoặc array.")
	# Đổi nhạc ngay khi đọc dòng; không để hiệu ứng nền làm chậm nhạc.
	var queued_events: Array = []
	for event in events_to_run:
		if event is Dictionary and str(event.get("type", "")) == "change_music":
			_music_event = event.duplicate(true)
			if animate:
				MusicManager.play_event(_music_event)
		else:
			queued_events.append(event)
	events_to_run = queued_events
	if not events_to_run.is_empty():
		if not animate:
			for event in events_to_run:
				# Khi dựng lịch sử, chỉ khôi phục hình nền và nhạc.
				if event is Dictionary and str(event.get("type", "")) in ["change_background", "background", "change_music"]:
					_process_json_event(event, false)
		else:
			_queue_json_events(events_to_run)


## Từ khóa: chạy hàng đợi sự kiện, chờ hiệu ứng, chờ minigame.
## Chạy từng sự kiện theo thứ tự và chờ sự kiện hiện tại kết thúc.
## Khi hàng đợi trống, mở lại thao tác hội thoại và lưu tiến trình.
func _run_json_events() -> void:
	while not _event_queue.is_empty() and is_inside_tree() and not story_finished and not _exiting:
		await _process_json_event(_event_queue.pop_front(), true)
	_events_running = false
	if is_inside_tree() and not story_finished and not _exiting:
		_try_show_inline_choices()
		_update_continue_hint()
		save_progress()


## Từ khóa: thêm event vào hàng đợi, tạo ID minigame, khóa hội thoại.
## Xếp sự kiện vào hàng đợi, ghi nhớ file nguồn và tạo ID nếu minigame chưa có ID.
## Khóa tiếp tục hội thoại trong lúc các sự kiện đang chạy.
func _queue_json_events(events: Array) -> void:
	for event in events:
		if event is Dictionary:
			var queued: Dictionary = event.duplicate(true)
			queued["_story_path"] = current_story_path
			if str(queued.get("type", "")) == "minigame":
				queued["id"] = str(queued.get("id", "%s:%s:%s:%s:%s" % [current_story_path, episode_index, scene_index, dialogue_index, str(event).hash()]))
			_event_queue.append(queued)
		else:
			_event_queue.append(event)
	if _event_queue.is_empty() or _events_running:
		return
	_events_running = true
	_update_continue_hint()
	call_deferred("_run_json_events")


## Từ khóa: xử lý event, background, music, fade, minigame, outcome.
## Xử lý sự kiện đổi nền, đổi nhạc, fade hoặc mở minigame.
## duration trong JSON tính bằng giây; kết quả minigame chọn nhánh theo outcome.
## Loại sự kiện riêng được chuyển cho _handle_chapter_event() của lớp con.
func _process_json_event(event: Variant, animate: bool) -> void:
	if not event is Dictionary:
		push_error("[ChapterBase] Mỗi sự kiện JSON phải là object.")
		return

	var event_type := str(event.get("type", ""))
	var duration := maxf(float(event.get("duration", 0.35)), 0.0) if animate else 0.0
	match event_type:
		"change_background", "background":
			var path := str(event.get("path", event.get("background", "")))
			if path.is_empty():
				push_error("[ChapterBase] Sự kiện đổi nền cần có trường path.")
				return
			var use_fade := bool(event.get("fade", true))
			var background_changed := change_background(path, duration, use_fade)
			if background_changed and animate and use_fade and duration > 0.0:
				if is_instance_valid(_background_tween) and _background_tween.is_running():
					await _background_tween.finished
		"change_music":
			_music_event = event.duplicate(true)
			if animate:
				MusicManager.play_event(_music_event)
		"fade", "fade_in", "fade_out":
			if not animate:
				return
			var direction := str(event.get("direction", event_type.trim_prefix("fade_")))
			if event_type == "fade":
				direction = str(event.get("direction", "out"))
			fade_screen(direction, duration)
			if is_instance_valid(_fade_tween) and _fade_tween.is_running():
				await _fade_tween.finished
		"minigame":
			if not animate:
				return
			var event_id := str(event.get("id", ""))
			if minigame_state.has(event_id) and bool(minigame_state[event_id].get("completed", false)):
				return
			var path := str(event.get("scene", ""))
			var packed := load(path) as PackedScene if ResourceLoader.exists(path) else null
			if not start_minigame(packed, event_id, event):
				return
			var finished: Array = await minigame_completed
			if _exiting or not is_inside_tree():
				return
			var result: Dictionary = finished[1]
			var branch: Variant = event.get("branches", {}).get(str(result.get("outcome", "")), {})
			if branch is String:
				branch = {"next_file": branch}
			if branch is Dictionary:
				if branch.has("next_file"):
					_trigger_next_file(str(branch["next_file"]))
				elif branch.has("next"):
					dialogue_index = clampi(int(branch["next"]), 0, current_dialogues.size())
					_lines_shown = mini(_lines_shown, dialogue_index)
					show_current_line()
			save_progress()
		_:
			if not animate:
				return
			# Gọi động để lớp con có thể xử lý sự kiện bất đồng bộ.
			var handled: bool = await call("_handle_chapter_event", event)
			if not handled:
				push_error("[ChapterBase] Loại sự kiện JSON không được hỗ trợ: %s" % event_type)


## Từ khóa: đổi background, chuyển ảnh nền, hiệu ứng mờ.
## Đổi ảnh nền và có thể làm mờ ảnh cũ để chuyển sang ảnh mới.
## Nếu use_fade tắt hoặc duration bằng 0, đổi nền ngay lập tức.
## Trả true khi ảnh hợp lệ và đã được áp dụng.
func change_background(path: String, duration: float = 0.35, use_fade: bool = true) -> bool:
	if not ResourceLoader.exists(path):
		push_error("[ChapterBase] Không tìm thấy ảnh nền: %s" % path)
		return false
	var texture := ResourceLoader.load(path) as Texture2D
	if texture == null:
		push_error("[ChapterBase] Asset không phải Texture2D: %s" % path)
		return false

	if is_instance_valid(_background_tween) and _background_tween.is_running():
		_background_tween.kill()
	_clear_background_transition_layer()
	if not use_fade or duration <= 0.0:
		background.texture = texture
		background.modulate.a = 1.0
		return true

	var previous_texture := background.texture
	background.texture = texture
	background.modulate.a = 1.0
	if previous_texture == null:
		return true

	_background_transition_layer = TextureRect.new()
	_background_transition_layer.name = "BackgroundTransition"
	_background_transition_layer.texture = previous_texture
	_background_transition_layer.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_background_transition_layer.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_background_transition_layer.stretch_mode = background.stretch_mode
	_background_transition_layer.expand_mode = background.expand_mode
	_background_transition_layer.self_modulate = background.self_modulate
	add_child(_background_transition_layer)
	move_child(_background_transition_layer, background.get_index() + 1)

	_background_tween = create_tween()
	_background_tween.tween_property(_background_transition_layer, "modulate:a", 0.0, maxf(duration, 0.0)).set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
	_background_tween.tween_callback(_clear_background_transition_layer)
	return true


## Từ khóa: xóa background transition, dọn lớp nền tạm.
## Xóa lớp ảnh nền tạm sau khi hiệu ứng chuyển nền kết thúc.
## Cũng xóa lớp cũ trước khi bắt đầu hiệu ứng tiếp theo.
func _clear_background_transition_layer() -> void:
	if is_instance_valid(_background_transition_layer):
		_background_transition_layer.queue_free()
	_background_transition_layer = null


# --- Hiệu ứng giao diện và âm thanh ---
## Từ khóa: fade in, fade out, làm tối màn hình, làm sáng màn hình.
## Làm tối màn hình với direction là "out", hoặc làm sáng với "in".
## duration tính bằng giây; hàm tạo tween để bộ xử lý sự kiện có thể chờ khi cần.
func fade_screen(direction: String, duration: float = 0.35) -> void:
	if direction != "in" and direction != "out":
		push_error("[ChapterBase] Hướng fade không hợp lệ: %s" % direction)
		return
	if is_instance_valid(_fade_tween) and _fade_tween.is_running():
		_fade_tween.kill()

	var start_alpha := 1.0 if direction == "in" else 0.0
	var end_alpha := 0.0 if direction == "in" else 1.0
	_fade_target_alpha = end_alpha
	_fade_overlay.color.a = start_alpha
	_fade_tween = create_tween()
	_fade_tween.tween_property(_fade_overlay, "color:a", end_alpha, maxf(duration, 0.0))


# --- Hiển thị nội dung chat ---
## Từ khóa: bong bóng thoại, avatar, căn trái phải, người nói.
## Tạo bong bóng thoại từ tên người nói, nội dung và ảnh đại diện.
## Căn phải nhân vật chính; thu gọn bong bóng liên tiếp của cùng người nói và ảnh đại diện.
## Nếu animate bật, phát hiệu ứng xuất hiện.
func _append_dialogue(speaker: String, message: String, avatar_path: String = "", animate: bool = true) -> void:
	var msg := CHAT_MESSAGE_SCENE.instantiate()
	msg.set_font(CHAT_FONT)
	if avatar_path.is_empty():
		avatar_path = str(avatar_paths.get(speaker, ""))
	var avatar_tex: Texture2D = null
	if avatar_path != "" and ResourceLoader.exists(avatar_path):
		avatar_tex = load(avatar_path)
	var align_right := speaker in protagonist_speakers
	var compact := speaker == _last_speaker and speaker != "" and avatar_path == _last_avatar_path
	msg.setup_dialogue(speaker, message, avatar_tex, align_right, compact)
	_last_avatar_path = avatar_path
	if animate:
		msg.prepare_entrance()
	chat_feed.add_child(msg)


## Từ khóa: lời dẫn, narration, tin nhắn tường thuật.
## Thêm lời dẫn vào khung chat.
## Tắt animate để hiển thị ngay khi khôi phục lịch sử.
func _append_narration(message: String, animate: bool = true) -> void:
	var msg := CHAT_MESSAGE_SCENE.instantiate()
	msg.set_font(CHAT_FONT)
	msg.setup_narration(message)
	if animate:
		msg.prepare_entrance()
	chat_feed.add_child(msg)


## Từ khóa: dòng địa điểm, location divider, lịch sử chat.
## Thêm dòng tên địa điểm và ghi vào lịch sử nếu đang chơi.
## Bỏ qua địa điểm rỗng; bắt đầu nhóm thoại mới sau dòng phân cách.
func _append_location_divider(location: String) -> void:
	if location.is_empty():
		return
	if not _rebuilding_history:
		_chat_history.append({"location_divider": location})
	_last_speaker = ""
	var msg := CHAT_MESSAGE_SCENE.instantiate()
	msg.set_font(CHAT_FONT)
	msg.setup_location_divider(location)
	chat_feed.add_child(msg)


## Từ khóa: ảnh minh họa trong chat, căn chỉnh ảnh.
## Thêm ảnh vào khung chat theo vị trí căn chỉnh đã chọn.
## Việc dùng ảnh làm nền được xử lý riêng trong _process_json_events().
func _append_image(texture: Texture2D, alignment: HorizontalAlignment = HORIZONTAL_ALIGNMENT_CENTER, animate: bool = true) -> void:
	var msg := CHAT_MESSAGE_SCENE.instantiate()
	msg.setup_image(texture, alignment)
	if animate:
		msg.prepare_entrance()
	chat_feed.add_child(msg)
	
	
## Từ khóa: phát âm thanh, SFX, hiệu ứng âm thanh.
## Phát âm thanh trên bus SFX bằng player riêng, cho phép nhiều âm thanh phát cùng lúc.
## Player tự xóa khi phát xong; bỏ qua nếu không có âm thanh.
func play_sfx(stream: AudioStream = null) -> void:
	if stream == null:
		return
	var sfx_player := AudioStreamPlayer.new()
	sfx_player.bus = "SFX"
	sfx_player.stream = stream
	add_child(sfx_player)
	sfx_player.play()
	sfx_player.finished.connect(sfx_player.queue_free)


## Từ khóa: cuộn chat, kéo xuống cuối, cập nhật giao diện.
## Chờ giao diện cập nhật kích thước rồi cuộn chat xuống cuối.
## Kiểm tra scene còn hoạt động trước khi truy cập thanh cuộn.
func _scroll_to_bottom() -> void:
	if not is_inside_tree() or not is_instance_valid(scroll_container):
		return
	await get_tree().process_frame
	if not is_inside_tree():
		return
	await get_tree().process_frame
	if not is_inside_tree() or not is_instance_valid(scroll_container):
		return
	var v_scroll := scroll_container.get_v_scroll_bar()
	v_scroll.value = v_scroll.max_value


# --- Tiến trình hội thoại và điều khiển ---
## Từ khóa: gợi ý tiếp tục, continue hint, hiện hoặc ẩn hướng dẫn.
## Hiện hướng dẫn tiếp tục cho đến khi người chơi tự đọc tiếp lần đầu.
## Ẩn hướng dẫn khi đang chọn, chạy sự kiện/minigame hoặc đã xong chương.
func _update_continue_hint() -> void:
	var waiting_choice: bool = choice_overlay.visible
	continue_hint.visible = _progress_initialized and not _continue_hint_dismissed and not story_finished and not waiting_choice and not _events_running and not is_instance_valid(_active_minigame)


## Từ khóa: lựa chọn nội tuyến, choices của dòng hiện tại.
## Trả các lựa chọn gắn với dòng thoại hiện tại.
## Trả mảng rỗng nếu dòng không có lựa chọn hoặc vị trí đọc không hợp lệ.
func _current_line_choices() -> Array:
	if dialogue_index < 0 or dialogue_index >= current_dialogues.size():
		return []
	return current_dialogues[dialogue_index].get("choices", [])


## Từ khóa: hiện lựa chọn, inline choices, chờ sự kiện.
## Hiển thị lựa chọn của dòng hiện tại nếu người chơi chưa chọn.
## Chỉ cho chọn sau khi sự kiện hoặc minigame kết thúc.
func _try_show_inline_choices() -> void:
	var choices := _current_line_choices()
	if choices.is_empty() or _inline_choice_resolved or _events_running or is_instance_valid(_active_minigame):
		return
	show_choices(choices)


## Từ khóa: hiển thị hội thoại, dòng hiện tại, next_file, chuyển cảnh.
## Hiển thị dòng hiện tại nếu dòng đó chưa được thêm vào chat.
## Khi hết dòng, chờ lựa chọn, chuyển file nếu có next_file, hoặc sang cảnh tiếp theo.
## Sau khi hiển thị, cập nhật lựa chọn và gợi ý tiếp tục.
func show_current_line() -> void:
	_auto_elapsed = 0.0
	# Nếu đã đọc hết file, chuyển sang file kế tiếp nếu dòng cuối có next_file.
	if dialogue_index >= current_dialogues.size():
		if choice_overlay.visible:
			return
			
		if current_dialogues.size() > 0:
			var last_line: Dictionary = current_dialogues[current_dialogues.size() - 1]
			if last_line.has("next_file"):
				_trigger_next_file(str(last_line["next_file"]))
				return
		
		advance_scene()
		return

	if _lines_shown <= dialogue_index:
		_append_line(current_dialogues[dialogue_index])
		_lines_shown = dialogue_index + 1
		_inline_choice_resolved = false

	_try_show_inline_choices()
	_update_continue_hint()


## Từ khóa: chuyển file truyện, next_file, nạp nhánh JSON.
## Nạp file được chỉ định trong next_file rồi hiển thị dòng đầu tiên.
## Chỉ đặt lại vị trí đọc nếu nạp thành công; lịch sử chat vẫn được giữ lại.
func _trigger_next_file(next_file_name: String) -> void:
	var full_path := _resolve_story_path(next_file_name)
	if load_story(full_path):
		episode_index = 0
		scene_index = 0
		selected_choice_index = -1
		_has_dialogue_override = false
		_dialogue_override = []
		dialogue_index = 0
		_lines_shown = 0
		_last_speaker = ""
		load_scene_dialogues(false)
		show_current_line()
		save_progress()


## Từ khóa: input hội thoại, ui_accept, click chuột, đọc tiếp.
## Đọc dòng tiếp theo khi nhấn ui_accept hoặc nhấp chuột trái.
## Bỏ qua thao tác nếu chưa sẵn sàng, đang chờ lựa chọn/sự kiện hoặc truyện đã kết thúc.
## Không đọc tiếp khi nhấp lên nút; chuyển file trước nếu dòng cuối có next_file.
func _input(event: InputEvent) -> void:
	if not can_advance_dialogue():
		return
		
	if event.is_action_pressed("ui_accept") or (event is InputEventMouseButton and event.pressed and event.button_index == MOUSE_BUTTON_LEFT):
		if event is InputEventMouseButton and _is_pointer_over_interactive_control():
			return
		if not event is InputEventMouseButton and get_viewport().gui_get_focus_owner() is BaseButton:
			return
		# Không để cùng thao tác vừa đọc thoại vô tình chọn nút mới xuất hiện.
		get_viewport().set_input_as_handled()
		advance_dialogue()


## Từ khóa: khóa tiếp tục, điều kiện đọc thoại, trạng thái minigame.
## Kiểm tra điều kiện trước khi đọc tiếp; lớp con có thể bổ sung điều kiện riêng.
func can_advance_dialogue() -> bool:
	return _progress_initialized and not _exiting and not get_tree().paused and not choice_overlay.visible and not story_finished and not _events_running and not is_instance_valid(_active_minigame)


## Từ khóa: tiếp tục hội thoại, dòng kế tiếp, lưu tiến trình.
## Chuyển sang dòng kế tiếp, xử lý sự kiện và lưu tiến trình.
func advance_dialogue() -> void:
	if not can_advance_dialogue():
		return
	_auto_elapsed = 0.0
	_continue_hint_dismissed = true
	continue_hint.hide()
	if dialogue_index >= current_dialogues.size() - 1 and not current_dialogues.is_empty():
		var last_line: Dictionary = current_dialogues.back()
		if last_line.has("next_file"):
			_trigger_next_file(str(last_line["next_file"]))
			return
	dialogue_index += 1
	show_current_line()
	save_progress()


## Từ khóa: Auto, thời gian chờ thoại, tốc độ đọc tự động.
## Tính thời gian Auto chờ trước khi đọc dòng tiếp theo, dựa trên độ dài nội dung.
func get_auto_read_delay() -> float:
	if dialogue_index < 0 or dialogue_index >= current_dialogues.size():
		return 2.0
	var line: Dictionary = current_dialogues[dialogue_index]
	var message := str(line.get("message", line.get("text", "")))
	return maxf(2.0, 1.0 + message.length() / 24.0)


## Từ khóa: Auto play, tự động đọc thoại, tốc độ Auto, pause.
## GlobalMenu gọi hàm này cả khi tạm dừng để đặt lại thời gian chờ.
## Auto chỉ thay đổi tốc độ chuyển thoại, không ảnh hưởng hiệu ứng hoặc minigame.
func update_auto_play(delta: float, speed: int) -> void:
	speed = clampi(speed, 0, 2)
	if _auto_speed != speed:
		_auto_speed = speed
		_auto_elapsed = 0.0
	if speed == 0 or not can_advance_dialogue():
		_auto_elapsed = 0.0
		return
	_auto_elapsed += delta
	if _auto_elapsed >= get_auto_read_delay() / float(speed):
		advance_dialogue()


## Từ khóa: next scene, chuyển cảnh, chuyển tập, hết chương.
## Chuyển sang cảnh kế tiếp, hoặc sang tập mới khi đã hết cảnh trong tập.
## Khi hết truyện, báo GameManager hoàn thành chương để chuyển tiếp.
func advance_scene() -> void:
	if story_finished:
		return

	var episode: Dictionary = story_data["episodes"][episode_index]
	scene_index += 1

	if scene_index >= episode["scenes"].size():
		scene_index = 0
		episode_index += 1
		if episode_index >= story_data["episodes"].size():
			_append_narration("— Hết chương —")
			complete_chapter()
			return

	selected_choice_index = -1
	_has_dialogue_override = false
	_dialogue_override = []
	dialogue_index = 0
	_lines_shown = 0
	load_scene_dialogues(true)
	show_current_line()
	save_progress()


# --- Giao diện và xử lý lựa chọn ---
## Từ khóa: tạo nút lựa chọn, choice UI, nút Continue.
## Tạo nút cho từng lựa chọn và gọi _on_choice_selected() khi người chơi chọn.
## Sau khi tạo nút, hiện khung lựa chọn và ẩn gợi ý tiếp tục.
func show_choices(choices: Array) -> void:
	for child in choice_container.get_children():
		choice_container.remove_child(child)
		child.queue_free()

	for choice in choices:
		var btn := Button.new()
		btn.text = str(choice.get("text", choice.get("description", choice.get("option", "..."))))
		btn.add_theme_font_override("font", CHAT_FONT)
		btn.add_theme_font_size_override("font_size", 18)
		btn.add_theme_color_override("font_color", Color(0.88, 0.92, 0.93))
		btn.add_theme_color_override("font_hover_color", Color(1.0, 0.94, 0.80))
		btn.add_theme_color_override("font_focus_color", Color(1.0, 0.94, 0.80))
		btn.add_theme_color_override("font_pressed_color", Color(1.0, 0.94, 0.80))
		btn.add_theme_color_override("font_disabled_color", Color(0.57, 0.63, 0.66))
		btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		btn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		btn.custom_minimum_size.y = 64
		btn.add_theme_stylebox_override("normal", _choice_button_style(Color(0.10, 0.18, 0.22), Color(0.23, 0.34, 0.38)))
		btn.add_theme_stylebox_override("hover", _choice_button_style(Color(0.16, 0.29, 0.33), Color(0.77, 0.63, 0.40)))
		btn.add_theme_stylebox_override("pressed", _choice_button_style(Color(0.08, 0.15, 0.19), Color(0.89, 0.74, 0.47)))
		btn.add_theme_stylebox_override("disabled", _choice_button_style(Color(0.075, 0.12, 0.15), Color(0.17, 0.23, 0.26)))
		var focus_style := _choice_button_style(Color.TRANSPARENT, Color(0.94, 0.79, 0.50))
		focus_style.draw_center = false
		focus_style.set_border_width_all(2)
		btn.add_theme_stylebox_override("focus", focus_style)
		btn.pressed.connect(_on_choice_selected.bind(choice))
		choice_container.add_child(btn)

	choice_overlay.visible = true
	continue_hint.visible = false
	_focus_available_choices()


## Từ khóa: focus bàn phím, di chuyển giữa lựa chọn, bỏ qua nút khóa.
## Cho phép di chuyển focus giữa các lựa chọn khả dụng, bỏ qua nút bị khóa.
func _focus_available_choices() -> void:
	var buttons: Array[Button] = []
	for child in choice_container.get_children():
		if child is Button and not child.disabled:
			buttons.append(child)
	for index in range(buttons.size()):
		var button := buttons[index]
		var previous_path := button.get_path_to(buttons[(index - 1 + buttons.size()) % buttons.size()])
		var next_path := button.get_path_to(buttons[(index + 1) % buttons.size()])
		button.focus_neighbor_top = previous_path
		button.focus_neighbor_bottom = next_path
		button.focus_previous = previous_path
		button.focus_next = next_path
	if not buttons.is_empty():
		buttons[0].grab_focus()


## Từ khóa: giao diện nút lựa chọn, màu sắc, viền, khoảng đệm.
## Tạo kiểu nền, viền và khoảng đệm cho nút lựa chọn.
func _choice_button_style(background_color: Color, border_color: Color) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = background_color
	style.border_color = border_color
	style.set_border_width_all(1)
	style.set_corner_radius_all(12)
	style.content_margin_left = 22
	style.content_margin_right = 22
	style.content_margin_top = 16
	style.content_margin_bottom = 16
	return style


## Từ khóa: chọn nhánh, next_file, dialogues, next index, xác nhận lựa chọn.
## Xử lý lựa chọn của người chơi và thêm câu trả lời vào hội thoại.
## Ưu tiên chuyển file, sau đó dùng lời thoại riêng, rồi chuyển tới dòng next.
## Bỏ qua nếu sự kiện/minigame đang chạy hoặc truyện đã kết thúc.
func _on_choice_selected(choice: Dictionary) -> void:
	if story_finished or _events_running or is_instance_valid(_active_minigame):
		return
	choice_overlay.visible = false
	for child in choice_container.get_children():
		child.queue_free()

	_inline_choice_resolved = true
	var chosen_text := str(choice.get("text", choice.get("description", "")))
	if chosen_text != "":
		var reply := {"type": "dialogue", "speaker": choice_speaker, "message": chosen_text}
		if choice.has("avatar"):
			reply["avatar"] = choice["avatar"]
		_append_line(reply)
		call_deferred("_scroll_to_bottom")
		_last_speaker = choice_speaker

	# Nếu lựa chọn có next_file, chuyển file trước khi xử lý các dạng tiếp theo.
	if choice.has("next_file"):
		_trigger_next_file(str(choice["next_file"]))
		return

	if choice.has("dialogues"):
		selected_choice_index = get_current_scene().get("choices", []).find(choice)
		current_dialogues = choice.get("dialogues", [])
		_has_dialogue_override = true
		_dialogue_override = current_dialogues
		dialogue_index = 0
		_lines_shown = 0
		_last_speaker = ""
		show_current_line()
		save_progress()
		return

	var next_index := int(choice.get("next", -1))
	if next_index >= 0 and next_index < current_dialogues.size():
		dialogue_index = next_index
		_lines_shown = mini(_lines_shown, dialogue_index)
	else:
		dialogue_index += 1

	show_current_line()
	save_progress()


## Từ khóa: click chuột, nút tương tác, scrollbar, chặn đọc tiếp.
## Trả true nếu con trỏ đang ở trên nút hoặc thanh cuộn.
func _is_pointer_over_interactive_control() -> bool:
	var hovered_control := get_viewport().gui_get_hovered_control()
	while hovered_control != null:
		if hovered_control is BaseButton or hovered_control is ScrollBar:
			return true
		hovered_control = hovered_control.get_parent() as Control
	return false


# --- Lưu và khôi phục tiến trình ---
## Từ khóa: khôi phục save, vị trí thoại, lịch sử, trạng thái minigame.
## Khôi phục vị trí đọc, lịch sử và trạng thái minigame từ save của chương hiện tại.
## Phải nạp đúng file truyện trước để giới hạn vị trí đọc theo dữ liệu của file đó.
## Hàm này chỉ khôi phục dữ liệu; _rebuild_chat_history() dựng lại giao diện.
func restore_progress() -> void:
	var save_data: Dictionary = GameManager.load_game()
	if save_data.get("current_scene", "") != scene_file_path:
		return
	episode_index = clampi(int(save_data.get("episode_index", 0)), 0, story_data["episodes"].size() - 1)
	var scenes: Array = story_data["episodes"][episode_index].get("scenes", [])
	scene_index = clampi(int(save_data.get("scene_index", 0)), 0, scenes.size() - 1)
	selected_choice_index = int(save_data.get("selected_choice_index", -1))
	dialogue_index = maxi(int(save_data.get("dialogue_index", 0)), 0)
	_chat_history = save_data.get("chat_history", []).duplicate(true)
	minigame_state = save_data.get("minigame_state", {}).duplicate(true)
	_pending_minigame = save_data.get("pending_minigame", {}).duplicate(true)
	_has_dialogue_override = bool(save_data.get("has_dialogue_override", false))
	_dialogue_override = save_data.get("dialogue_override", []).duplicate(true)


## Từ khóa: lưu tiến trình chương, autosave, save_game, ngăn scene cũ ghi đè.
## Gửi tiến trình hiện tại cho GameManager để lưu.
## Bỏ qua nếu chương chưa sẵn sàng, đã kết thúc hoặc không còn là scene hiện tại.
## Nhờ đó callback cũ không ghi đè tiến trình của chương mới.
func save_progress() -> void:
	if story_finished or not _progress_initialized or GameManager.current_scene_path != scene_file_path or get_tree().current_scene != self:
		return
	GameManager.save_game(get_progress(), scene_file_path)


## Từ khóa: dữ liệu save, snapshot tiến trình, trạng thái minigame.
## Tạo Dictionary chứa dữ liệu cần thiết để tiếp tục chơi.
## Nếu minigame hỗ trợ get_save_state(), thêm trạng thái ván hiện tại vào dữ liệu.
## Việc ghi dữ liệu xuống file do GameManager thực hiện.
func get_progress() -> Dictionary:
	if not _progress_initialized or story_finished:
		return {}
	if is_instance_valid(_active_minigame) and _active_minigame.has_method("get_save_state"):
		_pending_minigame["state"] = _active_minigame.call("get_save_state")
	return {
		"chapter_id": chapter_id,
		"current_story_path": current_story_path,
		"episode_index": episode_index,
		"scene_index": scene_index,
		"dialogue_index": dialogue_index,
		"continue_hint_dismissed": _continue_hint_dismissed,
		"selected_choice_index": selected_choice_index,
		"inline_choice_resolved": _inline_choice_resolved,
		"has_dialogue_override": _has_dialogue_override,
		"dialogue_override": _dialogue_override,
		"chat_history": _chat_history,
		"music_state": MusicManager.snapshot(_music_event),
		"minigame_state": minigame_state,
		"pending_minigame": _pending_minigame,
		"chapter_state": get_chapter_state(),
		"fade_alpha": _get_saved_fade_alpha(),
		"completed": false,
	}


## Từ khóa: lưu fade, khôi phục độ tối màn hình, fade_alpha.
## Trả độ mờ cần lưu: 0 là trong suốt, 1 là màn hình đen hoàn toàn.
## Tính cả các hiệu ứng fade đang chờ để khi tiếp tục không bị dừng giữa chừng.
func _get_saved_fade_alpha() -> float:
	# Lưu trạng thái sau cùng của chuỗi fade thay vì độ mờ tạm thời.
	var alpha := _fade_target_alpha
	for event in _event_queue:
		if not event is Dictionary:
			continue
		var event_type := str(event.get("type", ""))
		if event_type in ["fade", "fade_in", "fade_out"]:
			var direction := str(event.get("direction", "out" if event_type == "fade" else event_type.trim_prefix("fade_")))
			if direction in ["in", "out"]:
				alpha = 0.0 if direction == "in" else 1.0
	return alpha


# --- Hoàn tất chương và mở rộng ở lớp con ---
## Từ khóa: hoàn thành chương, chapter_completed, chuyển chương.
## Đánh dấu chương đã kết thúc và báo cho GameManager chuyển tiếp.
## Có thể gọi nhiều lần nhưng tín hiệu chỉ được phát một lần.
func complete_chapter() -> void:
	if story_finished:
		return
	story_finished = true
	continue_hint.hide()
	chapter_completed.emit()


## Từ khóa: sự kiện riêng, custom event, override ở lớp con.
## Lớp con có thể ghi đè hàm này để xử lý sự kiện riêng.
## Trả true nếu đã xử lý; có thể chờ hiệu ứng hoặc minigame hoàn tất.
## Không chạy hàm này khi khôi phục lịch sử.
func _handle_chapter_event(_event: Dictionary) -> bool:
	return false


## Từ khóa: lưu dữ liệu riêng, chapter_state, override.
## Lớp con ghi đè hàm này để bổ sung dữ liệu riêng vào save.
## Chỉ lưu dữ liệu; không lưu Node hoặc Callable.
func get_chapter_state() -> Dictionary:
	return {}


## Từ khóa: khôi phục dữ liệu riêng, chapter_state, restore.
## Lớp con ghi đè hàm này để khôi phục dữ liệu riêng đã lưu.
## Khôi phục trạng thái, không chạy lại sự kiện cũ.
func restore_chapter_state(_state: Dictionary) -> void:
	pass


## Từ khóa: mở minigame, configure, restore_state, khóa hội thoại.
## Tạo minigame trong MinigameContainer và tạm khóa hội thoại.
## Minigame cần có signal finished(result: Dictionary); event_id dùng nhận diện trong save.
## Trả true nếu mở thành công và khôi phục trạng thái ván nếu có.
func start_minigame(scene: PackedScene, event_id: String, event: Dictionary = {}) -> bool:
	if scene == null or is_instance_valid(_active_minigame):
		push_error("[ChapterBase] Minigame scene không hợp lệ hoặc đang có minigame hoạt động.")
		if scene == null:
			_pending_minigame = {}
		return false
	if minigame_state.has(event_id) and bool(minigame_state[event_id].get("completed", false)):
		return false
	var instance := scene.instantiate()
	if not instance.has_signal("finished"):
		push_error("[ChapterBase] Minigame thiếu signal finished(result: Dictionary).")
		instance.free()
		_pending_minigame = {}
		return false
	var saved_state: Dictionary = _pending_minigame.get("state", {})
	_pending_minigame = {"event": event.duplicate(true), "state": saved_state}
	_pending_minigame["event"]["type"] = "minigame"
	_pending_minigame["event"]["id"] = event_id
	_pending_minigame["event"]["scene"] = scene.resource_path
	_active_minigame = instance
	_active_minigame_id = event_id
	# Kết nối trễ để bên gọi kịp chờ signal nếu minigame phát kết quả ngay trong _ready().
	instance.connect("finished", _on_minigame_finished, CONNECT_ONE_SHOT | CONNECT_DEFERRED)
	minigame_container.show()
	choice_overlay.hide()
	_update_continue_hint()
	if instance.has_method("configure"):
		instance.call("configure", event.get("config", {}))
	minigame_container.add_child(instance)
	if instance.has_method("restore_state"):
		instance.call("restore_state", saved_state)
	save_progress()
	return true


## Từ khóa: kết quả minigame, finished signal, outcome, đóng minigame.
## Lưu kết quả minigame, xóa giao diện minigame và báo cho sự kiện đang chờ.
## Sau đó cập nhật lựa chọn, gợi ý tiếp tục và tiến trình.
func _on_minigame_finished(result: Dictionary) -> void:
	if _exiting or not is_instance_valid(_active_minigame):
		return
	var event_id := _active_minigame_id
	minigame_state[event_id] = {"completed": true, "result": result.duplicate(true)}
	_active_minigame.queue_free()
	_active_minigame = null
	_active_minigame_id = ""
	_pending_minigame = {}
	minigame_container.hide()
	minigame_completed.emit(event_id, result)
	_try_show_inline_choices()
	_update_continue_hint()
	save_progress()

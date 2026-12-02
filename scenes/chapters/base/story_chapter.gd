class_name StoryChapter
extends ChapterBase
## Bổ sung luật riêng cho chiến dịch truyện: cờ trạng thái, manh mối, nhánh cảnh và mốc lưu.
## ChapterBase vẫn phụ trách giao diện hội thoại, sự kiện và minigame dùng chung.
## Từ khóa chung: chiến dịch, cờ truyện, điều kiện nhánh, checkpoint, sổ tay, minigame.

const Notebook = preload("res://scenes/ui/story_notebook.gd")
## Ba cờ chuẩn bị dùng trong sổ tay và điều kiện mở kết thúc E1.
const PREPARATIONS = Notebook.FLAGS
var notebook: Control
# Lưu giờ của dòng truyện gần nhất để nhãn địa điểm không ghi đè giờ hiển thị.
var _story_clock := ""


# --- Khởi tạo và nhận diện chiến dịch ---

## Từ khóa: khởi tạo chương, tải cờ truyện, sổ tay, Continue.
## Nạp trạng thái chiến dịch trước khi ChapterBase khôi phục tiến trình, rồi tạo sổ tay.
## Ghi mốc đầu cảnh sau khi lớp cha đăng ký chương và khôi phục tiến trình.
func _ready() -> void:
	GameManager.load_campaign()
	super._ready()
	notebook = Notebook.new()
	add_child(notebook)
	call_deferred("_record_entry_checkpoint")


## Từ khóa: chơi mới, mốc đầu cảnh, checkpoint, tiếp tục từ save.
## Tạo mốc đầu cảnh nếu đang mở chapter từ save ở dòng đầu tiên.
## Không ghi đè mốc cũ để tiếp tục chơi vẫn khôi phục đúng trạng thái ban đầu.
func _record_entry_checkpoint() -> void:
	# Khi chuyển chương, tiến trình có thể được khôi phục thay vì khởi tạo như một lượt chơi mới.
	if not is_campaign() or story_finished or dialogue_index != 0:
		return
	var checkpoint := str(get_current_scene().get("checkpoint", ""))
	if not checkpoint.is_empty() and not GameManager.story_checkpoints.has(checkpoint):
		GameManager.remember_checkpoint(checkpoint, get_progress())


## Từ khóa: nhận diện chiến dịch, story path, dữ liệu truyện mới và cũ.
## Chỉ áp dụng luật chiến dịch cho dữ liệu trong thư mục story; truyện cũ dùng luật lớp cha.
func is_campaign() -> bool:
	return current_story_path.begins_with("res://data/story/")


# --- Điều kiện, cờ truyện và tổng kết chuẩn bị ---

## Từ khóa: kiểm tra điều kiện, when, requires, cờ chiến dịch.
## Trả true nếu mọi điều kiện đều khớp; điều kiện rỗng luôn đúng.
## Cờ boolean chưa tồn tại được xem là false; giá trị khác kiểu hoặc khác giá trị không khớp.
func matches(conditions: Dictionary) -> bool:
	for key in conditions:
		var expected: Variant = conditions[key]
		if not GameManager.campaign_state.has(key):
			if typeof(expected) == TYPE_BOOL and not expected:
				continue
			return false
		var actual: Variant = GameManager.campaign_state[key]
		if typeof(actual) != typeof(expected):
			return false
		if actual != expected:
			return false
	return true


## Từ khóa: cập nhật cờ, set, thêm clue, manh mối trong sổ tay.
## Cập nhật các cờ trong `set` và thêm hoặc thay manh mối theo ID.
## Chỉ đổi trạng thái trong bộ nhớ; hàm gọi sẽ quyết định khi nào lưu.
func apply_effects(data: Dictionary) -> void:
	for key in data.get("set", {}):
		GameManager.campaign_state[key] = data["set"][key]
	if data.has("clue"):
		var clue: Dictionary = data["clue"]
		var clues: Dictionary = GameManager.campaign_state.get("clues", {})
		clues[clue["id"]] = clue.duplicate(true)
		GameManager.campaign_state["clues"] = clues


## Từ khóa: tổng kết chuẩn bị, checklist, cờ E1, điều kiện kết thúc.
## Tạo phần tổng kết từ ba cờ chuẩn bị; nội dung này không thay đổi điều kiện kết thúc.
func preparation_summary() -> String:
	var lines: Array[String] = ["Những việc đã chuẩn bị trước khi ngủ"]
	var all_preparations_ready := true
	for key in PREPARATIONS:
		var done := bool(GameManager.campaign_state.get(key, false))
		all_preparations_ready = all_preparations_ready and done
		lines.append("%s: %s" % ["Đã làm xong" if done else "Chưa làm xong", PREPARATIONS[key]])
	lines.append("Bạn đã chuẩn bị đủ để Vy nói trọn lời chào và Kiên trở về." if all_preparations_ready else "Bạn vẫn có thể đi tiếp, nhưng cần làm đủ các việc trên để mở thêm lựa chọn kết thúc.")
	return "\n".join(lines)


# --- Nạp và khôi phục hội thoại ---

## Từ khóa: nạp hội thoại, địa điểm, giờ truyện, nhãn thời gian.
## Để lớp cha nạp hội thoại, sau đó hiển thị lại giờ truyện nếu có.
func load_scene_dialogues(show_location: bool = true) -> void:
	super.load_scene_dialogues(show_location)
	if is_campaign() and not _story_clock.is_empty():
		location_label.text = _story_clock


## Từ khóa: thời gian dòng thoại, chat, dựng lại lịch sử, save.
## Lưu giờ trên dòng hiện tại trước khi lớp cha thêm tin nhắn, kể cả lúc khôi phục lịch sử.
func _append_line(line: Dictionary, scroll: bool = true, play_sound: bool = true, animate: bool = true) -> void:
	if is_campaign() and not str(line.get("time", "")).is_empty():
		_story_clock = str(line["time"])
	super._append_line(line, scroll, play_sound, animate)


## Từ khóa: khôi phục lịch sử, điều kiện when, lọc dòng thoại.
func _can_restore_line(line: Dictionary) -> bool:
	return not is_campaign() or matches(line.get("when", {}))


## Từ khóa: Continue, lịch sử chat, avatar, giờ, nhạc và nền.
## Cập nhật phần hiển thị của lịch sử đã lưu theo dữ liệu truyện hiện tại.
## Không lọc lại điều kiện hoặc áp dụng hiệu ứng vì trạng thái có thể đã đổi sau khi đọc.
func _rebuild_chat_history() -> void:
	if is_campaign():
		var sources: Array = []
		for entry in _chat_history:
			if entry.has("location_divider"):
				sources.clear()
				for scene in story_data["episodes"][0]["scenes"]:
					if scene.get("location", "") != entry["location_divider"]:
						continue
					for line in scene.get("dialogues", []):
						sources.append(line)
						for choice in line.get("choices", []):
							var reply: Dictionary = choice.duplicate(true)
							reply["speaker"] = choice_speaker
							sources.append(reply)
							if choice.has("confirm"):
								var confirmed := reply.duplicate(true)
								confirmed["text"] = choice["confirm"]
								sources.append(confirmed)
				continue
			for authored in sources:
				if authored.get("speaker", "") == entry.get("speaker", "") and str(authored.get("text", "")) == str(entry.get("text", entry.get("message", ""))):
					_refresh_saved_presentation(entry, authored)
					break
	super._rebuild_chat_history()


## Từ khóa: sửa dữ liệu trình bày trong save, avatar, thời gian, cue âm thanh/hình nền.
func _refresh_saved_presentation(entry: Dictionary, authored: Dictionary) -> void:
	for field in ["avatar", "time"]:
		if authored.has(field):
			entry[field] = authored[field]
	var original: Variant = entry.get("events", entry.get("event", []))
	var events: Array = [original] if original is Dictionary else original.duplicate(true)
	var source: Variant = authored.get("events", authored.get("event", []))
	var source_events: Array = [source] if source is Dictionary else source
	var is_presentation := func(event: Dictionary) -> bool: return event.get("type", "") in ["change_music", "change_background"]
	var cues := source_events.filter(is_presentation)
	if events.filter(is_presentation) != cues:
		entry["events"] = events.filter(func(event: Dictionary) -> bool: return not is_presentation.call(event)) + cues.duplicate(true)


# --- Hiển thị dòng truyện và lựa chọn ---

## Từ khóa: hiển thị dòng, lọc when, áp dụng set, summary, checkpoint.
## Bỏ qua các dòng không thỏa when, áp dụng hiệu ứng rồi nhờ lớp cha hiển thị dòng kế tiếp.
## Tạo nội dung summary từ trạng thái chuẩn bị và lưu mốc nếu cảnh có checkpoint.
func show_current_line() -> void:
	if is_campaign():
		while dialogue_index < current_dialogues.size() and not matches(current_dialogues[dialogue_index].get("when", {})):
			dialogue_index += 1
		if dialogue_index < current_dialogues.size() and _lines_shown <= dialogue_index:
			apply_effects(current_dialogues[dialogue_index])
			if current_dialogues[dialogue_index].has("summary"):
				current_dialogues[dialogue_index]["message"] = preparation_summary()
	super.show_current_line()
	if is_campaign() and dialogue_index == 0 and not story_finished:
		var checkpoint := str(get_current_scene().get("checkpoint", ""))
		if not checkpoint.is_empty():
			GameManager.remember_checkpoint(checkpoint, get_progress())


## Từ khóa: lọc choices, điều kiện when, lựa chọn nhánh.
## Chỉ giữ lựa chọn thỏa `when`; lựa chọn không thỏa `requires` vẫn hiện nhưng bị khóa.
func _current_line_choices() -> Array:
	var choices: Array = []
	for choice in super._current_line_choices():
		if matches(choice.get("when", {})):
			choices.append(choice)
	return choices


## Từ khóa: nút lựa chọn, khóa requires, việc chuẩn bị còn thiếu, bàn phím.
## Khóa lựa chọn chưa đủ requires và cho biết người chơi còn thiếu việc gì.
## Đưa tiêu điểm bàn phím đến lựa chọn khả dụng đầu tiên.
func show_choices(choices: Array) -> void:
	super.show_choices(choices)
	for index in range(choices.size()):
		var choice: Dictionary = choices[index]
		var button := choice_container.get_child(index) as Button
		button.disabled = not matches(choice.get("requires", {}))
		if button.disabled:
			var missing: Array[String] = []
			for key in choice.get("requires", {}):
				if not bool(GameManager.campaign_state.get(key, false)):
					missing.append(PREPARATIONS.get(key, key))
			button.text += "\nCần làm thêm: " + ", ".join(missing)
		elif choice.has("description"):
			button.text += "\n" + str(choice["description"])
	_focus_available_choices()


# --- Xử lý lựa chọn và chuyển cảnh ---

## Từ khóa: chọn nhánh, xác nhận, hủy, checkpoint, requires, go.
## Xử lý xác nhận, hủy và khôi phục mốc trước khi áp dụng lựa chọn.
## Không nhận thao tác khi sổ tay, sự kiện hoặc minigame đang hoạt động.
func _on_choice_selected(choice: Dictionary) -> void:
	if is_instance_valid(notebook) and notebook.is_open():
		return
	if not is_campaign():
		super._on_choice_selected(choice)
		return
	if story_finished or _events_running or is_instance_valid(_active_minigame) or not matches(choice.get("requires", {})):
		return
	if choice.get("cancel", false):
		show_choices(_current_line_choices())
		return
	if choice.has("confirm"):
		var confirmed: Dictionary = choice.duplicate(true)
		confirmed.erase("confirm")
		confirmed["text"] = str(choice["confirm"])
		show_choices([confirmed, {"text": "Quay lại", "cancel": true}])
		return
	if choice.has("checkpoint"):
		GameManager.restore_checkpoint(str(choice["checkpoint"]))
		return
	apply_effects(choice)
	choice_overlay.hide()
	_inline_choice_resolved = true
	var reply := {"speaker": choice_speaker, "text": choice["text"]}
	# Chỉ thêm sự kiện vào lời đáp sau khi lựa chọn đã được xác nhận và đủ điều kiện.
	for field in ["avatar", "time", "events"]:
		if choice.has(field):
			reply[field] = choice[field]
	_append_line(reply)
	if choice.has("go"):
		go_to_scene(str(choice["go"]))
	else:
		dialogue_index += 1
		show_current_line()
	save_progress()


## Từ khóa: chuyển cảnh theo ID, go, reset vị trí thoại, lưu tiến trình.
## Chuyển tới cảnh theo ID, đặt lại vị trí hội thoại rồi lưu tiến trình.
## ID rỗng kết thúc chương; ID không tồn tại sẽ báo lỗi và giữ nguyên cảnh hiện tại.
func go_to_scene(id: String) -> void:
	if id.is_empty():
		save_progress()
		complete_chapter()
		return
	var scenes: Array = story_data["episodes"][0]["scenes"]
	for index in range(scenes.size()):
		if str(scenes[index].get("id", "")) == id:
			episode_index = 0
			scene_index = index
			dialogue_index = 0
			_lines_shown = 0
			selected_choice_index = -1
			_has_dialogue_override = false
			_dialogue_override = []
			load_scene_dialogues()
			show_current_line()
			save_progress()
			return
	push_error("Không tìm thấy cảnh truyện: " + id)


# --- Chuyển cảnh ---

## Từ khóa: next scene, chuyển nhánh, điều kiện when, cảnh mặc định.
## Chuyển theo trường next: dùng ID trực tiếp hoặc chọn nhánh đầu tiên thỏa when.
## Nếu next là danh sách, cần có nhánh mặc định không kèm điều kiện.
func advance_scene() -> void:
	if not is_campaign():
		super.advance_scene()
		return
	var target: Variant = get_current_scene().get("next", "")
	if target is Array:
		for branch in target:
			if matches(branch.get("when", {})):
				go_to_scene(str(branch["go"]))
				return
		push_error("Cảnh truyện không có nhánh mặc định: " + _current_scene_id)
		return
	go_to_scene(str(target))


# --- Kết quả minigame và hoàn thành chương ---

## Từ khóa: kết quả minigame, outcome, nhánh thắng/thua, áp dụng set.
## Áp dụng hiệu ứng của nhánh khớp outcome trước khi lớp cha xóa dữ liệu minigame đang chờ.
## Vẫn hỗ trợ sự kiện cũ có outcome "done" và hiệu ứng đặt trực tiếp trên sự kiện.
func _on_minigame_finished(result: Dictionary) -> void:
	if not _exiting:
		var event: Dictionary = _pending_minigame.get("event", {})
		if is_campaign():
			var outcome := str(result.get("outcome", ""))
			var branch: Variant = event.get("branches", {}).get(outcome, {})
			if branch is Dictionary:
				apply_effects(branch)
		if result.get("outcome", "") == "done":
			apply_effects(event)
	super._on_minigame_finished(result)


## Từ khóa: hoàn thành chương 5, lưu ending, bộ sưu tập kết thúc, credits.
## Lưu kết thúc hợp lệ vào bộ sưu tập khi hoàn thành chương 5.
## ChapterBase bảo đảm chỉ phát tín hiệu hoàn thành một lần.
func complete_chapter() -> void:
	if is_campaign() and chapter_id == "chapter_05" and not story_finished:
		var ending := str(GameManager.campaign_state.get("ending_id", ""))
		if ending in ["E1", "E2", "E3", "E4"] and not GameManager.seen_endings.has(ending):
			GameManager.seen_endings.append(ending)
		save_progress()
	super.complete_chapter()


# --- Khóa điều khiển hội thoại ---

## Từ khóa: khóa hội thoại, sổ tay, Auto, ui_accept, tiếp tục.
## Chặn mọi cách tiếp tục hội thoại khi sổ tay đang mở, kể cả Auto và phím xác nhận.
func can_advance_dialogue() -> bool:
	if is_instance_valid(notebook) and notebook.is_open():
		return false
	return super.can_advance_dialogue()

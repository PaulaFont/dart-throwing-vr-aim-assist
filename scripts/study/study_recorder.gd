# scripts/study/study_recorder.gd
# Saves one participant's user study, three files in user://study/ (on the Quest that is
# private app storage; copy them off with tools/pull_study_data.ps1):
#   <name>_<date-time>_session.json  who, when, block order and the settings of each block
#   <name>_<date-time>_answers.csv   one row per answer
#   <name>_<date-time>_throws.csv    the ThrowLogger row of every throw + study columns
# Every row is flushed straight away, so a crash loses nothing already answered.
class_name StudyRecorder
extends RefCounted

const DIR := "user://study"
const COUNTER := DIR + "/next_participant.txt"
const ANSWER_HEADER := "time,participant,name,comparison,block,configuration,condition,question,answer"
const THROW_HEADER := "participant,name,comparison,block,configuration,condition,phase,dart_in_phase,counted,grip_pitch,grip_yaw,"

var participant := 0
var participant_name := ""
var prefix := ""          # user://study/<name>_<date-time>
var session := {}
var _answers: FileAccess
var _logger: ThrowLogger


## Next participant number (1, 2, 3...), kept on the device so the order stays balanced.
static func next_number() -> int:
	DirAccess.make_dir_recursive_absolute(DIR)
	var n := 1
	if FileAccess.file_exists(COUNTER):
		n = maxi(1, FileAccess.get_file_as_string(COUNTER).strip_edges().to_int())
	var f := FileAccess.open(COUNTER, FileAccess.WRITE)
	if f:
		f.store_string(str(n + 1))
	return n


## Letters, digits, - and _ only, so it is a safe file name.
static func safe_name(raw: String) -> String:
	var out := ""
	for c in raw.strip_edges().replace(" ", "_"):
		if c == "_" or c == "-" or (c >= "a" and c <= "z") or (c >= "A" and c <= "Z") or (c >= "0" and c <= "9"):
			out += c
	return out if out != "" else "anonymous"


func start(number: int, name: String, plan: Array, logger: ThrowLogger) -> void:
	participant = number
	participant_name = name
	DirAccess.make_dir_recursive_absolute(DIR)
	var stamp := Time.get_datetime_string_from_system().replace(":", "-").replace("T", "_")
	prefix = "%s/%s_%s" % [DIR, safe_name(name), stamp]
	session = {
		"participant": number,
		"name": name,
		"started": Time.get_datetime_string_from_system(),
		"finished": "",
		"completed": false,
		"blocks": plan,
	}
	save_session()
	_answers = FileAccess.open(prefix + "_answers.csv", FileAccess.WRITE)
	if _answers == null:
		push_error("StudyRecorder: cannot write " + prefix + "_answers.csv")
	else:
		_answers.store_line(ANSWER_HEADER)
		_answers.flush()
	_logger = logger
	if logger:
		logger.open_file(prefix + "_throws.csv", THROW_HEADER)
	print("Study data: ", ProjectSettings.globalize_path(prefix), "_*")


func answer(comparison: String, block: int, configuration: String, condition: String,
		question: String, value: String) -> void:
	if _answers == null:
		return
	var cells := [Time.get_datetime_string_from_system(), participant, _csv(participant_name),
			comparison, block, configuration, condition, question, _csv(value)]
	_answers.store_line(",".join(cells.map(func(x): return str(x))))
	_answers.flush()


## Cells in front of each throw row (THROW_HEADER order).
func throw_cells(comparison: String, block: int, configuration: String, condition: String,
		phase: String, dart: int, counted: bool, pitch: int, yaw: int) -> Array:
	return [participant, _csv(participant_name), comparison, block, configuration, condition,
			phase, dart, counted, pitch, yaw]


func finish() -> void:
	session.finished = Time.get_datetime_string_from_system()
	session.completed = true
	save_session()
	if _answers:
		_answers.close()
		_answers = null
	if _logger and _logger.file:
		_logger.file.close()   # the study is over, nothing more to log
		_logger.file = null


func save_session() -> void:
	var f := FileAccess.open(prefix + "_session.json", FileAccess.WRITE)
	if f:
		f.store_string(JSON.stringify(session, "  "))


static func _csv(text: String) -> String:
	return text.replace(",", " ").replace("\n", " ")

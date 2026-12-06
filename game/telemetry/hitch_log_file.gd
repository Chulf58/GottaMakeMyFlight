class_name HitchLogFile
extends RefCounted
## One hitch-log .jsonl file with a 2 MiB size cap (decision hitchlog-lag-spike-
## telemetry-ships-under-game-telemetry-defa). Mirrors QuitLogFile with its own
## "hitchlog_" prefix so session pruning never collides with QuitLog files, and
## accepts pre-serialized JSON lines so spike queues can flush in batches.

enum Put { WRITTEN, CAPPED_NOW, DROPPED, FAILED }

const DEFAULT_MAX_BYTES := 2 * 1024 * 1024
## Kept free under the cap for the capped notice and session_end tail lines.
const NOTICE_ROOM := 512
const SUFFIX := ".jsonl"
## Every session file this log writes starts with it, so pruning never touches
## QuitLog files or a tester's .jsonl in the same folder.
const PREFIX := "hitchlog_"

var max_bytes := DEFAULT_MAX_BYTES
## The absolute path, or "" before open().
var path := ""
var bytes := 0
var capped := false
## True once a write failed; the file takes nothing more.
var failed := false
var _file: FileAccess
var _noticed := false


## The newest `keep` sessions in `dir` stay; the others are deleted. A session
## is a hitchlog_<stem>.jsonl file, ordered by modified time and then by name.
## Every other file (including quitlog_*.jsonl and optional `exclude_name`) is
## left alone.
static func prune_sessions(dir: String, keep: int, exclude_name := "") -> int:
	var absolute := ProjectSettings.globalize_path(dir)
	if not DirAccess.dir_exists_absolute(absolute):
		return 0
	var sessions: Array[Array] = []
	for name in DirAccess.get_files_at(absolute):
		if is_session_name(name) and name != exclude_name:
			var file := "%s/%s" % [absolute, name]
			sessions.append([FileAccess.get_modified_time(file), name])
	sessions.sort()
	var gone := 0
	for i in maxi(0, sessions.size() - keep):
		var file := "%s/%s" % [absolute, sessions[i][1]]
		if DirAccess.remove_absolute(file) != OK:
			push_error("HitchLogFile: cannot delete %s" % file)
		else:
			gone += 1
	return gone


## Whether `name` is a file name this log writes.
static func is_session_name(name: String) -> bool:
	return name.begins_with(PREFIX) and name.ends_with(SUFFIX)


## Opens (truncates) the file at `file_path`, a user:// or absolute path, and
## makes its folder. Returns false with an error when it cannot be opened.
func open(file_path: String) -> bool:
	var absolute := ProjectSettings.globalize_path(file_path)
	DirAccess.make_dir_recursive_absolute(absolute.get_base_dir())
	_file = FileAccess.open(absolute, FileAccess.WRITE)
	if _file == null:
		push_error("HitchLogFile: cannot open %s: %s" % [absolute, FileAccess.get_open_error()])
		return false
	path = absolute
	bytes = 0
	capped = false
	failed = false
	_noticed = false
	return true


## Serializes and writes `record` as one line.
func put(record: Dictionary) -> Put:
	if _file == null or capped or failed:
		return Put.DROPPED
	return put_line(JSON.stringify(record))


## Writes a pre-serialized JSON line. CAPPED_NOW the first time a line does not
## fit (the line is dropped), DROPPED after that or when no file is open.
func put_line(line: String) -> Put:
	if _file == null or capped or failed:
		return Put.DROPPED
	var size := line.to_utf8_buffer().size() + 1
	if bytes + size > max_bytes - NOTICE_ROOM:
		capped = true
		return Put.CAPPED_NOW
	if not _store(line):
		return Put.FAILED
	bytes += size
	return Put.WRITTEN


## Writes the one notice of a capped file into the room kept for it and
## flushes. Later calls write nothing.
func put_notice(record: Dictionary) -> void:
	if _file == null or _noticed:
		return
	_noticed = true
	put_tail(record)


## Writes `record` into the room kept under the cap, whether the file is capped
## or not, and flushes. The notice and the session end use it.
func put_tail(record: Dictionary) -> void:
	if _file == null or failed:
		return
	var line := JSON.stringify(record)
	if _store(line):
		bytes += line.to_utf8_buffer().size() + 1
		flush()


## Flushes. A failed flush ends the file's writing like a failed store.
func flush() -> void:
	if _file == null or failed:
		return
	_file.flush()
	_check_write()


## Takes over an already open `file`, for a test that needs a write to fail.
func use(file: FileAccess, absolute_path: String) -> void:
	_file = file
	path = absolute_path
	bytes = 0
	capped = false
	failed = false
	_noticed = false


func is_open() -> bool:
	return _file != null


func close() -> void:
	if _file != null:
		_file.close()
		_file = null


func _store(line: String) -> bool:
	_file.store_line(line)
	return _check_write()


## Reports a write error once, with the path, and stops the file taking more.
func _check_write() -> bool:
	var err := _file.get_error()
	if err == OK:
		return true
	failed = true
	push_error("HitchLogFile: cannot write %s (error %d); the log stops" % [path, err])
	return false

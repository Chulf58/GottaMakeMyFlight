class_name TestPlaytestHookStaff
extends GdUnitTestSuite
## A playtest can staff the airport through the hook (hire_staff), and the
## snapshot reports the staff counts, on the real main scene.

const MAIN := "res://main/main.tscn"
const HOOK := preload("res://debug/playtest_hook.gd")
var _dir := SaveTestKit.run_dir("playtest_staff_test")

var _main: Node
var _hook: Node


func before() -> void:
	_main = load(MAIN).instantiate()
	add_child(_main)
	(_main.get_node("SimClock") as SimClock).set_paused(true)
	_hook = HOOK.new()
	_hook.configure(true, _dir)
	add_child(_hook)
	assert_bool(_hook.attach(_main)).is_true()


func after() -> void:
	_hook.detach()
	_hook.free()
	_main.free()
	for name in DirAccess.get_files_at(_dir):
		DirAccess.remove_absolute("%s/%s" % [_dir, name])
	DirAccess.remove_absolute(_dir)


func test_a_new_game_snapshot_shows_no_staff() -> void:
	var staff: Dictionary = _hook.snapshot()["staff"]
	(
		assert_dict(staff)
		. is_equal(
			{
				"checkin": {"hired": 0, "on_duty": 0},
				"security": {"hired": 0, "on_duty": 0},
				"gate": {"hired": 0, "on_duty": 0},
				"shop": {"hired": 0, "on_duty": 0},
				"cleaner": {"hired": 0, "on_duty": 0},
				"ramp": {"hired": 0, "on_duty": 0},
			}
		)
	)


func test_hire_staff_hires_by_role_name() -> void:
	var pool := _main.get_node("Staff") as StaffSim
	var id: int = _hook.hire_staff("checkin")
	assert_int(id).is_greater(0)
	assert_int(pool.get_member(id).role).is_equal(StaffMember.Role.CHECKIN)
	assert_int(_hook.hire_staff("security")).is_greater(id)
	var gate: int = _hook.hire_staff("gate")
	assert_int(pool.get_member(gate).role).is_equal(StaffMember.Role.GATE)
	var shop: int = _hook.hire_staff("shop")
	assert_int(pool.get_member(shop).role).is_equal(StaffMember.Role.SHOP)
	var cleaner: int = _hook.hire_staff("cleaner")
	assert_int(pool.get_member(cleaner).role).is_equal(StaffMember.Role.CLEANER)
	var ramp: int = _hook.hire_staff("ramp")
	assert_int(pool.get_member(ramp).role).is_equal(StaffMember.Role.RAMP)
	var staff: Dictionary = _hook.snapshot()["staff"]
	assert_int(staff["checkin"]["hired"]).is_equal(1)
	assert_int(staff["security"]["hired"]).is_equal(1)
	assert_int(staff["gate"]["hired"]).is_equal(1)
	assert_int(staff["shop"]["hired"]).is_equal(1)
	assert_int(staff["cleaner"]["hired"]).is_equal(1)
	assert_int(staff["ramp"]["hired"]).is_equal(1)


func test_fire_staff_fires_by_role_name() -> void:
	while _hook.fire_staff("cleaner"):
		pass
	var id: int = _hook.hire_staff("cleaner")
	assert_int(id).is_greater(0)
	assert_int(_hook.snapshot()["staff"]["cleaner"]["hired"]).is_equal(1)
	assert_bool(_hook.fire_staff("cleaner")).is_true()
	assert_int(_hook.snapshot()["staff"]["cleaner"]["hired"]).is_equal(0)
	assert_bool(_hook.fire_staff("cleaner")).is_false()
	assert_bool(_hook.fire_staff("cook")).is_false()


func test_an_unknown_role_hires_nobody() -> void:
	var pool := _main.get_node("Staff") as StaffSim
	var before_count := pool.member_ids().size()
	assert_int(_hook.hire_staff("cook")).is_equal(0)
	assert_int(pool.member_ids().size()).is_equal(before_count)

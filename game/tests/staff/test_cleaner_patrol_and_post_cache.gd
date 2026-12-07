class_name TestCleanerPatrolAndPostCache
extends GdUnitTestSuite
## Regression tests for CleanerJobs.patrol_path caching, StaffPosts._after_next_step
## warm path-cache seeding, and HitchLog.Span.STAFF_SIM timing split.

var _worlds: Array[PassengerTestWorld] = []


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func after_test() -> void:
	for world in _worlds:
		world.free_all()
	_worlds.clear()
	CleanerJobs.clear_patrol_cache()
	HitchLog.current = null
	HitchLog.protected_dir = HitchLog.DIR


func test_cleaner_patrol_path_cache_matches_uncached_and_invalidates_on_edit() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(24, 24))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(12, 23), 2)
	var world := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	_worlds.append(world)

	var c1 := world.staff.hire(StaffMember.Role.CLEANER)
	var c2 := world.staff.hire(StaffMember.Role.CLEANER)
	var m1 := world.staff.get_member(c1)
	var m2 := world.staff.get_member(c2)

	CleanerJobs.clear_patrol_cache()
	var p1_cold := CleanerJobs.patrol_path(world.staff, m1, 50)
	assert_int(p1_cold.size()).is_greater_equal(2)
	var p2_warm := CleanerJobs.patrol_path(world.staff, m2, 50)
	assert_int(p2_warm.size()).is_greater_equal(2)

	CleanerJobs.clear_patrol_cache()
	var p2_cold := CleanerJobs.patrol_path(world.staff, m2, 50)
	assert_array(p2_warm).is_equal(p2_cold)

	# Adding a bin at a non-4-step cell changes patrol_bin_spots() and invalidates cache.
	var bin_res := grid.apply(BuildEdit.place_object(MessSim.BIN_ID, Vector2i(11, 15), 0))
	assert_bool(bin_res.ok).is_true()
	var p1_after := CleanerJobs.patrol_path(world.staff, m1, 50)
	assert_int(p1_after.size()).is_greater_equal(2)
	assert_array(p1_after).is_not_equal(p1_cold)
	CleanerJobs.clear_patrol_cache()
	var p1_after_uncached := CleanerJobs.patrol_path(world.staff, m1, 50)
	assert_array(p1_after).is_equal(p1_after_uncached)


func test_staff_posts_after_next_step_warm_cache_matches_cold() -> void:
	var grid := SecurityTestWorld.build_grid(true)
	var world := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	_worlds.append(world)
	world.auto_staff = false
	var arch_id: int = world.sim.layout.scanners[0]
	assert_bool(world.sim.layout.security_lanes.is_complete(arch_id)).is_true()

	var s1 := world.staff.hire(StaffMember.Role.SECURITY)
	var s2 := world.staff.hire(StaffMember.Role.SECURITY)
	world.run_to(3)
	assert_bool(world.staff.get_member(s1).state != StaffMember.State.OFF_SHIFT).is_true()
	assert_bool(world.staff.get_member(s2).state != StaffMember.State.OFF_SHIFT).is_true()

	var helper_warm := StaffPosts.helper_from(world.staff, arch_id)
	world.staff._staff_path_cache.clear()
	world.staff._pool_path_cache.clear()
	var helper_cold := StaffPosts.helper_from(world.staff, arch_id)
	assert_int(helper_warm).is_equal(helper_cold)


func test_hitch_log_splits_staff_sim_from_pax_sim() -> void:
	var grid := PassengerTestWorld.floored(Vector2i(24, 24))
	PassengerTestWorld.place(grid, &"entrance_door", Vector2i(12, 23), 2)
	var world := PassengerTestWorld.make(grid, FlightSim.schedule_starts(0))
	_worlds.append(world)
	for _c in 16:
		world.staff.hire(StaffMember.Role.CLEANER)
	world.run_to(49)
	CleanerJobs.clear_patrol_cache()

	var dir := SaveTestKit.run_dir("staff_sim_span")
	var session := HitchLog.new()
	assert_bool(session.open(dir, "split")).is_true()
	HitchLog.current = session
	session.begin_frame()
	world.step()
	session.end_frame(0.050)
	HitchLog.current = null
	var path := session.path
	session.end("done")

	var recs := []
	for line in FileAccess.get_file_as_string(path).strip_edges().split("\n", false):
		recs.append(JSON.parse_string(line))
	assert_int(recs.size()).is_greater_equal(2)
	var spans: Dictionary = recs[1]["spans_ms"]
	assert_bool(spans.has("staff_sim")).is_true()
	assert_float(float(spans["staff_sim"])).is_greater(0.0)

	var abs_dir := ProjectSettings.globalize_path(dir)
	for f in DirAccess.get_files_at(abs_dir):
		DirAccess.remove_absolute("%s/%s" % [abs_dir, f])
	DirAccess.remove_absolute(abs_dir)

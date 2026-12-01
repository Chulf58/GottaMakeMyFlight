class_name TestStaffPool
extends GdUnitTestSuite
## Hiring puts staff in the pool by role; firing takes the member whose loss
## closes the fewest stations.

const CHECKIN := StaffMember.Role.CHECKIN
const SECURITY := StaffMember.Role.SECURITY

var _w: PassengerTestWorld


func before() -> void:
	PassengerTestWorld.tracker = self


func after() -> void:
	PassengerTestWorld.tracker = null


func before_test() -> void:
	_w = PassengerTestWorld.reference_world()
	_w.auto_staff = false


func after_test() -> void:
	_w.free_all()
	_w = null


func test_a_new_staff_pool_is_empty() -> void:
	assert_int(_w.staff.count(CHECKIN)).is_equal(0)
	assert_int(_w.staff.count(SECURITY)).is_equal(0)
	assert_array(_w.staff.member_ids()).is_empty()


func test_hire_adds_an_idle_member_of_its_role_to_the_pool() -> void:
	var changed := [0]
	_w.staff.staff_changed.connect(func() -> void: changed[0] += 1)
	var id := _w.staff.hire(CHECKIN)
	assert_int(id).is_greater(0)
	assert_int(_w.staff.count(CHECKIN)).is_equal(1)
	assert_int(_w.staff.count(SECURITY)).is_equal(0)
	assert_int(_w.staff.on_duty_count(CHECKIN)).is_equal(0)
	var m := _w.staff.get_member(id)
	assert_int(m.role).is_equal(CHECKIN)
	assert_int(m.state).is_equal(StaffMember.State.IDLE)
	assert_int(m.station).is_equal(0)
	assert_bool(m.in_pool()).is_true()
	assert_int(changed[0]).is_equal(1)
	var second := _w.staff.hire(SECURITY)
	assert_int(second).is_greater(id)
	assert_int(_w.staff.count(SECURITY)).is_equal(1)
	assert_array(_w.staff.member_ids()).is_equal([id, second])


func test_fire_takes_an_idle_member_then_a_walking_one_then_one_on_duty() -> void:
	var first := _w.staff.hire(CHECKIN)
	var second := _w.staff.hire(CHECKIN)
	var third := _w.staff.hire(CHECKIN)
	# Two desks: the first two hires walk to one each, the third stays idle.
	_w.step()
	assert_int(_w.staff.get_member(third).state).is_equal(StaffMember.State.IDLE)
	assert_bool(_w.staff.fire(CHECKIN)).is_true()
	assert_array(_w.staff.member_ids()).is_equal([first, second])
	while _w.staff.on_duty_count(CHECKIN) == 0:
		_w.step()
	var walking := second
	if _w.staff.get_member(first).state == StaffMember.State.TO_STATION:
		walking = first
	var on_duty := first + second - walking
	assert_int(_w.staff.get_member(walking).state).is_equal(StaffMember.State.TO_STATION)
	assert_bool(_w.staff.fire(CHECKIN)).is_true()
	# The walking one walks out: still drawn and saved, no longer staff.
	assert_int(_w.staff.get_member(walking).state).is_equal(StaffMember.State.WALKING_OUT)
	assert_int(_w.staff.count(CHECKIN)).is_equal(1)
	var station := _w.staff.get_member(on_duty).station
	assert_bool(_w.staff.is_staffed(station)).is_true()
	assert_bool(_w.staff.fire(CHECKIN)).is_true()
	assert_bool(_w.staff.is_staffed(station)).is_false()
	assert_int(_w.staff.staff_at(station)).is_equal(0)
	assert_int(_w.staff.count(CHECKIN)).is_equal(0)


func test_fire_with_nobody_of_the_role_changes_nothing() -> void:
	_w.staff.hire(SECURITY)
	assert_bool(_w.staff.fire(CHECKIN)).is_false()
	assert_int(_w.staff.count(SECURITY)).is_equal(1)


func test_fire_member_fires_exact_member_and_refuses_invalid_or_leaving_ids() -> void:
	assert_bool(_w.staff.fire_member(0)).is_false()
	assert_bool(_w.staff.fire_member(999)).is_false()

	var first := _w.staff.hire(CHECKIN)
	var second := _w.staff.hire(CHECKIN)
	var third := _w.staff.hire(CHECKIN)
	_w.step()

	# Fire the specific middle member (`second`) while leaving `first` and `third` hired.
	var changed := [0]
	_w.staff.staff_changed.connect(func() -> void: changed[0] += 1)
	assert_bool(_w.staff.fire_member(second)).is_true()
	assert_int(changed[0]).is_equal(1)
	assert_int(_w.staff.count(CHECKIN)).is_equal(2)
	assert_int(_w.staff.get_member(second).state).is_equal(StaffMember.State.WALKING_OUT)
	assert_object(_w.staff.get_member(first)).is_not_null()
	assert_object(_w.staff.get_member(third)).is_not_null()

	# Refuses a second fire on a WALKING_OUT member.
	assert_bool(_w.staff.fire_member(second)).is_false()
	assert_int(changed[0]).is_equal(1)

	# Fire an idle pool member (`third`): removed immediately.
	assert_bool(_w.staff.fire_member(third)).is_true()
	assert_object(_w.staff.get_member(third)).is_null()
	assert_int(_w.staff.count(CHECKIN)).is_equal(1)


func test_fire_member_mid_service_sets_leaving_and_releases_after_service() -> void:
	var ci := _w.staff.hire(CHECKIN)
	_w.staff.hire(SECURITY)
	while _w.staff.on_duty_count(CHECKIN) == 0 and _w.clock.tick < 600:
		_w.step()
	var p := _w.passenger(_w.sim.spawn_now(PassengerTestWorld.FLIGHT))
	while p.stage != Passenger.Stage.CHECKIN and _w.clock.tick < 1200:
		_w.step()
	assert_int(p.stage).is_equal(Passenger.Stage.CHECKIN)

	assert_bool(_w.staff.fire_member(ci)).is_true()
	var m := _w.staff.get_member(ci)
	assert_bool(m.leaving).is_true()
	assert_int(m.state).is_equal(StaffMember.State.ON_DUTY)
	# Refuses firing an already-leaving member.
	assert_bool(_w.staff.fire_member(ci)).is_false()

	while _w.staff.count(CHECKIN) > 0 and _w.clock.tick < 1400:
		_w.step()
	assert_int(_w.staff.count(CHECKIN)).is_equal(0)


func test_fire_member_releases_cleaner_mess_claim_immediately() -> void:
	var clean_world := MessTestKit.open_world()
	var c1 := clean_world.staff.hire(StaffMember.Role.CLEANER)
	var c2 := clean_world.staff.hire(StaffMember.Role.CLEANER)
	var mess_id := clean_world.sim.messes.add(MessSim.Kind.LITTER, Vector2i(10, 10))
	clean_world.step()
	var m1 := clean_world.staff.get_member(c1)
	var m2 := clean_world.staff.get_member(c2)
	var holder := c1 if m1.job == mess_id else c2
	var other := c2 if holder == c1 else c1
	assert_int(clean_world.staff.get_member(holder).job).is_equal(mess_id)
	assert_int(int(clean_world.sim.messes.get_mess(mess_id)["claimed_by"])).is_equal(holder)

	assert_bool(clean_world.staff.fire_member(holder)).is_true()
	assert_int(int(clean_world.sim.messes.get_mess(mess_id)["claimed_by"])).is_equal(0)
	assert_int(clean_world.staff.get_member(holder).job).is_equal(0)
	assert_int(clean_world.staff.get_member(holder).state).is_equal(StaffMember.State.WALKING_OUT)
	assert_int(clean_world.staff.count(StaffMember.Role.CLEANER)).is_equal(1)
	assert_object(clean_world.staff.get_member(other)).is_not_null()
	clean_world.free_all()

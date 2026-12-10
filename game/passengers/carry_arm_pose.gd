class_name CarryArmPose
extends RefCounted
## Poses the CarryArms of a drawn passenger for the bags it holds, and aims the
## hands of the hand-led moves (CarryOnProps.draw() calls lead_arms() and
## pose_arms()). Split out of carry_on_props.gd (board 79212dcd).

enum Arm { FREE, HAND, PULL, STRAP }
## In front, how far from the centre line each hand holds: the hand with one
## bag, each hand with two, and the free hand (measured with the Toon walk and
## run: no body contact, the bags within 0.32 m of the centre line).
const FRONT_ONE_BAG_M := 0.10
const FRONT_TWO_BAGS_M := 0.17
const FRONT_FREE_HAND_M := 0.33
## How much further forward the holding upper arm reaches half way through a
## turn between the side and the front carry (pose_arms).
const TURN_REACH_DEGREES := 28.0
## The strap hand: relaxed downward beside the hip just inside the tote (so the
## forearm hangs naturally clear of the bag instead of bent up across the chest).
const STRAP_HAND_M := 0.165
const STRAP_HAND_UP_DEGREES := -52.0
const STRAP_UPPER_DEGREES := -4.0
## The pulling arm: turned out a little, less swing, leaning back.
const PULL_OUT_DEGREES := 12.0
const PULL_SWING_KEPT := 0.2
const PULL_LEAN_DEGREES := 12.0
## Standing at a lane's unpack cell (UNPACK), an arm's kept swing eases to none
## over this many ticks of the phase, so a bag in the hand hangs at the side.
## A runner stands there in a frozen run stride (decision 78bb710d keeps first-
## pass late passengers running), and half its forward swing held a lifted
## roller 0.55 m ahead, into the arch's right post 0.7 m on, and started its
## put-in there, through the left post (crossing probe --lane --sweep=29, seed
## 1106001, board c2bb3bc0).
const UNPACK_HANG_TICKS := 1.5
## The pulling upper arm's twist (CarryArm.twist_degrees, from its rest, the
## same on both arms, mirrored), per skeleton: the male bodies, then the
## female. Each keeps the right hand's mean grip where the clip's own twist
## put it (within 0.5 cm in height and out from the thigh, walking), and the
## left hand is its mirror (board ed73cfb1, spike/pull_grip_asym_probe.gd).
## Walking only (walk_share()): standing idle the clip's own twist is already
## near a mirror (0.0 and 0.8 cm), and running is left as it was.
const PULL_TWIST_DEGREES: Array[float] = [40.0, 20.0]
## How far a hand holding a backpack by its grab loop bends its Fingers on
## from their rest toward the palm (CarryArm.loop_curl_degrees), per skeleton:
## the male bodies, then the female. With only the Fingertips bent the hand
## read as flat and open with kinked tips (booth passenger 11, female_12, seed
## 1106001); bent at the knuckles too it closes round the loop like a grip
## (user-ruled 2026-11-17, "Curl the whole finger", board 4e5a26f0).
const LOOP_CURL_DEGREES: Array[float] = [80.0, 80.0]
## How far the same hand bends its Fingertips on from their rest
## (CarryArm.loop_hook_degrees), per skeleton, on top of the Fingers bend: the
## tips turned back toward the palm. Swept over a real pack hung from the
## curled grip (windowed, skinned; curl 0 to 80, hook 60 to 120): at curl 80
## and hook 80 no point of either hand of either skeleton is in the pack
## outside the region the clip check leaves to the holding hand, except the
## same 2 points of the male left knuckles that every curl, 0 included, has;
## the fingers' lowest point is 0.205 to 0.249 in the pack's frame (the loop
## block's floor is 0.205), and the tips' ends come back nearer the wrist than
## the knuckles are (7.6 to 7.8 cm against 10.4 and 12.0). With the Fingers
## at rest (the hook 120 and 110 before), the male right tips had 5 points in
## the pack and the hand read as open.
const LOOP_HOOK_DEGREES: Array[float] = [80.0, 80.0]
## The same hand's Thumb_Tip bend (CarryArm.loop_thumb_degrees), per skeleton:
## at its rest the male right thumb's tip reached into the pack (the same
## sweep); bent this far it stays out.
const LOOP_THUMB_DEGREES: Array[float] = [-90.0, -90.0]
## The same hand's Thumb bend (CarryArm.loop_fold_degrees), per skeleton: the
## whole thumb folded in toward the curled fingers, so it lies against the fist
## instead of standing out from it (board 4e5a26f0). Swept -60 to 60 on the
## loop_hand spike, the thumb tip's distance to the nearest finger point falls
## from 3.3 to 3.4 cm unbent to 1.6 cm (male, -60) and 1.1 cm (female, -40).
const LOOP_FOLD_DEGREES: Array[float] = [-60.0, -40.0]

## Maximum vertical height above the passenger's feet (body.global_position.y)
## for a non-stall hard case hand-carry reach or check-in suitcase handoff so
## arms stay at waist/counter height and never lift bags overhead.
const MAX_CASE_CARRY_HEIGHT_M := 1.12
const MAX_CHECKED_HANDOFF_HEIGHT_M := 1.10


## Aims each hand of `body` at its target for the hand-led moves of its bags
## now (CarryLeadArms.apply()).
static func lead_arms(props: CarryOnProps, held: Dictionary, body: Node3D, now: float) -> void:
	var max_case_y := body.global_position.y + MAX_CASE_CARRY_HEIGHT_M
	var in_stall := bool(held.get("in_stall", false))
	var plans := []
	for bag: Dictionary in held["bags"]:
		if CarryPlace.leading(bag, now) and bag.has("lead"):
			var plan: Dictionary = bag["lead"]
			if (
				not in_stall
				and int(bag.get("kind", -1)) == SecurityLooks.Kind.CASE
				and CarryLead.end_of(bag["home"], bag["carry"]) == CarryLead.End.HELD
			):
				var targets: Array = (plan["targets"] as Array).duplicate()
				var clamped := false
				for side in 2:
					var pt := targets[side] as Vector3
					if pt.y > max_case_y:
						targets[side] = Vector3(pt.x, max_case_y, pt.z)
						clamped = true
				if clamped:
					plan = plan.duplicate()
					plan["targets"] = targets
			plans.append(plan)
	var checked_hand: int = held.get("checked_hand", -1)
	var checked_reach: float = held.get("checked_reach", 0.0)
	if checked_hand >= 0 and checked_reach > 0.0:
		var weights := [0.0, 0.0]
		var targets := [Vector3.ZERO, Vector3.ZERO]
		weights[checked_hand] = checked_reach
		var chk_target: Vector3 = held.get("checked_target", Vector3.ZERO)
		var max_chk_y := body.global_position.y + MAX_CHECKED_HANDOFF_HEIGHT_M
		if chk_target.y > max_chk_y:
			chk_target.y = max_chk_y
		targets[checked_hand] = chk_target
		(
			plans
			. append(
				{
					"weights": weights,
					"targets": targets,
					"keeps": [0.5, 0.5],
					"drops": [CarryStoop.HIPS_ALL, CarryStoop.HIPS_ALL],
				}
			)
		)
	CarryLeadArms.apply(held, plans, props._rig(body))


## Poses each arm of `body` for the bags it holds now (CarryArm): a hand with
## a hard case, a hand pulling a roller, a hand on a shoulder strap (as the bag
## comes onto the shoulder), or free; a free hand and a hard case's hand follow
## the front-carry turn while a hard case is carried.
static func pose_arms(props: CarryOnProps, held: Dictionary, body: Node3D, now: float) -> void:
	var modes := [Arm.FREE, Arm.FREE]
	var strap := [0.0, 0.0]
	var shoulder_holds := [false, false]
	var shoulder_opp_clear := [0.0, 0.0]
	var cases := 0
	# Hard cases the free hand comes to the front beside (a roller held by its
	# bar lies across the front to the free side, so that hand stays down).
	var beside := 0
	var homes: Array = held["homes"]
	for i in homes.size():
		var bag: Dictionary = held["bags"][i]
		var k := CarryPlace.progress_of(bag, now)
		var hand: int = held["hands"][i]
		if leaving_hand(bag, homes[i], hand, k):
			modes[hand] = Arm.HAND
		match bag["carry"]:
			SecurityLooks.Carry.HAND:
				if homes[i] == SecurityLooks.Home.HAND:
					modes[hand] = Arm.HAND
					cases += 1
					beside += 0 if bag.get("by_bar", false) else 1
			SecurityLooks.Carry.PULL:
				if homes[i] == SecurityLooks.Home.HAND:
					modes[hand] = Arm.PULL
			SecurityLooks.Carry.SHOULDER:
				var side := SecurityLooks.worn_side(i)
				var on := strap_weight(bag, homes[i], k, now)
				if homes[i] == SecurityLooks.Home.HAND and CarryPlace.leading(bag, now):
					shoulder_holds[side] = k >= 0.38 and on <= 0.0
					if int(bag.get("was", -1)) / 4 == SecurityLooks.Home.TRAY:
						var s_opp := smoothstep(0.32, 0.40, k) * (1.0 - smoothstep(0.56, 0.70, k))
						shoulder_opp_clear[1 - side] = maxf(shoulder_opp_clear[1 - side], s_opp)
				if on > 0.0:
					modes[side] = Arm.STRAP
					strap[side] = on
	var checked_hand: int = held.get("checked_hand", -1)
	var checked_is_roller: bool = checked_hand >= 0 and bool(held.get("checked_is_roller", false))
	var checked_holds: bool = checked_hand >= 0 and bool(held.get("checked_holds", false))
	var checked_u: float = float(held.get("checked_u", 0.0))
	var checked_curl: float = float(held.get("checked_curl", 1.0)) if checked_holds else 0.0
	var checked_pulling := checked_is_roller and checked_u <= 0.0
	if checked_pulling:
		modes[checked_hand] = Arm.PULL
	elif checked_holds:
		modes[checked_hand] = Arm.HAND
		if not checked_is_roller:
			cases += 1
			beside += 1
	# The arms keep what was set until it changes (most frames nothing does).
	var pull_tuck := [0.0, 0.0]
	for i in homes.size():
		if homes[i] != SecurityLooks.Home.HAND:
			continue
		var bag: Dictionary = held["bags"][i]
		var side: int = held["hands"][i]
		if bag.get("carry") == SecurityLooks.Carry.PULL:
			pull_tuck[side] = maxf(pull_tuck[side], RollerPull.tuck_weight(bag, now))
		elif bag.get("swap", false) and bag.get("swap_tuck", 0.0) > 0.0:
			pull_tuck[side] = maxf(pull_tuck[side], float(bag["swap_tuck"]))
	if checked_pulling:
		var cbag: Dictionary = held.get("checked_bag", {})
		if not cbag.is_empty():
			pull_tuck[checked_hand] = maxf(
				pull_tuck[checked_hand], RollerPull.tuck_weight(cbag, now)
			)
	var tuck: float = held.get("tuck_weight", 0.0)
	var tucked: bool = held.get("tuck", false)
	var body_check: bool = bool(held.get("body_check", false))
	var free_tuck: float = 0.0 if body_check else tuck
	var free_beside: int = 0 if body_check else beside
	var reach_on: Array = held.get("reach_on", [false, false])
	var swaps := CarrySwap.arm_shares(held, now)
	var outs := StallCarry.hand_out_degrees(held, now)
	var walk := walk_share(held, body)
	var still := unpack_still(held, now)
	var umbrella_arm := int(body.get_meta(&"umbrella_arm", -1))
	var umbrella_lift := snappedf(float(body.get_meta(&"umbrella_lift", 0.0)), 0.001)
	var key := [
		modes,
		strap,
		shoulder_holds,
		shoulder_opp_clear,
		cases,
		beside,
		checked_hand,
		checked_is_roller,
		checked_pulling,
		checked_holds,
		snappedf(checked_curl, 0.02),
		held["weight"],
		tuck,
		tucked,
		body_check,
		pull_tuck,
		reach_on,
		swaps,
		outs,
		walk,
		still,
		umbrella_arm,
		umbrella_lift,
	]
	if held.get("arm_key", []) == key and held.get("arm_body") == body:
		return
	held["arm_key"] = key
	held["arm_body"] = body
	var arms: Array = props._rig(body)["arms"]
	for side in arms.size():
		var arm := arms[side] as CarryArm
		var pulling: bool = modes[side] == Arm.PULL
		var has_umbrella: bool = (
			modes[side] == Arm.FREE and not bool(reach_on[side]) and umbrella_arm == side
		)
		arm.umbrella = has_umbrella
		arm.umbrella_lift_m = umbrella_lift if has_umbrella else 0.0
		arm.holds = modes[side] == Arm.HAND or pulling or shoulder_holds[side] or has_umbrella
		var default_curl := (
			1.0
			if modes[side] == Arm.HAND or pulling or shoulder_holds[side] or has_umbrella
			else 0.0
		)
		arm.grip_curl = checked_curl if side == checked_hand and checked_holds else default_curl
		arm.active = (
			modes[side] != Arm.FREE
			or (cases > 0 and not body_check)
			or free_tuck > 0.0
			or reach_on[side]
			or shoulder_opp_clear[side] > 0.0
			or has_umbrella
		)
		var pull_out := lerpf(PULL_OUT_DEGREES, 2.0, pull_tuck[side])
		arm.angle_degrees = pull_out if pulling else outs[side]
		arm.swing_kept = PULL_SWING_KEPT if pulling else 0.5 * (1.0 - still)
		arm.lean_back_degrees = PULL_LEAN_DEGREES if pulling else 0.0
		arm.front_upper_degrees = STRAP_UPPER_DEGREES if modes[side] == Arm.STRAP else 20.0
		arm.front_up_degrees = STRAP_HAND_UP_DEGREES if modes[side] == Arm.STRAP else -10.0
		match modes[side]:
			Arm.STRAP:
				var strap_w: float = strap[side]
				var u := clampf(strap_w, 0.0, 1.0)
				var arc := 0.0 if u <= 0.0 or u >= 1.0 else pow(sin(PI * u), 0.7)
				arm.front_upper_degrees = STRAP_UPPER_DEGREES + 28.0 * arc
				arm.front_up_degrees = STRAP_HAND_UP_DEGREES + 64.0 * arc
				arm.front_half_width = lerpf(STRAP_HAND_M, 0.145, free_tuck)
				arm.front_weight = smoothstep(0.0, 0.35, u)
			Arm.PULL:
				arm.front_weight = 0.0
			Arm.HAND:
				arm.front_half_width = FRONT_ONE_BAG_M if cases < 2 else FRONT_TWO_BAGS_M
				arm.front_weight = held["weight"]
				arm.front_up_degrees = -20.0
				# Turning between the side and the front, the upper arm reaches
				# further forward (most at half way, none at either end), so the
				# turning bag passes ahead of the thighs.
				var w: float = held["weight"]
				arm.front_upper_degrees = 12.0 + TURN_REACH_DEGREES * 4.0 * w * (1.0 - w)
			_:
				# Beside a front-carried case, tucked in through a booth, or held
				# clear at the hip while a tray shoulder bag sweeps across the front.
				var opp_w: float = shoulder_opp_clear[side]
				if free_beside > 0:
					arm.front_upper_degrees = -6.0
					arm.front_up_degrees = -52.0
				if free_beside == 0 and not tucked and opp_w > 0.0:
					var base_w := free_tuck * (1.0 - opp_w)
					var total_w := base_w + opp_w
					var share := opp_w / total_w
					arm.front_upper_degrees = lerpf(20.0, -56.0, share)
					arm.front_up_degrees = lerpf(-10.0, -126.0, share)
					arm.front_half_width = lerpf(
						BoothCarry.free_hand_width(false, free_tuck), 0.36, share
					)
					arm.front_weight = total_w
				else:
					arm.front_half_width = BoothCarry.free_hand_width(free_beside > 0, free_tuck)
					arm.front_weight = (
						0.0
						if has_umbrella
						else maxf(held["weight"] if free_beside > 0 else 0.0, free_tuck)
					)
		CarrySwap.pose_arm(arm, swaps[side], held["weight"], outs[side], pull_out)
		# The set twist with the pull while walking, eased in and out with a
		# swap's share and with the walk clip's crossfade.
		var share: float = swaps[side]
		arm.rest_twist_weight = walk * (share if share >= 0.0 else (1.0 if pulling else 0.0))
		arm.twist_degrees = pull_twist_degrees(body)


## The ticks of lane UNPACK work `p` has done (SecurityRuntime.work_for() less
## its work left), or -1 when it is not at UNPACK. Set on each sync from the sim.
static func unpack_done(p: Passenger) -> int:
	if p.stage != Passenger.Stage.SECURITY or p.security_phase != SecurityRuntime.Phase.UNPACK:
		return -1
	return SecurityRuntime.work_for(SecurityRuntime.Phase.UNPACK, p) - p.security_work


## How far (0 to 1) the worn shoulder-strap chest pose (Arm.STRAP) is on for
## shoulder bag `bag` (home now `home`, `k` through its move, at sim time
## `now`): in a hand-led pickup (CarryPlace.leading()) the reaching arm stays
## free while CarryLead reaches and carries the bag onto the shoulder
## (span().y), then eases onto the strap as the reach lets go; in a hand-led
## put-down it eases off over the reach (span().x) before the bag leaves the
## shoulder.
static func strap_weight(bag: Dictionary, home: int, k: float, now: float) -> float:
	var was_hand: bool = int(bag.get("was", -1)) / 4 == SecurityLooks.Home.HAND
	if CarryPlace.leading(bag, now):
		var to_end := CarryLead.End.WORN if home == SecurityLooks.Home.HAND else CarryLead.End.REST
		var s := CarryLead.span(
			CarryLead.start_of(bag)[0], to_end, CarryLead.REACH_SHARE, CarryLead.reach_of(bag)
		)
		if home == SecurityLooks.Home.HAND:
			return smoothstep(s.y, 1.0, k)
		if was_hand:
			return 0.0 if s.x <= 0.0 else 1.0 - smoothstep(0.0, s.x, k)
		return 0.0
	if home == SecurityLooks.Home.HAND:
		return clampf(k / 0.6, 0.0, 1.0)
	if was_hand:
		return 1.0 - clampf((k - 0.4) / 0.6, 0.0, 1.0)
	return 0.0


## Whether bag record `bag` (home now `home`, in hand `hand`, `k` through its
## move) is set down from a hand carry and that hand keeps its HAND carry pose:
## until the move's plan (CarryLead.plan(), "lead") weighs the hand fully on
## its target, as CarryLead.phase() eases it in "from the carry pose". With no
## pose the arm took the walk or run clip's, and a runner's roller put into a
## lane tray jumped to its chest at the arch's left post (crossing probe --lane
## --sweep=29, seed 1106001, board c2bb3bc0). From the plan, never the hand drawn.
static func leaving_hand(bag: Dictionary, home: int, hand: int, k: float) -> bool:
	if home == SecurityLooks.Home.HAND or k >= 1.0 or not bag.has("lead"):
		return false
	if int(bag.get("was", -1)) / 4 != SecurityLooks.Home.HAND:
		return false
	if bag.get("carry_from", -1) != SecurityLooks.Carry.HAND:
		return false
	var plan: Dictionary = bag["lead"]
	return plan["holder"] == hand and float(plan["weights"][hand]) < 1.0


## How far (0 to 1) the arms' kept swing has gone at sim time `now` for a
## passenger standing at UNPACK (held "unpack_done", the share of the tick since
## added): none at its start, all UNPACK_HANG_TICKS on; 0 off UNPACK. From the
## sim alone, never from the pose drawn.
static func unpack_still(held: Dictionary, now: float) -> float:
	var done: int = held.get("unpack_done", -1)
	if done < 0:
		return 0.0
	return smoothstep(0.0, 1.0, (done + now - floorf(now)) / UNPACK_HANG_TICKS)


## How much of `body`'s drawn pose is the walk clip, 0 to 1: 1 walking, 0 in
## any other clip, and in between through a crossfade (ClipCrossfade) to or
## from the walk, as its weight eases. A blend starts from the share drawn
## last ("walk_from", taken when the clip changes, "walk_clip"): a blend cut
## short by another change starts from the pose drawn last
## (ClipCrossfade.begin()), not from the clip before the first blend (taken
## from that clip, the twist went from half on to off in one frame,
## test_pull_twist_walk_share).
static func walk_share(held: Dictionary, body: Node3D) -> float:
	var clip: String = body.get_meta(&"clip", "")
	var walking := 1.0 if clip == "walk" else 0.0
	var fade := (
		(body.get_meta(&"crossfade") as ClipCrossfade) if body.has_meta(&"crossfade") else null
	)
	var share := walking
	if fade != null and fade.blending():
		if held.get("walk_clip", clip) != clip:
			held["walk_from"] = held.get("walk_share", walking)
		var was: float = held.get("walk_from", walking)
		share = lerpf(was, walking, smoothstep(0.0, 1.0, fade.weight))
	held["walk_clip"] = clip
	held["walk_share"] = share
	return share


## The pulling upper arm's twist for passenger body `body` (PULL_TWIST_DEGREES
## by the skeleton its body uses, PassengerLooks.PER_VARIANT; a node with no
## body takes the male's).
static func pull_twist_degrees(body: Node3D) -> float:
	return PULL_TWIST_DEGREES[_skeleton_of(body)]


## The loop hand's Fingers bend for passenger body `body`
## (LOOP_CURL_DEGREES by its skeleton).
static func loop_curl_degrees(body: Node3D) -> float:
	return LOOP_CURL_DEGREES[_skeleton_of(body)]


## The loop hand's Fingertips bend for passenger body `body`
## (LOOP_HOOK_DEGREES by its skeleton, as pull_twist_degrees()).
static func loop_hook_degrees(body: Node3D) -> float:
	return LOOP_HOOK_DEGREES[_skeleton_of(body)]


## The loop hand's Thumb_Tip bend for passenger body `body`
## (LOOP_THUMB_DEGREES by its skeleton).
static func loop_thumb_degrees(body: Node3D) -> float:
	return LOOP_THUMB_DEGREES[_skeleton_of(body)]


## The loop hand's Thumb bend for passenger body `body`
## (LOOP_FOLD_DEGREES by its skeleton).
static func loop_fold_degrees(body: Node3D) -> float:
	return LOOP_FOLD_DEGREES[_skeleton_of(body)]


## Which skeleton `body` uses: 0 the male, 1 the female.
static func _skeleton_of(body: Node3D) -> int:
	return 1 if int(body.get_meta(&"body", 0)) >= PassengerLooks.PER_VARIANT else 0


## Turns off both CarryArms of a character with no bags (or released), with
## no reach, and its CarryStoop with no target.
static func arms_off(props: CarryOnProps, body: Node3D) -> void:
	if not body.has_meta(&"carry_rig"):
		return
	var rig := props._rig(body)
	for arm: CarryArm in rig["arms"]:
		arm.active = false
		arm.holds = false
		arm.umbrella = false
		arm.umbrella_lift_m = 0.0
		arm.front_weight = 0.0
		arm.rest_twist_weight = 0.0
		arm.reach_weight = 0.0
	var stoop: CarryStoop = rig["stoop"]
	for list: Array in [stoop.targets, stoop.sides, stoop.weights, stoop.keeps, stoop.drops]:
		list.clear()


## Widens a 0.55x two-bag shoulder tote's strap arch smoothly as CarryPlace
## eases clear -> 0.0 onto the shoulder before k = 1.0 so Arm.L clears it.
static func fit_pickup_strap(
	props: CarryOnProps, bag: Dictionary, node: Node3D, scale_by: float, now: float
) -> void:
	if (
		scale_by >= 0.999
		or not CarryPlace.leading(bag, now)
		or int(bag.get("was", -1)) / 4 == SecurityLooks.Home.HAND
	):
		return
	var share := smoothstep(0.82, 0.98, CarryPlace.progress_of(bag, now))
	if share > 0.0:
		var len_now := props._reach_of(node, SecurityLooks.Kind.SHOULDER)
		props._set_reach(node, SecurityLooks.Kind.SHOULDER, len_now, scale_by, 0.0, share)

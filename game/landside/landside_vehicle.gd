class_name LandsideVehicle
extends RefCounted
## A car or taxi on the landside (LandsideSim), as plain data: which lane it
## is on and how far along it in whole mm, or which berth or parking slot it
## stands in.

enum Kind { TAXI, CAR, BUS }
## DROP: let the passengers out at the curb. PARK: park in a car park; a car
## that finds no free space turns into DROP before the turn. PICKUP: taxi,
## family car, or airport bus arriving empty to pick up waiting arriving
## passengers at the curb.
enum Intent { DROP, PARK, PICKUP }
## DRIVE and QUEUE are on road_in or a lot's access lane (QUEUE when it
## could not move a full step); DWELL is in a curb berth; PARKED in a slot;
## LEAVE on road_out or a lot's exit lane.
enum Stage { DRIVE, QUEUE, DWELL, LEAVE, PARKED }
enum Lane { ROAD_IN, ACCESS, ROAD_OUT, LOT_EXIT, BERTH, SLOT, BUS_STOP }

const MAX_PARTY := {Kind.TAXI: 2, Kind.CAR: 4, Kind.BUS: 12}

var id := 0
var kind := Kind.CAR
var intent := Intent.DROP
## The bookings still aboard, in booking id order.
var bookings: Array[int] = []
var lane := Lane.ROAD_IN
## Along the lane, in mm. Below 0 on road_in: waiting off the map to enter.
var pos_mm := 0
var stage := Stage.DRIVE
## The berth (BERTH) or the reserved or held slot (ACCESS, SLOT) index, else -1.
var stop := -1
## The lot spot (ACCESS, SLOT, LOT_EXIT) index, else -1.
var lot := -1
## The tick the stage last changed; in DWELL the tick its passengers got out.
var stage_tick := 0
## PARKED: the absolute tick the car leaves; else 0.
var leave_tick := 0
## Ticks until the next of `bookings` may step out: a party gets out one
## passenger at a time (LandsideSim.RELEASE_GAP_TICKS apart). 0 when the next
## may get out at once, and always 0 with nobody aboard.
var release_wait := 0
## Arriving passenger ids claiming this parked car (walking to it), or empty.
var claimants: Array[int] = []
## True once a claimant boarded this parked car and it is ready to pull out.
var pickup_ready := false
## Count of arriving passengers that boarded this PICKUP vehicle.
var pickup_boarded := 0
## True when a Kind.BUS targets the dedicated Starter Bus Stop (Lane.BUS_STOP).
var to_bus_stop := false

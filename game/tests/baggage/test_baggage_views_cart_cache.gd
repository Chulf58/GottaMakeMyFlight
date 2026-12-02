class_name TestBaggageViewsCartCache
extends GdUnitTestSuite

var _world: BagTestWorld
var _views: BaggageViews
var _desk := 0


func before_test() -> void:
	_world = BagTestWorld.make(self, 600)
	_desk = _world.line()
	_views = auto_free(BaggageViews.new())
	_views.clock = _world.clock
	_views.sim = _world.sim
	add_child(_views)


func test_parked_cart_cache_invalidates_on_place_and_remove_edits() -> void:
	var mode := auto_free(BuildMode.new()) as BuildMode
	mode.starter_shell = false
	add_child(mode)
	mode.set_process(false)
	var build_view := mode.get_node("BuildView") as BuildView
	_world.sim.build_mode = mode
	build_view.refresh(_world.grid)
	_views.draw()
	assert_int(_views._parked_cart_ids.size()).is_equal(0)

	var place_one := _world.grid.apply(BuildEdit.place_object(&"baggage_cart", Vector2i(11, 7), 0))
	assert_bool(place_one.ok).is_true()
	var cart_one_id := _world.grid.object_at(Vector2i(11, 7))
	build_view.refresh(_world.grid)
	_views.draw()
	assert_int(_views._parked_cart_ids.size()).is_equal(1)
	var node_one := build_view.object_node(cart_one_id)
	assert_bool(node_one.visible).is_true()

	var bag := _world.sim.check_in(1, BagTestWorld.FLIGHT, _desk)
	_world.run_to(bag.cutoff_tick)
	_views.draw()
	assert_bool(node_one.visible).is_false()

	var rem_one := _world.grid.apply(BuildEdit.remove_object(cart_one_id))
	assert_bool(rem_one.ok).is_true()
	build_view.refresh(_world.grid)
	_views.draw()
	assert_int(_views._parked_cart_ids.size()).is_equal(0)

	var place_two := _world.grid.apply(BuildEdit.place_object(&"baggage_cart", Vector2i(11, 8), 0))
	assert_bool(place_two.ok).is_true()
	var cart_two_id := _world.grid.object_at(Vector2i(11, 8))
	build_view.refresh(_world.grid)
	_views.draw()
	assert_array(_views._parked_cart_ids).is_equal([cart_two_id])
	var node_two := build_view.object_node(cart_two_id)
	var bags_two := node_two.find_child(BaggageViews.CART_BAGS_NODE, true, false) as Node3D
	assert_bool(node_two.visible).is_true()
	assert_bool(bags_two.visible).is_false()

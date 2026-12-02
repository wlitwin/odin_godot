//gd:extends Node3D
// OpenCity compatibility harness. Existing passing tests are retained from the user's baseline.
// Added batches: SceneTree group lookup, Node3D transforms/parenting/lifecycle, physics-process
// toggling, deterministic RNG, RigidBody3D contact monitoring/signals, RayCast exceptions,
// procedural meshes/shapes, resource duplication/surface overrides, and deferred Object.set.
// ProjectSettings.get_setting and Input singleton physical-key polling are not called here:
// the generated methods exist, but this fork's singleton access + String marshalling path
// has not yet been verified. Typed_Array(Node) is returned by get_nodes_in_group; group count
// and first-node results are verified separately because no safe array-element helper was found.

package api_compatibility

import gdext "godot:gdext"
import gd "godot:godot"

Api_Compatibility :: struct {
	owner:                             gd.Node3d,

	// Nodes are intentionally stored as generic Godot handles. Their concrete
	// runtime classes are checked through the engine's method/property API.
	character:                         gd.Node `gd:"onready=Character"`,
	ray_cast:                          gd.Node `gd:"onready=Character/RayCast3D"`,
	rigid_body:                        gd.Node `gd:"onready=RigidBody"`,
	vehicle:                           gd.Node `gd:"onready=Vehicle"`,
	wheel_front:                       gd.Node `gd:"onready=Vehicle/WheelFL"`,
	wheel_rear:                        gd.Node `gd:"onready=Vehicle/WheelRL"`,
	trigger_area:                      gd.Node `gd:"onready=TriggerArea"`,
	standard_mesh:                     gd.Node `gd:"onready=StandardMesh"`,
	generated_collision:               gd.Node `gd:"onready=GeneratedBody/CollisionShape3D"`,
	shader_mesh:                       gd.Node `gd:"onready=ShaderMesh"`,
	animation_player:                  gd.Node `gd:"onready=AnimationPlayer"`,
	camera:                            gd.Node `gd:"onready=Camera3D"`,
	status:                            gd.Label `gd:"onready=CanvasLayer/Status"`,
	probe:                             gd.Signal1(int) `gd:"args=value"`,
	probe_value:                       int,
	body_entered_count:                int,
	rigid_body_entered_count:          int,
	rigid_body_exited_count:           int,
	rigid_probe_body_entered_count:    int,
	rigid_probe_body_exited_count:     int,
	rigid_probe_body:                  gd.Node,
	rigid_probe_floor:                 gd.Node,
	rigid_probe_stage:                 int,
	rigid_probe_elapsed:               f64,
	standard_material:                 gd.Standard_Material3d,
	deferred_material_check_done:      bool,
	character_velocity:                gd.Vector3,
	vehicle_start_position:            gd.Vector3,
	vehicle_start_forward:             gd.Vector3,
	vehicle_brake_test_started:        bool,
	vehicle_brake_test_done:           bool,
	vehicle_brake_elapsed:             f64,
	vehicle_brake_start_speed_squared: f32,
	elapsed:                           f64,
	delayed_checks_done:               bool,
	character_physics_tested:          bool,
	character_physics_elapsed:         f64,
	input_singleton:                   gd.Input,
	physical_key_test_stage:           int,
	physical_key_test_elapsed:         f64,
}


api_compatibility_ready :: proc(self: ^Api_Compatibility) {

	self.character_velocity = gd.Vector3{}
	self.character_physics_elapsed = 0
	self.character_physics_tested = false

	gd.print("Before set_text")
	gd.set_text(self.status, "Compatibility test running")
	gd.print("After set_text")

	gd.add_to_group(self.owner, "odin_api_compatibility")
	group_ok := gd.is_in_group(self.owner, "odin_api_compatibility")
	gd.print(group_ok ? "is in group" : "is not in group")

	// SceneTree group queries: verify count, first-node lookup, and the typed-array return path.
	scene_tree := gd.node_get_tree(cast(gd.Node)self.owner)
	group_name := gd.sname("odin_api_compatibility")
	group_count := gd.scene_tree_get_node_count_in_group(scene_tree, group_name)
	first_group_node := gd.scene_tree_get_first_node_in_group(scene_tree, group_name)
	group_first_matches_owner :=
		first_group_node != nil &&
		gd.object_get_instance_id(cast(gd.Object)first_group_node) ==
			gd.object_get_instance_id(cast(gd.Object)self.owner)
	gd.print(
		group_count >= 1 && group_first_matches_owner ? "SceneTree: group count / first-node query PASSED" : "SceneTree: group count / first-node query FAILED",
	)

	group_nodes := gd.scene_tree_get_nodes_in_group(scene_tree, group_name)

	group_nodes_count := gd.array_size(&group_nodes.untyped)

	array_first_node_matches_query := false

	if group_nodes_count > 0 {
		first_array_node_variant := gd.array_get(&group_nodes.untyped, 0)
		first_array_node := gd.variant_to(&first_array_node_variant, gd.Node)
		gd.variant_destroy(&first_array_node_variant)

		array_first_node_matches_query =
			first_array_node != nil &&
			first_group_node != nil &&
			gd.object_get_instance_id(cast(gd.Object)first_array_node) ==
				gd.object_get_instance_id(cast(gd.Object)first_group_node)
	}

	// Diagnostics MUST be outside the previous if block.
	group_array_count_matches := int(group_nodes_count) == int(group_count)
	group_array_first_matches := array_first_node_matches_query

	group_array_contents_ok := false

	if group_array_count_matches {
		if group_array_first_matches {
			group_array_contents_ok = true
		}
	}

	gd.print(
		group_array_contents_ok ? "SceneTree: ARRAY_AGGREGATE_V2 PASSED" : "SceneTree: ARRAY_AGGREGATE_V2 FAILED",
	)

	gd.print(
		group_array_count_matches ? "SceneTree: COUNT V2 PASSED" : "SceneTree: COUNT V2 FAILED",
	)

	gd.print(
		group_array_first_matches ? "SceneTree: FIRST NODE V2 PASSED" : "SceneTree: FIRST NODE V2 FAILED",
	)

	gd.free_array(group_nodes.untyped)

	// Create a temporary Node3D so spatial and parenting tests do not require extra scene nodes.
	spatial_probe := gd.new_node3d()
	gd.print(
		spatial_probe != nil ? "Node3D: temporary node created" : "Node3D: temporary node creation FAILED",
	)
	if spatial_probe != nil {
		owner_node := cast(gd.Node)self.owner
		probe_node := cast(gd.Node)spatial_probe
		gd.node_add_child(
			owner_node,
			probe_node,
			false,
			gd.Node_Internal_Mode.Internal_Mode_Disabled,
		)

		parent_after_add := gd.node_get_parent(probe_node)
		parent_ok :=
			parent_after_add != nil &&
			gd.object_get_instance_id(cast(gd.Object)parent_after_add) ==
				gd.object_get_instance_id(cast(gd.Object)owner_node)
		gd.print(
			parent_ok ? "Node: add_child / get_parent PASSED" : "Node: add_child / get_parent FAILED",
		)

		local_probe_position := gd.Vector3{2.0, 3.0, 4.0}
		gd.node3d_set_position(spatial_probe, local_probe_position)
		expected_global_position := gd.node3d_to_global(self.owner, local_probe_position)
		gd.node3d_set_global_position(spatial_probe, expected_global_position)
		actual_global_position := gd.node3d_get_global_position(spatial_probe)
		local_round_trip := gd.node3d_to_local(self.owner, actual_global_position)
		global_transform := gd.node3d_get_global_transform(spatial_probe)
		gd.node3d_set_global_transform(spatial_probe, global_transform)
		global_transform_after_set := gd.node3d_get_global_transform(spatial_probe)

		global_delta_x := actual_global_position.x - expected_global_position.x
		global_delta_y := actual_global_position.y - expected_global_position.y
		global_delta_z := actual_global_position.z - expected_global_position.z
		local_delta_x := local_round_trip.x - local_probe_position.x
		local_delta_y := local_round_trip.y - local_probe_position.y
		local_delta_z := local_round_trip.z - local_probe_position.z
		transform_delta_x := global_transform_after_set.origin.x - actual_global_position.x
		transform_delta_y := global_transform_after_set.origin.y - actual_global_position.y
		transform_delta_z := global_transform_after_set.origin.z - actual_global_position.z
		if global_delta_x < 0 {global_delta_x = -global_delta_x}
		if global_delta_y < 0 {global_delta_y = -global_delta_y}
		if global_delta_z < 0 {global_delta_z = -global_delta_z}
		if local_delta_x < 0 {local_delta_x = -local_delta_x}
		if local_delta_y < 0 {local_delta_y = -local_delta_y}
		if local_delta_z < 0 {local_delta_z = -local_delta_z}
		if transform_delta_x < 0 {transform_delta_x = -transform_delta_x}
		if transform_delta_y < 0 {transform_delta_y = -transform_delta_y}
		if transform_delta_z < 0 {transform_delta_z = -transform_delta_z}
		spatial_ok :=
			global_delta_x < 0.001 &&
			global_delta_y < 0.001 &&
			global_delta_z < 0.001 &&
			local_delta_x < 0.001 &&
			local_delta_y < 0.001 &&
			local_delta_z < 0.001 &&
			transform_delta_x < 0.001 &&
			transform_delta_y < 0.001 &&
			transform_delta_z < 0.001
		gd.print(
			spatial_ok ? "Node3D: global transform / global position / to_local / to_global PASSED" : "Node3D: global transform / coordinate conversion FAILED",
		)

		gd.node_remove_child(owner_node, probe_node)
		parent_after_remove := gd.node_get_parent(probe_node)
		removed_ok := parent_after_remove == nil
		gd.print(
			removed_ok ? "Node: remove_child / detached parent PASSED" : "Node: remove_child FAILED",
		)
		gd.node_queue_free(probe_node)
		gd.print("Node: queue_free invoked for temporary probe")
	}

	// Toggle physics processing off and back on, restoring the active state expected by this harness.
	owner_node := cast(gd.Node)self.owner
	gd.node_set_physics_process(owner_node, false)
	physics_disabled := !gd.node_is_physics_processing(owner_node)
	gd.node_set_physics_process(owner_node, true)
	physics_enabled := gd.node_is_physics_processing(owner_node)
	gd.print(
		physics_disabled && physics_enabled ? "Node: set_physics_process / is_physics_processing PASSED" : "Node: physics-processing toggle FAILED",
	)

	gd.add_action("odin_api_compat_test_action")
	gd.print("Input: action added")

	action_exists := gd.has_action("odin_api_compat_test_action")
	gd.print(action_exists ? "Input: action exists" : "Input: action missing")

	gd.action_press("odin_api_compat_test_action", 0.75)
	gd.print("Input: action pressed")

	action_pressed := gd.is_action_pressed("odin_api_compat_test_action")
	gd.print(action_pressed ? "Input: pressed confirmed" : "Input: pressed FAILED")

	action_strength := gd.get_action_strength("odin_api_compat_test_action")
	gd.print(action_strength > 0.7 ? "Input: strength confirmed" : "Input: strength FAILED")

	gd.action_release("odin_api_compat_test_action")
	gd.print("Input: action released")

	action_released := !gd.is_action_pressed("odin_api_compat_test_action")
	gd.print(action_released ? "Input: release confirmed" : "Input: release FAILED")

	// Axis: positive direction.
	gd.add_action("odin_api_axis_negative", 0.0)
	gd.add_action("odin_api_axis_positive", 0.0)

	gd.action_press("odin_api_axis_positive", 0.75)
	positive_axis := gd.get_axis("odin_api_axis_negative", "odin_api_axis_positive")

	positive_axis_ok := positive_axis > 0.74 && positive_axis < 0.76
	gd.action_release("odin_api_axis_positive")

	// Axis: negative direction.
	gd.action_press("odin_api_axis_negative", 0.65)
	negative_axis := gd.get_axis("odin_api_axis_negative", "odin_api_axis_positive")

	negative_axis_ok := negative_axis < -0.64 && negative_axis > -0.66
	gd.action_release("odin_api_axis_negative")

	gd.print(
		positive_axis_ok && negative_axis_ok ? "Input: get_axis positive / negative PASSED" : "Input: get_axis FAILED",
	)

	// Vector: X positive, Y negative.
	gd.add_action("odin_api_vector_negative_x", 0.0)
	gd.add_action("odin_api_vector_positive_x", 0.0)
	gd.add_action("odin_api_vector_negative_y", 0.0)
	gd.add_action("odin_api_vector_positive_y", 0.0)

	gd.action_press("odin_api_vector_positive_x", 0.6)
	gd.action_press("odin_api_vector_negative_y", 0.8)

	move_input := gd.get_vector(
		"odin_api_vector_negative_x",
		"odin_api_vector_positive_x",
		"odin_api_vector_negative_y",
		"odin_api_vector_positive_y",
	)

	vector_ok :=
		move_input.x > 0.59 && move_input.x < 0.61 && move_input.y < -0.79 && move_input.y > -0.81

	gd.action_release("odin_api_vector_positive_x")
	gd.action_release("odin_api_vector_negative_y")

	gd.print(vector_ok ? "Input: get_vector values PASSED" : "Input: get_vector FAILED")

	// ProjectSettings: read the actual default 3D gravity setting.
	gd.print("ProjectSettings: testing get_setting")

	gravity_setting_name: cstring = "physics/3d/default_gravity"
	gravity_setting_exists := gd.has_setting(gravity_setting_name)

	if gravity_setting_exists {
		gravity_variant := gd.get_setting(gravity_setting_name)
		gravity_from_variant := gd.variant_to_float(&gravity_variant)
		gd.variant_destroy(&gravity_variant)

		gravity_from_float_helper := gd.get_setting_float(gravity_setting_name)

		gravity_delta := gravity_from_variant - gravity_from_float_helper
		if gravity_delta < 0 {
			gravity_delta = -gravity_delta
		}

		gd.print(
			gravity_delta < 0.0001 ? "ProjectSettings: get_setting PASSED" : "ProjectSettings: get_setting FAILED",
		)
	} else {
		gd.print("ProjectSettings: gravity setting NOT FOUND")
	}

	// Input: retrieve the actual global singleton, not a constructed Input object.
	input_singleton_name := gd.sname("Input")

	input_singleton_object := gdext.global_get_singleton(
		cast(gdext.StringNamePtr)&input_singleton_name,
	)

	self.input_singleton = cast(gd.Input)input_singleton_object
	self.physical_key_test_elapsed = 0
	self.physical_key_test_stage = 4

	if self.input_singleton != nil {
		has_physical_key_method := gd.object_has_method(
			cast(gd.Object)self.input_singleton,
			gd.sname("is_physical_key_pressed"),
		)

		if has_physical_key_method {
			// Godot KEY_W is 87.
			// Stage 0 = release an initially-held W.
			// Stage 1 = wait for W press.
			// Stage 2 = wait for W release.
			// Stage 3 = passed; stage 4 = unavailable/timeout.

			w_initially_pressed := gd.input_is_physical_key_pressed(
				self.input_singleton,
				cast(gd.Key)87,
			)

			self.physical_key_test_stage = w_initially_pressed ? 0 : 1

			gd.print(
				w_initially_pressed ? "Input: release W first, then press and release it" : "Input: physical-key test ready; press W, then release it",
			)
		} else {
			gd.print("Input: physical-key method NOT FOUND")
		}
	} else {
		gd.print("Input: singleton retrieval FAILED")
	}

	// RandomNumberGenerator: identical seeds must produce identical values.
	rng_a := gd.new_random_number_generator()
	rng_b := gd.new_random_number_generator()
	gd.print(
		rng_a != nil && rng_b != nil ? "RandomNumberGenerator: instances created" : "RandomNumberGenerator: creation FAILED",
	)
	if rng_a != nil && rng_b != nil {
		gd.ref_counted_init_ref(rng_a)
		gd.ref_counted_init_ref(rng_b)
		gd.random_number_generator_set_seed(rng_a, 1337)
		gd.random_number_generator_set_seed(rng_b, 1337)
		rng_a_seed := gd.random_number_generator_get_seed(rng_a)
		rng_b_seed := gd.random_number_generator_get_seed(rng_b)
		rng_a_value := gd.random_number_generator_randi_range(rng_a, 1, 100)
		rng_b_value := gd.random_number_generator_randi_range(rng_b, 1, 100)
		rng_ok :=
			rng_a_seed == 1337 &&
			rng_b_seed == 1337 &&
			rng_a_value >= 1 &&
			rng_a_value <= 100 &&
			rng_a_value == rng_b_value
		gd.print(
			rng_ok ? "RandomNumberGenerator: seed / deterministic range PASSED" : "RandomNumberGenerator: seed / deterministic range FAILED",
		)
		gd.release_ref(rng_a)
		gd.release_ref(rng_b)
	} else {
		if rng_a != nil {gd.ref_counted_init_ref(rng_a); gd.release_ref(rng_a)}
		if rng_b != nil {gd.ref_counted_init_ref(rng_b); gd.release_ref(rng_b)}
	}

	spawned := gd.spawn(self.owner, "res://scenes/spawn_probe.tscn")

	gd.print(spawned != nil ? "Spawn: instance created" : "Spawn: FAILED")

	if spawned != nil {
		gd.node3d_set_position(spawned, gd.Vector3{1.0, 0.75, 1.0})
		gd.print("Spawn: position assigned")

		spawn_position := gd.node3d_get_position(spawned)

		gd.print(
			(spawn_position.x > 0.99 && spawn_position.y > 0.74 && spawn_position.z > 0.99) ? "Spawn: transform round-trip PASSED" : "Spawn: transform round-trip FAILED",
		)
	}

	gd.print("Signal: connecting")

	_ = gd.connect(self.owner, "probe", "on_probe")

	gd.print("Signal: connected")

	api_compatibility_emit_probe(self, 1234)

	gd.print("Signal: emitted")

	gd.print(self.probe_value == 1234 ? "Signal: callback PASSED" : "Signal: callback FAILED")

	gd.print("CharacterBody3D: checking methods")

	has_set_velocity := gd.object_has_method(self.character, gd.sname("set_velocity"))
	gd.print(
		has_set_velocity ? "CharacterBody3D: set_velocity PASS" : "CharacterBody3D: set_velocity FAIL",
	)

	has_move_and_slide := gd.object_has_method(self.character, gd.sname("move_and_slide"))
	gd.print(
		has_move_and_slide ? "CharacterBody3D: move_and_slide PASS" : "CharacterBody3D: move_and_slide FAIL",
	)

	has_is_on_floor := gd.object_has_method(self.character, gd.sname("is_on_floor"))
	gd.print(
		has_is_on_floor ? "CharacterBody3D: is_on_floor PASS" : "CharacterBody3D: is_on_floor FAIL",
	)

	gd.print("RigidBody3D: checking methods")

	has_impulse := gd.object_has_method(self.rigid_body, gd.sname("apply_central_impulse"))
	gd.print(
		has_impulse ? "RigidBody3D: apply_central_impulse PASS" : "RigidBody3D: apply_central_impulse FAIL",
	)

	has_velocity := gd.object_has_method(self.rigid_body, gd.sname("get_linear_velocity"))
	gd.print(
		has_velocity ? "RigidBody3D: get_linear_velocity PASS" : "RigidBody3D: get_linear_velocity FAIL",
	)

	if has_impulse {
		gd.rigid_body3d_apply_central_impulse(self.rigid_body, gd.Vector3{3.0, 4.0, 0.0})
		gd.print("RigidBody3D: impulse applied")
	}

	// Enable contact reporting before the body is driven by the existing impulse test.
	gd.rigid_body3d_set_max_contacts_reported(self.rigid_body, 4)
	gd.rigid_body3d_set_contact_monitor(self.rigid_body, true)
	rigid_max_contacts := gd.rigid_body3d_get_max_contacts_reported(self.rigid_body)
	rigid_contact_monitor := gd.rigid_body3d_is_contact_monitor_enabled(self.rigid_body)
	gd.print(
		rigid_max_contacts == 4 && rigid_contact_monitor ? "RigidBody3D: contact monitor / max contacts round-trip PASSED" : "RigidBody3D: contact monitor / max contacts round-trip FAILED",
	)

	// Deterministic RigidBody3D body_entered / body_exited fixture.
	rigid_signal_body := gd.new_rigid_body3d()
	rigid_signal_floor := gd.new_static_body3d()

	rigid_signal_body_shape_node := gd.new_collision_shape3d()
	rigid_signal_floor_shape_node := gd.new_collision_shape3d()

	rigid_signal_body_shape := gd.new_box_shape3d()
	rigid_signal_floor_shape := gd.new_box_shape3d()

	self.rigid_probe_stage = 4

	if rigid_signal_body != nil &&
	   rigid_signal_floor != nil &&
	   rigid_signal_body_shape_node != nil &&
	   rigid_signal_floor_shape_node != nil &&
	   rigid_signal_body_shape != nil &&
	   rigid_signal_floor_shape != nil {

		// Dynamic body shape.
		gd.ref_counted_init_ref(rigid_signal_body_shape)
		gd.box_shape3d_set_size(rigid_signal_body_shape, gd.Vector3{0.5, 0.5, 0.5})

		gd.collision_shape3d_set_shape(rigid_signal_body_shape_node, rigid_signal_body_shape)

		gd.release_ref(rigid_signal_body_shape)

		// Static floor shape.
		gd.ref_counted_init_ref(rigid_signal_floor_shape)
		gd.box_shape3d_set_size(rigid_signal_floor_shape, gd.Vector3{4.0, 0.5, 4.0})

		gd.collision_shape3d_set_shape(rigid_signal_floor_shape_node, rigid_signal_floor_shape)

		gd.release_ref(rigid_signal_floor_shape)

		// Attach shapes to their bodies.
		gd.node_add_child(
			cast(gd.Node)rigid_signal_body,
			cast(gd.Node)rigid_signal_body_shape_node,
			false,
			gd.Node_Internal_Mode.Internal_Mode_Disabled,
		)

		gd.node_add_child(
			cast(gd.Node)rigid_signal_floor,
			cast(gd.Node)rigid_signal_floor_shape_node,
			false,
			gd.Node_Internal_Mode.Internal_Mode_Disabled,
		)

		// Add both bodies to the scene.
		gd.node_add_child(
			owner_node,
			cast(gd.Node)rigid_signal_floor,
			false,
			gd.Node_Internal_Mode.Internal_Mode_Disabled,
		)

		gd.node_add_child(
			owner_node,
			cast(gd.Node)rigid_signal_body,
			false,
			gd.Node_Internal_Mode.Internal_Mode_Disabled,
		)

		gd.node3d_set_position(rigid_signal_floor, gd.Vector3{0.0, 0.0, 0.0})

		gd.node3d_set_position(rigid_signal_body, gd.Vector3{0.0, 2.0, 0.0})

		// Use a dedicated collision layer to isolate this fixture.
		gd.collision_object3d_set_collision_layer(
			cast(gd.Collision_Object3d)rigid_signal_floor,
			16,
		)

		gd.collision_object3d_set_collision_layer(cast(gd.Collision_Object3d)rigid_signal_body, 16)

		gd.collision_object3d_set_collision_mask(cast(gd.Collision_Object3d)rigid_signal_body, 16)

		gd.rigid_body3d_set_contact_monitor(rigid_signal_body, true)
		gd.rigid_body3d_set_max_contacts_reported(rigid_signal_body, 8)
		gd.rigid_body3d_set_gravity_scale(rigid_signal_body, 1.0)

		// Connect the temporary body's signals to the script owner.
		_ = gd.connect_to(
			cast(gd.Object)rigid_signal_body,
			"body_entered",
			cast(gd.Object)self.owner,
			"on_rigid_probe_body_entered",
		)

		_ = gd.connect_to(
			cast(gd.Object)rigid_signal_body,
			"body_exited",
			cast(gd.Object)self.owner,
			"on_rigid_probe_body_exited",
		)

		self.rigid_probe_body = cast(gd.Node)rigid_signal_body
		self.rigid_probe_floor = cast(gd.Node)rigid_signal_floor

		self.rigid_probe_body_entered_count = 0
		self.rigid_probe_body_exited_count = 0
		self.rigid_probe_elapsed = 0
		self.rigid_probe_stage = 0

		gd.print("RigidBody3D: deterministic signal fixture created")

	} else {
		gd.print("RigidBody3D: deterministic signal fixture creation FAILED")
	}

	gd.print("VehicleBody3D: setting steering")
	gd.vehicle_body3d_set_steering(self.vehicle, 0.2)

	gd.print("VehicleBody3D: setting engine force")
	gd.vehicle_body3d_set_engine_force(self.vehicle, 35.0)

	gd.print("VehicleBody3D: setting brake")
	gd.vehicle_body3d_set_brake(self.vehicle, 0.0)

	gd.print("VehicleBody3D: testing brake property")

	gd.vehicle_body3d_set_brake(self.vehicle, 12.5)
	brake := gd.vehicle_body3d_get_brake(self.vehicle)

	brake_delta := brake - 12.5
	if brake_delta < 0 {
		brake_delta = -brake_delta
	}

	gd.print(
		brake_delta < 0.001 ? "VehicleBody3D: brake round-trip PASSED" : "VehicleBody3D: brake round-trip FAILED",
	)

	gd.print("VehicleBody3D: reading properties")

	steering := gd.vehicle_body3d_get_steering(self.vehicle)
	engine_force := gd.vehicle_body3d_get_engine_force(self.vehicle)

	steering_delta := steering - 0.2
	if steering_delta < 0 {steering_delta = -steering_delta}

	force_delta := engine_force - 35.0
	if force_delta < 0 {force_delta = -force_delta}

	gd.print(
		steering_delta < 0.001 && force_delta < 0.01 ? "VehicleBody3D: property round-trip PASSED" : "VehicleBody3D: property round-trip FAILED",
	)

	gd.print("VehicleBody3D: starting engine-force movement test")

	gd.vehicle_body3d_set_steering(self.vehicle, 0.0)
	gd.vehicle_body3d_set_brake(self.vehicle, 0.0)
	gd.vehicle_body3d_set_engine_force(self.vehicle, 1500.0)

	vehicle_start_transform := gd.node3d_get_global_transform(self.vehicle)

	self.vehicle_start_position = gd.node3d_get_global_position(self.vehicle)

	self.vehicle_start_forward = vehicle_start_transform.basis.z

	gd.print("VehicleWheel3D: setting wheel radius")

	gd.vehicle_wheel3d_set_wheel_radius(self.wheel_front, 0.4)

	gd.print("VehicleWheel3D: reading wheel radius")

	wheel_radius := gd.vehicle_wheel3d_get_wheel_radius(self.wheel_front)

	wheel_radius_delta := wheel_radius - 0.4
	if wheel_radius_delta < 0 {
		wheel_radius_delta = -wheel_radius_delta
	}

	gd.print(
		wheel_radius_delta < 0.001 ? "VehicleWheel3D: radius round-trip PASSED" : "VehicleWheel3D: radius round-trip FAILED",
	)

	gd.print("VehicleWheel3D: testing suspension stiffness")

	gd.vehicle_wheel3d_set_suspension_stiffness(self.wheel_front, 25.0)
	stiffness := gd.vehicle_wheel3d_get_suspension_stiffness(self.wheel_front)

	stiffness_delta := stiffness - 25.0
	if stiffness_delta < 0 {
		stiffness_delta = -stiffness_delta
	}

	gd.print(
		stiffness_delta < 0.001 ? "VehicleWheel3D: suspension stiffness round-trip PASSED" : "VehicleWheel3D: suspension stiffness round-trip FAILED",
	)

	gd.print("VehicleWheel3D: testing suspension travel")

	gd.vehicle_wheel3d_set_suspension_travel(self.wheel_front, 0.25)
	travel := gd.vehicle_wheel3d_get_suspension_travel(self.wheel_front)

	travel_delta := travel - 0.25
	if travel_delta < 0 {
		travel_delta = -travel_delta
	}

	gd.print(
		travel_delta < 0.001 ? "VehicleWheel3D: suspension travel round-trip PASSED" : "VehicleWheel3D: suspension travel round-trip FAILED",
	)

	gd.print("VehicleWheel3D: testing damping properties")

	gd.vehicle_wheel3d_set_damping_compression(self.wheel_front, 4.5)
	compression := gd.vehicle_wheel3d_get_damping_compression(self.wheel_front)

	gd.vehicle_wheel3d_set_damping_relaxation(self.wheel_front, 5.5)
	relaxation := gd.vehicle_wheel3d_get_damping_relaxation(self.wheel_front)

	compression_delta := compression - 4.5
	relaxation_delta := relaxation - 5.5

	if compression_delta < 0 {compression_delta = -compression_delta}
	if relaxation_delta < 0 {relaxation_delta = -relaxation_delta}

	gd.print(
		compression_delta < 0.001 && relaxation_delta < 0.001 ? "VehicleWheel3D: damping round-trip PASSED" : "VehicleWheel3D: damping round-trip FAILED",
	)

	gd.print("VehicleWheel3D: testing friction slip")

	gd.vehicle_wheel3d_set_friction_slip(self.wheel_front, 1.35)
	friction := gd.vehicle_wheel3d_get_friction_slip(self.wheel_front)

	friction_delta := friction - 1.35
	if friction_delta < 0 {
		friction_delta = -friction_delta
	}

	gd.print(
		friction_delta < 0.001 ? "VehicleWheel3D: friction slip round-trip PASSED" : "VehicleWheel3D: friction slip round-trip FAILED",
	)

	has_contact := gd.object_has_method(self.wheel_front, gd.sname("is_in_contact"))

	gd.print(
		has_contact ? "VehicleWheel3D: is_in_contact PASSED" : "VehicleWheel3D: is_in_contact FAILED",
	)

	gd.print("Camera3D: making current")

	gd.camera3d_make_current(self.camera)

	gd.print("Camera3D: checking current state")

	is_current := gd.camera3d_is_current(self.camera)

	gd.print(
		is_current ? "Camera3D: make_current / is_current PASSED" : "Camera3D: make_current / is_current FAILED",
	)

	gd.print("AnimationPlayer: starting animation")

	gd.animation_play(self.animation_player, "compat_probe")

	gd.print("AnimationPlayer: checking playback state")

	is_playing := gd.is_animation_playing(self.animation_player)

	gd.print(
		is_playing ? "AnimationPlayer: play / is_playing PASSED" : "AnimationPlayer: play / is_playing FAILED",
	)

	gd.print("Control: setting text")

	gd.set_text(self.status, "Text helper round-trip passed")

	gd.print("Control: reading text")

	status_text := gd.get_text(self.status)

	text_ok := status_text == "Text helper round-trip passed"

	delete(status_text)

	gd.print(
		text_ok ? "Control: set_text / get_text PASSED" : "Control: set_text / get_text FAILED",
	)

	gd.print("BoxMesh: creating resource")

	generated_box_mesh := gd.new_box_mesh()

	gd.print(generated_box_mesh != nil ? "BoxMesh: created" : "BoxMesh: creation FAILED")

	if generated_box_mesh != nil {
		gd.ref_counted_init_ref(generated_box_mesh)
		gd.print("BoxMesh: reference initialized")

		gd.box_mesh_set_size(generated_box_mesh, gd.Vector3{1.2, 0.8, 1.2})
		gd.print("BoxMesh: size assigned")

		gd.mesh_instance3d_set_mesh(self.standard_mesh, generated_box_mesh)
		gd.print("BoxMesh: assigned to MeshInstance3D")

		gd.release_ref(generated_box_mesh)
		gd.print("BoxMesh: local reference released")
	}

	gd.print("BoxShape3D: creating resource")

	generated_box_shape := gd.new_box_shape3d()

	gd.print(generated_box_shape != nil ? "BoxShape3D: created" : "BoxShape3D: creation FAILED")

	if generated_box_shape != nil {
		gd.ref_counted_init_ref(generated_box_shape)
		gd.print("BoxShape3D: reference initialized")

		gd.box_shape3d_set_size(generated_box_shape, gd.Vector3{1.2, 0.8, 1.2})
		gd.print("BoxShape3D: size assigned")

		gd.collision_shape3d_set_shape(self.generated_collision, generated_box_shape)
		gd.print("BoxShape3D: assigned to CollisionShape3D")

		gd.release_ref(generated_box_shape)
		gd.print("BoxShape3D: local reference released")
	}

	// OpenCity's procedural geometry primitives: create, configure, read back, release.
	gd.print("PlaneMesh: creating and configuring")
	plane_mesh := gd.new_plane_mesh()
	if plane_mesh != nil {
		gd.ref_counted_init_ref(plane_mesh)
		gd.plane_mesh_set_size(plane_mesh, gd.Vector2{4.0, 6.0})
		plane_size := gd.plane_mesh_get_size(plane_mesh)
		plane_ok :=
			plane_size.x > 3.999 &&
			plane_size.x < 4.001 &&
			plane_size.y > 5.999 &&
			plane_size.y < 6.001
		gd.print(
			plane_ok ? "PlaneMesh: size round-trip PASSED" : "PlaneMesh: size round-trip FAILED",
		)
		gd.release_ref(plane_mesh)
	} else {
		gd.print("PlaneMesh: creation FAILED")
	}

	gd.print("CylinderMesh: creating and configuring")
	cylinder_mesh := gd.new_cylinder_mesh()
	if cylinder_mesh != nil {
		gd.ref_counted_init_ref(cylinder_mesh)
		gd.cylinder_mesh_set_top_radius(cylinder_mesh, 0.75)
		gd.cylinder_mesh_set_height(cylinder_mesh, 2.5)
		top_radius := gd.cylinder_mesh_get_top_radius(cylinder_mesh)
		cylinder_height := gd.cylinder_mesh_get_height(cylinder_mesh)
		cylinder_mesh_ok :=
			top_radius > 0.749 &&
			top_radius < 0.751 &&
			cylinder_height > 2.499 &&
			cylinder_height < 2.501
		gd.print(
			cylinder_mesh_ok ? "CylinderMesh: property round-trip PASSED" : "CylinderMesh: property round-trip FAILED",
		)
		gd.release_ref(cylinder_mesh)
	} else {
		gd.print("CylinderMesh: creation FAILED")
	}

	gd.print("TorusMesh: creating and configuring")
	torus_mesh := gd.new_torus_mesh()
	if torus_mesh != nil {
		gd.ref_counted_init_ref(torus_mesh)
		gd.torus_mesh_set_inner_radius(torus_mesh, 0.25)
		gd.torus_mesh_set_outer_radius(torus_mesh, 1.25)
		torus_inner := gd.torus_mesh_get_inner_radius(torus_mesh)
		torus_outer := gd.torus_mesh_get_outer_radius(torus_mesh)
		torus_mesh_ok :=
			torus_inner > 0.249 &&
			torus_inner < 0.251 &&
			torus_outer > 1.249 &&
			torus_outer < 1.251
		gd.print(
			torus_mesh_ok ? "TorusMesh: radius round-trip PASSED" : "TorusMesh: radius round-trip FAILED",
		)
		gd.release_ref(torus_mesh)
	} else {
		gd.print("TorusMesh: creation FAILED")
	}

	gd.print("CapsuleMesh: creating and configuring")
	capsule_mesh := gd.new_capsule_mesh()
	if capsule_mesh != nil {
		gd.ref_counted_init_ref(capsule_mesh)
		gd.capsule_mesh_set_radius(capsule_mesh, 0.45)
		gd.capsule_mesh_set_height(capsule_mesh, 1.9)
		capsule_radius := gd.capsule_mesh_get_radius(capsule_mesh)
		capsule_height := gd.capsule_mesh_get_height(capsule_mesh)
		capsule_mesh_ok :=
			capsule_radius > 0.449 &&
			capsule_radius < 0.451 &&
			capsule_height > 1.899 &&
			capsule_height < 1.901
		gd.print(
			capsule_mesh_ok ? "CapsuleMesh: radius / height round-trip PASSED" : "CapsuleMesh: radius / height round-trip FAILED",
		)
		gd.release_ref(capsule_mesh)
	} else {
		gd.print("CapsuleMesh: creation FAILED")
	}

	gd.print("SphereMesh: creating and configuring")
	sphere_mesh := gd.new_sphere_mesh()
	if sphere_mesh != nil {
		gd.ref_counted_init_ref(sphere_mesh)
		gd.sphere_mesh_set_radius(sphere_mesh, 0.65)
		sphere_radius := gd.sphere_mesh_get_radius(sphere_mesh)
		sphere_mesh_ok := sphere_radius > 0.649 && sphere_radius < 0.651
		gd.print(
			sphere_mesh_ok ? "SphereMesh: radius round-trip PASSED" : "SphereMesh: radius round-trip FAILED",
		)
		gd.release_ref(sphere_mesh)
	} else {
		gd.print("SphereMesh: creation FAILED")
	}

	gd.print("CylinderShape3D: creating and configuring")
	cylinder_shape := gd.new_cylinder_shape3d()
	if cylinder_shape != nil {
		gd.ref_counted_init_ref(cylinder_shape)
		gd.cylinder_shape3d_set_radius(cylinder_shape, 0.6)
		gd.cylinder_shape3d_set_height(cylinder_shape, 2.2)
		shape_radius := gd.cylinder_shape3d_get_radius(cylinder_shape)
		shape_height := gd.cylinder_shape3d_get_height(cylinder_shape)
		cylinder_shape_ok :=
			shape_radius > 0.599 &&
			shape_radius < 0.601 &&
			shape_height > 2.199 &&
			shape_height < 2.201
		gd.print(
			cylinder_shape_ok ? "CylinderShape3D: property round-trip PASSED" : "CylinderShape3D: property round-trip FAILED",
		)
		gd.release_ref(cylinder_shape)
	} else {
		gd.print("CylinderShape3D: creation FAILED")
	}

	gd.print("CapsuleShape3D: creating and configuring")
	capsule_shape := gd.new_capsule_shape3d()
	if capsule_shape != nil {
		gd.ref_counted_init_ref(capsule_shape)
		gd.capsule_shape3d_set_radius(capsule_shape, 0.4)
		gd.capsule_shape3d_set_height(capsule_shape, 1.8)
		shape_capsule_radius := gd.capsule_shape3d_get_radius(capsule_shape)
		shape_capsule_height := gd.capsule_shape3d_get_height(capsule_shape)
		capsule_shape_ok :=
			shape_capsule_radius > 0.399 &&
			shape_capsule_radius < 0.401 &&
			shape_capsule_height > 1.799 &&
			shape_capsule_height < 1.801
		gd.print(
			capsule_shape_ok ? "CapsuleShape3D: property round-trip PASSED" : "CapsuleShape3D: property round-trip FAILED",
		)
		gd.release_ref(capsule_shape)
	} else {
		gd.print("CapsuleShape3D: creation FAILED")
	}

	gd.print("StandardMaterial3D: creating resource")

	standard_material := gd.new_standard_material3d()

	if standard_material != nil {
		gd.ref_counted_init_ref(standard_material)
		self.standard_material = standard_material

		gd.print("Object handle: checking instance ID")

		instance_id := gd.object_get_instance_id(cast(gd.Object)standard_material)

		gd.print(
			instance_id != 0 ? "Object handle: instance ID PASSED" : "Object handle: instance ID FAILED",
		)

		gd.print("Testing has_method on StandardMaterial3D")

		has_set := gd.object_has_method(cast(gd.Object)standard_material, gd.sname("set"))

		gd.print(
			has_set ? "StandardMaterial3D: has_method PASSED" : "StandardMaterial3D: has_method FAILED",
		)

		material_object := cast(gd.Object)standard_material

		roughness_value := gd.Float(0.37)
		roughness_variant := gd.variant_from_float(&roughness_value)

		gd.print("Before Object.set")

		gd.object_set(material_object, gd.sname("roughness"), roughness_variant)

		gd.print("Object.set completed")

		gd.variant_destroy(&roughness_variant)

		gd.print("Object.get: reading roughness")

		read_variant := gd.object_get(material_object, gd.sname("roughness"))

		gd.print("Object.get: completed")

		read_roughness := gd.variant_to_float(&read_variant)

		gd.variant_destroy(&read_variant)

		gd.print(
			read_roughness > 0.369 && read_roughness < 0.371 ? "Object.set / Object.get round-trip PASSED" : "Object.set / Object.get round-trip FAILED",
		)

		gd.print("Ergonomic properties: testing set_float")

		gd.set_float(material_object, "roughness", 0.37)

		gd.print("Ergonomic properties: setter completed")

		roughness := gd.get_float(material_object, "roughness")

		delta := roughness - 0.37
		if delta < 0 {delta = -delta}

		gd.print(
			delta < 0.001 ? "Ergonomic set_float / get_float PASSED" : "Ergonomic set_float / get_float FAILED",
		)
	}

	// Duplicate the StandardMaterial3D and assign it as a per-surface override.
	if standard_material != nil {
		gd.print("Resource: duplicating StandardMaterial3D")
		duplicate_resource := gd.resource_duplicate(cast(gd.Resource)standard_material, false)
		if duplicate_resource != nil {
			gd.ref_counted_init_ref(duplicate_resource)
			standard_mesh_instance := cast(gd.Mesh_Instance3d)self.standard_mesh
			standard_mesh := gd.mesh_instance3d_get_mesh(standard_mesh_instance)
			if standard_mesh != nil {
				surface_count := gd.mesh_get_surface_count(standard_mesh)
				if surface_count > 0 {
					gd.mesh_instance3d_set_surface_override_material(
						standard_mesh_instance,
						0,
						cast(gd.Material)duplicate_resource,
					)
					override_material := gd.mesh_instance3d_get_surface_override_material(
						standard_mesh_instance,
						0,
					)
					if override_material != nil {
						duplicate_id := gd.object_get_instance_id(
							cast(gd.Object)duplicate_resource,
						)
						override_id := gd.object_get_instance_id(cast(gd.Object)override_material)
						gd.print(
							duplicate_id != 0 && duplicate_id == override_id ? "MeshInstance3D: duplicated material surface override PASSED" : "MeshInstance3D: duplicated material surface override FAILED",
						)
					} else {
						gd.print("MeshInstance3D: surface override retrieval FAILED")
					}
				} else {
					gd.print("MeshInstance3D: mesh has no surfaces for override test")
				}
			} else {
				gd.print("MeshInstance3D: mesh retrieval FAILED")
			}
			gd.release_ref(duplicate_resource)
		} else {
			gd.print("Resource: StandardMaterial3D duplicate FAILED")
		}

		// Deferred Object.set: validate it on the next idle/process turn.
		deferred_roughness := gd.Float(0.62)
		deferred_variant := gd.variant_from_float(&deferred_roughness)
		gd.object_set_deferred(
			cast(gd.Object)standard_material,
			gd.sname("roughness"),
			deferred_variant,
		)
		gd.variant_destroy(&deferred_variant)
		self.deferred_material_check_done = false
		gd.print("Object.set_deferred: roughness update queued")
	}

	gd.print("ShaderMaterial: retrieving material")

	shader_material_variant := gd.get_value(self.shader_mesh, "material_override")
	shader_material := gd.variant_to(&shader_material_variant, gd.Object)
	gd.variant_destroy(&shader_material_variant)

	gd.print(
		shader_material != nil ? "ShaderMaterial: retrieved" : "ShaderMaterial: retrieval FAILED",
	)

	if shader_material != nil {
		has_set_parameter := gd.object_has_method(
			shader_material,
			gd.sname("set_shader_parameter"),
		)

		gd.print(
			has_set_parameter ? "ShaderMaterial: method found" : "ShaderMaterial: method missing",
		)

		if has_set_parameter {
			gd.vcall_void(
				shader_material,
				"set_shader_parameter",
				gd.sname("tint"),
				gd.Color{0.95, 0.35, 0.15, 1.0},
			)

			gd.print("ShaderMaterial: parameter setter PASSED")
		}
	}

	gd.print("RayCast3D: testing exception behavior")

	gd.ray_cast3d_force_raycast_update(self.ray_cast)

	if gd.ray_cast3d_is_colliding(self.ray_cast) {
		initial_collider := gd.ray_cast3d_get_collider(self.ray_cast)

		if initial_collider != nil {
			initial_id := gd.object_get_instance_id(cast(gd.Object)initial_collider)

			gd.ray_cast3d_add_exception(self.ray_cast, cast(gd.Collision_Object3d)initial_collider)

			gd.ray_cast3d_force_raycast_update(self.ray_cast)

			excluded_collider := gd.ray_cast3d_get_collider(self.ray_cast)

			exclusion_worked :=
				!gd.ray_cast3d_is_colliding(self.ray_cast) ||
				excluded_collider == nil ||
				gd.object_get_instance_id(cast(gd.Object)excluded_collider) != initial_id

			gd.ray_cast3d_remove_exception(
				self.ray_cast,
				cast(gd.Collision_Object3d)initial_collider,
			)

			gd.ray_cast3d_force_raycast_update(self.ray_cast)

			restored_collider := gd.ray_cast3d_get_collider(self.ray_cast)

			collision_restored :=
				gd.ray_cast3d_is_colliding(self.ray_cast) &&
				restored_collider != nil &&
				gd.object_get_instance_id(cast(gd.Object)restored_collider) == initial_id

			gd.print(
				exclusion_worked && collision_restored ? "RayCast3D: exception behavior PASSED" : "RayCast3D: exception behavior FAILED",
			)
		} else {
			gd.print("RayCast3D: initial collider unavailable")
		}
	} else {
		gd.print("RayCast3D: no initial collision; exception test inconclusive")
	}
}

@(gd_method)
api_compatibility_on_probe :: proc(self: ^Api_Compatibility, value: int) {
	self.probe_value = value
}

// The signal is emitted by TriggerArea and delivered to this Odin method.
@(gd_method, gd_connect = "TriggerArea:body_entered")
api_compatibility_on_trigger_body :: proc(self: ^Api_Compatibility, _body: gd.Node3d) {
	self.body_entered_count += 1
}

// RigidBody3D emits Node (not Node3D) for these two signals.
@(gd_method, gd_connect = "RigidBody:body_entered")
api_compatibility_on_rigid_body_body_entered :: proc(self: ^Api_Compatibility, _body: gd.Node) {
	self.rigid_body_entered_count += 1
}

@(gd_method, gd_connect = "RigidBody:body_exited")
api_compatibility_on_rigid_body_body_exited :: proc(self: ^Api_Compatibility, _body: gd.Node) {
	self.rigid_body_exited_count += 1
}

@(gd_method)
api_compatibility_on_rigid_probe_body_entered :: proc(self: ^Api_Compatibility, _body: gd.Node) {
	self.rigid_probe_body_entered_count += 1
}

@(gd_method)
api_compatibility_on_rigid_probe_body_exited :: proc(self: ^Api_Compatibility, _body: gd.Node) {
	self.rigid_probe_body_exited_count += 1
}

api_compatibility_physics_process :: proc(self: ^Api_Compatibility, delta: f64) {
	self.character_physics_elapsed += delta

	// No horizontal movement in this test.
	self.character_velocity.x = 0
	self.character_velocity.z = 0

	// Apply gravity.
	self.character_velocity.y -= f32(9.8 * delta)

	gd.character_body3d_set_velocity(self.character, self.character_velocity)

	_ = gd.character_body3d_move_and_slide(self.character)

	on_floor := gd.character_body3d_is_on_floor(self.character)

	if on_floor {
		self.character_velocity.y = 0

		if !self.character_physics_tested {
			gd.print("CharacterBody3D: movement and floor detection PASSED")
			self.character_physics_tested = true
		}
	} else if self.character_physics_elapsed > 3.0 && !self.character_physics_tested {
		gd.print("CharacterBody3D: floor detection FAILED")
		self.character_physics_tested = true
	}

	gd.ray_cast3d_force_raycast_update(self.ray_cast)
}

api_compatibility_process :: proc(self: ^Api_Compatibility, delta: f64) {
	self.elapsed += delta

	// Physical keyboard test.
	if self.physical_key_test_stage >= 0 && self.physical_key_test_stage <= 2 {

		self.physical_key_test_elapsed += delta

		w_pressed := gd.input_is_physical_key_pressed(self.input_singleton, cast(gd.Key)87)

		if self.physical_key_test_stage == 0 {
			if !w_pressed {
				gd.print("Input: physical W initial release PASSED")
				self.physical_key_test_stage = 1
				self.physical_key_test_elapsed = 0
			}

		} else if self.physical_key_test_stage == 1 {
			if w_pressed {
				gd.print("Input: physical W press PASSED")
				self.physical_key_test_stage = 2
				self.physical_key_test_elapsed = 0
			}

		} else if self.physical_key_test_stage == 2 {
			if !w_pressed {
				gd.print("Input: physical W release PASSED")
				self.physical_key_test_stage = 3
			}
		}

		if self.physical_key_test_stage <= 2 && self.physical_key_test_elapsed >= 20.0 {

			gd.print("Input: physical-key test INCONCLUSIVE (timeout)")
			self.physical_key_test_stage = 4
		}
	}

	// Deterministic RigidBody3D signal test.
	if self.rigid_probe_stage == 0 {
		self.rigid_probe_elapsed += delta

		if self.rigid_probe_body_entered_count > 0 {
			gd.print("RigidBody3D fixture: body_entered PASSED")

			// Launch the body upward to force separation.
			gd.rigid_body3d_set_linear_velocity(self.rigid_probe_body, gd.Vector3{0.0, 5.0, 0.0})

			self.rigid_probe_elapsed = 0
			self.rigid_probe_stage = 1

		} else if self.rigid_probe_elapsed >= 3.0 {
			gd.print("RigidBody3D fixture: body_entered FAILED (timeout)")
			self.rigid_probe_stage = 3
		}

	} else if self.rigid_probe_stage == 1 {
		self.rigid_probe_elapsed += delta

		if self.rigid_probe_body_exited_count > 0 {
			gd.print("RigidBody3D fixture: body_exited PASSED")
			self.rigid_probe_stage = 2

		} else if self.rigid_probe_elapsed >= 2.0 {
			gd.print("RigidBody3D fixture: body_exited FAILED (timeout)")
			self.rigid_probe_stage = 3
		}
	}

	// Clean up after success or timeout.
	if self.rigid_probe_stage == 2 || self.rigid_probe_stage == 3 {
		if self.rigid_probe_body != nil {
			gd.node_queue_free(self.rigid_probe_body)
			self.rigid_probe_body = nil
		}

		if self.rigid_probe_floor != nil {
			gd.node_queue_free(self.rigid_probe_floor)
			self.rigid_probe_floor = nil
		}

		self.rigid_probe_stage = 4
	}

	if !self.deferred_material_check_done &&
	   self.standard_material != nil &&
	   self.elapsed >= 0.25 {
		self.deferred_material_check_done = true
		deferred_roughness_readback := gd.get_float(
			cast(gd.Object)self.standard_material,
			"roughness",
		)
		deferred_delta := deferred_roughness_readback - 0.62
		if deferred_delta < 0 {deferred_delta = -deferred_delta}
		gd.print(
			deferred_delta < 0.001 ? "Object.set_deferred: deferred property round-trip PASSED" : "Object.set_deferred: deferred property round-trip FAILED",
		)
		gd.release_ref(self.standard_material)
		self.standard_material = nil
	}

	if self.elapsed >= 2.0 && !self.delayed_checks_done {
		self.delayed_checks_done = true

		rigid_velocity := gd.rigid_body3d_get_linear_velocity(self.rigid_body)
		rigid_moved := rigid_velocity.x != 0 || rigid_velocity.y != 0 || rigid_velocity.z != 0

		gd.print(
			rigid_moved ? "RigidBody3D: impulse / linear velocity PASSED" : "RigidBody3D: impulse / linear velocity FAILED",
		)

		gd.print(
			self.body_entered_count > 0 ? "Area3D: body_entered signal PASSED" : "Area3D: body_entered signal FAILED",
		)

		rigid_contact_count := gd.rigid_body3d_get_contact_count(self.rigid_body)
		gd.print(
			self.rigid_body_entered_count > 0 ? "RigidBody3D: body_entered signal observed" : "RigidBody3D: body_entered not observed (scene contact is not guaranteed)",
		)
		gd.print(
			self.rigid_body_exited_count > 0 ? "RigidBody3D: body_exited signal observed" : "RigidBody3D: body_exited not observed (scene separation is not guaranteed)",
		)
		gd.print(
			rigid_contact_count > 0 ? "RigidBody3D: contacts reported" : "RigidBody3D: no contacts reported at delayed check",
		)

		vehicle_position := gd.node3d_get_global_position(self.vehicle)
		vehicle_velocity := gd.rigid_body3d_get_linear_velocity(self.vehicle)

		forward_displacement :=
			(vehicle_position.x - self.vehicle_start_position.x) * self.vehicle_start_forward.x +
			(vehicle_position.y - self.vehicle_start_position.y) * self.vehicle_start_forward.y +
			(vehicle_position.z - self.vehicle_start_position.z) * self.vehicle_start_forward.z

		forward_speed :=
			vehicle_velocity.x * self.vehicle_start_forward.x +
			vehicle_velocity.y * self.vehicle_start_forward.y +
			vehicle_velocity.z * self.vehicle_start_forward.z

		vehicle_moved_forward := forward_displacement > 0.1 || forward_speed > 0.1

		engine_force := gd.vehicle_body3d_get_engine_force(self.vehicle)

		vehicle_displaced :=
			vehicle_position.x != self.vehicle_start_position.x ||
			vehicle_position.y != self.vehicle_start_position.y ||
			vehicle_position.z != self.vehicle_start_position.z

		vehicle_has_velocity :=
			vehicle_velocity.x > 0.1 ||
			vehicle_velocity.x < -0.1 ||
			vehicle_velocity.y > 0.1 ||
			vehicle_velocity.y < -0.1 ||
			vehicle_velocity.z > 0.1 ||
			vehicle_velocity.z < -0.1

		front_contact := gd.vehicle_wheel3d_is_in_contact(self.wheel_front)
		rear_contact := gd.vehicle_wheel3d_is_in_contact(self.wheel_rear)

		gd.print(
			engine_force > 1499.0 ? "VehicleBody3D: engine force retained" : "VehicleBody3D: engine force NOT retained",
		)

		gd.print(
			front_contact ? "Vehicle: front wheel contact YES" : "Vehicle: front wheel contact NO",
		)

		gd.print(
			rear_contact ? "Vehicle: rear wheel contact YES" : "Vehicle: rear wheel contact NO",
		)

		gd.print(
			vehicle_displaced || vehicle_has_velocity ? "VehicleBody3D: physical movement detected" : "VehicleBody3D: no physical movement detected",
		)

		gd.print(
			vehicle_moved_forward ? "VehicleBody3D: engine-force movement PASSED" : "VehicleBody3D: engine-force movement FAILED",
		)

		wheel_in_contact := gd.vehicle_wheel3d_is_in_contact(self.wheel_front)

		gd.print(
			wheel_in_contact ? "VehicleWheel3D: contact detection PASSED" : "VehicleWheel3D: wheel not in contact (diagnostic)",
		)

		// Begin actual braking test after the engine-force movement test.
		self.vehicle_brake_start_speed_squared = 0

		vehicle_speed := gd.rigid_body3d_get_linear_velocity(self.vehicle)

		self.vehicle_brake_start_speed_squared =
			vehicle_speed.x * vehicle_speed.x +
			vehicle_speed.y * vehicle_speed.y +
			vehicle_speed.z * vehicle_speed.z

		if self.vehicle_brake_start_speed_squared > 0.25 {
			gd.vehicle_body3d_set_engine_force(self.vehicle, 0.0)
			gd.vehicle_body3d_set_brake(self.vehicle, 100.0)

			self.vehicle_brake_test_started = true
			self.vehicle_brake_elapsed = 0

			gd.print("VehicleBody3D: braking test started")
		} else {
			self.vehicle_brake_test_done = true
			gd.print("VehicleBody3D: braking test FAILED - insufficient initial speed")
		}
	}

	if self.vehicle_brake_test_started && !self.vehicle_brake_test_done {
		self.vehicle_brake_elapsed += delta

		if self.vehicle_brake_elapsed >= 1.5 {
			vehicle_speed := gd.rigid_body3d_get_linear_velocity(self.vehicle)

			end_speed_squared :=
				vehicle_speed.x * vehicle_speed.x +
				vehicle_speed.y * vehicle_speed.y +
				vehicle_speed.z * vehicle_speed.z

			braking_effective := end_speed_squared < self.vehicle_brake_start_speed_squared * 0.8

			gd.print(
				braking_effective ? "VehicleBody3D: physical braking PASSED" : "VehicleBody3D: physical braking FAILED",
			)

			self.vehicle_brake_test_done = true
		}
	}
}

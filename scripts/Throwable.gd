extends RigidBody3D
# Thrown gear: Frag (fused), Molotov (bursts into fire on impact), Noisemaker
# (beeps loudly to lure the dead, then pops).

class_name Throwable

var kind := "frag"
var owner_node: Node = null
var t := 0.0
var landed := false
var _beep_t := 0.0
var _led: MeshInstance3D = null

func _ready() -> void:
	collision_layer = 16
	collision_mask = 1 | 2 | 32
	mass = 0.6
	continuous_cd = true
	contact_monitor = true
	max_contacts_reported = 2
	var cs := CollisionShape3D.new()
	var sh := SphereShape3D.new()
	sh.radius = 0.07
	cs.shape = sh
	add_child(cs)
	# the same scavenged models the player holds, a little oversized so they read in flight
	var model := Viewmodels.world_item(kind if kind in ["frag", "molotov", "noisemaker"] else "frag")
	model.scale = Vector3.ONE * 1.35
	add_child(model)
	if kind != "frag" and kind != "molotov":
		_led = Viewmodels.box(self, Vector3(0.016, 0.016, 0.016), Vector3(0.027, 0.034, 0.04), Viewmodels.mat("led", Color(1, 0.1, 0.1), 0.0, 0.5, 5.0))
	body_entered.connect(_on_body)

func _physics_process(delta: float) -> void:
	t += delta
	match kind:
		"frag":
			if t >= 2.3:
				Combat.explode(global_position + Vector3(0, 0.2, 0), 7.5, 150.0, owner_node)
				queue_free()
		"molotov":
			if t > 6.0:
				_burst()
		"noisemaker":
			if landed:
				_beep_t -= delta
				if _beep_t <= 0.0:
					_beep_t = 0.45
					SFX.play_3d("beep", global_position, 2.0, 1.0, 70.0)
					Hearing.emit_noise(global_position, 55.0, "lure", false)
					if _led != null:
						_led.visible = not _led.visible
				if t >= 7.5:
					Combat.explode(global_position + Vector3(0, 0.2, 0), 4.5, 90.0, owner_node, {"small": true})
					queue_free()

func _on_body(_b: Node) -> void:
	if kind == "molotov" and t > 0.04:
		_burst()
		return
	if not landed:
		landed = true
		SFX.play_3d("hit_metal", global_position, -14.0, 0.7, 25.0)

func _burst() -> void:
	if is_queued_for_deletion():
		return
	SFX.play_3d("glass", global_position, -2.0, 1.0, 50.0)
	Combat.fire_zone(global_position, 3.8, 8.0, owner_node)
	queue_free()

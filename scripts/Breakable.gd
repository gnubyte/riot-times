class_name Breakable
extends StaticBody3D
# Something in a building you can smash: window glass (one hit, or sprint through
# it), vent grates (a few hits; they hide crawlspaces) and boarded doors/windows
# (melee or a few shots). The visual is one instance in a shared MultiMesh owned by
# the WorldBuilder, so a thousand windows still cost a handful of draw calls.
# Glass sits on its own physics layer (128) so monsters can see through it.

const LAYER_GLASS := 128

var kind := "glass"          # glass | grate | boards
var hp := 1.0
var size := Vector3.ONE
var mm: MultiMesh = null
var idx := -1
var broken := false

func setup(k: String, sz: Vector3) -> Breakable:
	kind = k
	size = sz
	match k:
		"glass": hp = 1.0
		"grate": hp = 35.0
		"boards": hp = 70.0
	collision_layer = LAYER_GLASS if k == "glass" else 2
	collision_mask = 0
	add_to_group("breakable")
	if k == "grate":
		add_to_group("metal")
	var cs := CollisionShape3D.new()
	var bs := BoxShape3D.new()
	bs.size = sz
	cs.shape = bs
	add_child(cs)
	return self

func take_hit(info: Dictionary) -> void:
	if broken:
		return
	var dmg := float(info.get("dmg", 10.0))
	if info.get("melee", false):
		dmg *= 2.0
	if info.get("explosive", false):
		dmg *= 4.0
	hp -= dmg
	if hp <= 0.0:
		shatter(info.get("dir", Vector3.ZERO))
	elif kind != "glass":
		SFX.play_3d("hit_metal" if kind == "grate" else "thunk", global_position, -6.0, randf_range(0.9, 1.1), 30.0)

func shatter(dir := Vector3.ZERO) -> void:
	if broken:
		return
	broken = true
	if mm != null and idx >= 0:
		mm.set_instance_transform(idx, Transform3D(Basis.from_scale(Vector3.ONE * 0.001), Vector3(0, -500, 0)))
	var w := Combat.world()
	var p := global_position
	match kind:
		"glass":
			SFX.play_3d("glass", p, -2.0, randf_range(0.9, 1.15), 60.0)
			if w != null and not Combat.low_fx():
				Combat._burst(w, p, (dir if dir.length() > 0.1 else Vector3.DOWN) + Vector3.DOWN * 0.3, Color(0.75, 0.9, 1.0, 0.9), 26, 4.5, 0.06, 1.2, -14.0, 70.0)
			Hearing.emit_noise(p, 16.0, "glass")
		"grate":
			SFX.play_3d("hit_metal", p, 0.0, 0.7, 40.0)
			SFX.play_3d("slam", p, -8.0, 1.5, 40.0)
			Hearing.emit_noise(p, 9.0, "grate")
		"boards":
			SFX.play_3d("crash", p, -6.0, 1.3, 50.0)
			if w != null and not Combat.low_fx():
				Combat._burst(w, p, Vector3.UP, Color(0.45, 0.33, 0.22), 18, 3.5, 0.1, 1.0, -12.0, 80.0)
			Hearing.emit_noise(p, 12.0, "boards")
	collision_layer = 0
	queue_free()

# Every breakable within `radius` of an explosion goes.
static func blast(tree: SceneTree, pos: Vector3, radius: float) -> void:
	for n in tree.get_nodes_in_group("breakable"):
		var bk := n as Breakable
		if bk != null and not bk.broken and bk.global_position.distance_to(pos) < radius + 0.5:
			bk.shatter((bk.global_position - pos).normalized())

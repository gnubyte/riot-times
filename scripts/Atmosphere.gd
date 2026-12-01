class_name Atmosphere
extends Node3D
# Mood layer over the open world: falling ash and drifting spores around the player,
# distant smoke columns rising from burning ruins, and dry lightning inside the
# sickly overcast (sky flash + rolling thunder).

var world: World
var _ash: GPUParticles3D
var _spores: GPUParticles3D
var _dust: GPUParticles3D
var _dust_col := Color(0.7, 0.64, 0.5, 0.075)
var _flash := 0.0
var _next_strike := 12.0
var _thunder_t := -1.0
var _rng := RandomNumberGenerator.new()

func setup(w: World) -> void:
	world = w
	_rng.randomize()
	if Combat.low_fx():
		return
	_ash = _field(Color(0.6, 0.57, 0.5, 0.65), 900, 0.07, Vector3(0, -0.5, 0), 9.0, false)
	_spores = _field(Color(0.66, 0.95, 0.34, 0.85), 70, 0.05, Vector3(0, 0.05, 0), 12.0, true)
	_dust = _wisps()
	_ground_haze()

# Ground haze: a fog volume that rides along under the camera, thick at the ground and
# thinning with height (FogMaterial height falloff), so low ground and the river stay
# hazy while the rooftops are clear. Only rendered with volumetric fog (high quality).
var _haze: FogVolume = null
var _haze_mat: FogMaterial = null
func _ground_haze() -> void:
	_haze = FogVolume.new()
	_haze.shape = RenderingServer.FOG_VOLUME_SHAPE_BOX
	_haze.size = Vector3(230, 36, 230)
	_haze_mat = FogMaterial.new()
	_haze_mat.density = 0.006
	_haze_mat.albedo = Color(0.8, 0.78, 0.66)
	_haze_mat.height_falloff = 0.22
	_haze_mat.edge_fade = 0.5
	_haze.material = _haze_mat
	add_child(_haze)

# Dust blowing through at ankle-to-chest height: a few big, barely-there sheets.
func _wisps() -> GPUParticles3D:
	var p := GPUParticles3D.new()
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(30, 1.1, 30)
	pm.direction = Vector3(1, 0.02, 0.4)
	pm.spread = 14.0
	pm.initial_velocity_min = 1.2
	pm.initial_velocity_max = 3.2
	pm.gravity = Vector3.ZERO
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.35
	pm.turbulence_noise_scale = 7.0
	pm.scale_min = 0.7
	pm.scale_max = 1.6
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	pm.color = _dust_col
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0))
	ramp.add_point(0.3, Color(1, 1, 1, 1))
	ramp.add_point(0.7, Color(1, 1, 1, 1))
	ramp.set_color(ramp.get_point_count() - 1, Color(1, 1, 1, 0))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	p.process_material = pm
	p.draw_pass_1 = Proc.particle_quad(Proc.particle_soft(Color(1, 1, 1, 1)), false, 5.0)
	p.amount = 34
	p.lifetime = 11.0
	p.preprocess = 11.0
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-40, -8, -40), Vector3(80, 16, 80))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(p)
	return p

func _field(col: Color, amount: int, size: float, grav: Vector3, life: float, glow: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	pm.emission_box_extents = Vector3(22, 9, 22)
	pm.direction = Vector3(1, -0.2, 0.4)
	pm.spread = 40.0
	pm.initial_velocity_min = 0.2
	pm.initial_velocity_max = 0.9
	pm.gravity = grav
	pm.turbulence_enabled = true
	pm.turbulence_noise_strength = 0.6
	pm.turbulence_noise_scale = 4.0
	pm.scale_min = 0.5
	pm.scale_max = 1.3
	pm.color = col
	var ramp := Gradient.new()
	ramp.set_color(0, Color(1, 1, 1, 0))
	ramp.add_point(0.15, Color(1, 1, 1, 1))
	ramp.add_point(0.85, Color(1, 1, 1, 1))
	ramp.set_color(ramp.get_point_count() - 1, Color(1, 1, 1, 0))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	p.process_material = pm
	var q := Proc.particle_quad(Proc.particle_soft(Color(1, 1, 1, 1)), false, size)
	var qm := q.material as StandardMaterial3D
	if glow:
		qm.emission_enabled = true
		qm.emission = Color(0.6, 1.0, 0.3)
		qm.emission_energy_multiplier = 2.0
	p.draw_pass_1 = q
	p.amount = amount
	p.lifetime = life
	p.preprocess = life
	p.local_coords = false
	p.visibility_aabb = AABB(Vector3(-30, -15, -30), Vector3(60, 30, 60))
	add_child(p)
	return p

# Tall, slow smoke column over a burning ruin; visible from across the map.
func smoke_column(pos: Vector3, height := 40.0, dark := true) -> void:
	if Combat.low_fx():
		return
	var p := GPUParticles3D.new()
	var pm := ParticleProcessMaterial.new()
	pm.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	pm.emission_sphere_radius = 1.5
	pm.direction = Vector3.UP
	pm.spread = 8.0
	pm.initial_velocity_min = height / 14.0
	pm.initial_velocity_max = height / 10.0
	pm.gravity = Vector3(0.6, 0.0, 0.25)
	pm.damping_min = 0.2
	pm.damping_max = 0.4
	pm.scale_min = 0.8
	pm.scale_max = 1.3
	var sc := Curve.new()
	sc.max_value = 3.0
	sc.add_point(Vector2(0, 0.5))
	sc.add_point(Vector2(1, 3.0))
	var sct := CurveTexture.new()
	sct.curve = sc
	pm.scale_curve = sct
	pm.angle_min = 0.0
	pm.angle_max = 360.0
	var c0 := Color(0.06, 0.06, 0.055, 1.0) if dark else Color(0.45, 0.5, 0.35, 0.8)
	var ramp := Gradient.new()
	ramp.set_color(0, Color(0.5, 0.25, 0.1, 0.0))
	ramp.add_point(0.05, c0)
	ramp.add_point(0.6, Color(c0.r * 1.3, c0.g * 1.3, c0.b * 1.3, 0.85))
	ramp.set_color(ramp.get_point_count() - 1, Color(c0.r * 1.6, c0.g * 1.6, c0.b * 1.5, 0.0))
	var rt := GradientTexture1D.new()
	rt.gradient = ramp
	pm.color_ramp = rt
	p.process_material = pm
	var q := Proc.particle_quad(Proc.particle_soft(Color(1, 1, 1, 1)), false, height * 0.28)
	(q.material as StandardMaterial3D).shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	p.draw_pass_1 = q
	p.amount = 64
	p.lifetime = 14.0
	p.preprocess = 14.0
	p.visibility_aabb = AABB(Vector3(-40, -5, -40), Vector3(80, height * 1.8, 80))
	p.position = pos
	add_child(p)

func _process(delta: float) -> void:
	if world == null:
		return
	var cam := get_viewport().get_camera_3d()
	var under := world._under_k > 0.5
	if cam != null:
		for f in [_ash, _spores]:
			if f != null:
				(f as GPUParticles3D).global_position = cam.global_position
				(f as GPUParticles3D).emitting = not under
		if _dust != null:
			# hugs the ground under the camera; unlit, so it dims with the daylight
			var cp := cam.global_position
			_dust.global_position = Vector3(cp.x, minf(cp.y, world.ground_y(cp.x, cp.z) + 1.3), cp.z)
			_dust.emitting = not under
			var k := lerpf(0.06, 1.0, world.daylight())
			(_dust.process_material as ParticleProcessMaterial).color = Color(_dust_col.r * k, _dust_col.g * k, _dust_col.b * k, _dust_col.a)
		if _haze != null:
			# full density below the volume's centre: park that a little under the
			# terrain at the camera, so eye height sits in the thinning part
			var hp := cam.global_position
			_haze.global_position = Vector3(hp.x, world.ground_y(hp.x, hp.z) - 2.5, hp.z)
			_haze.visible = not under
			var t := GameData.time_of_day()
			var mist := exp(-pow((t - 6.9) / 1.3, 2.0)) * 2.2 + exp(-pow((t - 19.9) / 1.4, 2.0)) * 1.2 + (0.9 if t < 5.0 or t > 21.0 else 0.0)
			_haze_mat.density = 0.005 * (1.0 + mist)
			_haze_mat.albedo = Color(0.82, 0.8, 0.68).lerp(Color(0.5, 0.56, 0.56), clampf(1.0 - world.daylight(), 0.0, 1.0))
	# dry lightning
	_next_strike -= delta
	if _next_strike <= 0.0 and not under:
		_next_strike = _rng.randf_range(10.0, 32.0) * (0.6 if GameData.is_night() else 1.0)
		_flash = _rng.randf_range(0.7, 1.0)
		_thunder_t = _rng.randf_range(0.8, 3.0)
		var a := _rng.randf() * TAU
		world.sky_mat.set_shader_parameter("flash_dir", Vector2(cos(a), sin(a)) * _rng.randf_range(0.5, 1.6))
	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 2.2)
		# double-pulse flicker
		var f := _flash * (0.6 + 0.4 * sin(_flash * 40.0))
		world.sky_mat.set_shader_parameter("flash", f)
		world.env.ambient_light_energy += f * 0.6
	if _thunder_t > 0.0:
		_thunder_t -= delta
		if _thunder_t <= 0.0:
			SFX.play("explosion", -20.0, 0.32)

extends SceneTree
# DEV ONLY: prints the level of every synthesized sound in SFX.gd as JSON, so generated samples
# can be matched to the loudness the in-game volume_db values were tuned against.
#   Godot_console.exe --headless --path . --script res://tools/measure_synth.gd > tools/synth_levels.json

func _init() -> void:
	var sfx = load("res://scripts/SFX.gd").new()
	var names: Array = sfx.ALL + sfx.LOOPS + ["psycho_laugh", "mech_step", "mech_servo", "freeze_crack", "eye_beam", "rocket"]
	var out := {}
	for n in names:
		var w: AudioStreamWAV = sfx._synth(n)
		var d: PackedByteArray = w.data
		var count := d.size() / 2
		var peak := 0.0
		var vals := PackedFloat32Array()
		vals.resize(count)
		for i in count:
			var v := float(d.decode_s16(i * 2)) / 32768.0
			vals[i] = v
			peak = maxf(peak, absf(v))
		# RMS over the part that is actually sounding (above -40 dB of the peak)
		var gate := peak * 0.01
		var acc := 0.0
		var n_on := 0
		for v in vals:
			if absf(v) > gate:
				acc += v * v
				n_on += 1
		var rms := sqrt(acc / maxf(1.0, float(n_on)))
		out[n] = {"peak": peak, "rms": rms, "seconds": float(count) / float(w.mix_rate)}
	sfx.free()
	print(JSON.stringify(out))
	quit()

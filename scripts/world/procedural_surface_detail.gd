class_name ProceduralSurfaceDetail
extends RefCounted

const TEX_SIZE: int = 256

static var _industrial_grain_tex: ImageTexture = null
static var _water_ripple_tex: ImageTexture = null


static func get_industrial_grain_texture() -> ImageTexture:
	if _industrial_grain_tex != null:
		return _industrial_grain_tex

	var img := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_L8)
	var rng := RandomNumberGenerator.new()
	rng.seed = 202607

	# Low-frequency subtle brushed paint / seam grid + soft grain (256x256 seamless)
	for y: int in range(TEX_SIZE):
		var v: float = float(y) / float(TEX_SIZE)
		var seam_y: float = 1.0 if (y % 64 == 0 or y % 64 == 63) else 0.0
		for x: int in range(TEX_SIZE):
			var u: float = float(x) / float(TEX_SIZE)
			var seam_x: float = 1.0 if (x % 64 == 0 or x % 64 == 63) else 0.0
			var seam: float = maxf(seam_x, seam_y)
			var wave_a: float = sin(u * TAU * 3.0 + v * TAU * 1.0) * 0.5 + 0.5
			var wave_b: float = cos(u * TAU * 7.0 - v * TAU * 5.0) * 0.5 + 0.5
			var grain: float = rng.randf_range(-0.07, 0.07)
			var brushed: float = sin(u * TAU * 16.0) * 0.03
			var val: float = 0.50 + (wave_a - 0.5) * 0.14 + (wave_b - 0.5) * 0.09 + grain + brushed - seam * 0.16
			img.set_pixel(x, y, Color(clampf(val, 0.15, 0.92), 0.0, 0.0, 1.0))

	img.generate_mipmaps()
	_industrial_grain_tex = ImageTexture.create_from_image(img)
	return _industrial_grain_tex


static func get_water_ripple_texture() -> ImageTexture:
	if _water_ripple_tex != null:
		return _water_ripple_tex

	var img := Image.create(TEX_SIZE, TEX_SIZE, false, Image.FORMAT_L8)
	for y: int in range(TEX_SIZE):
		var v: float = float(y) / float(TEX_SIZE)
		for x: int in range(TEX_SIZE):
			var u: float = float(x) / float(TEX_SIZE)
			var r1: float = sin(u * TAU * 4.0 + sin(v * TAU * 3.0) * 0.8)
			var r2: float = cos(v * TAU * 5.0 + cos(u * TAU * 2.0) * 0.7)
			var val: float = 0.5 + (r1 * 0.22 + r2 * 0.22)
			img.set_pixel(x, y, Color(clampf(val, 0.1, 0.95), 0.0, 0.0, 1.0))

	img.generate_mipmaps()
	_water_ripple_tex = ImageTexture.create_from_image(img)
	return _water_ripple_tex

extends RefCounted
## 账号头像使用固定尺寸的 RGBA 像素数据。原图只在本机解码。

const SIDE := 48
const PIXEL_BYTES := SIDE * SIDE * 4
const ENCODED_SIZE := PIXEL_BYTES * 4 / 3
const MAX_FILE_BYTES := 8 * 1024 * 1024
const MAX_IMAGE_SIDE := 4096


static func from_file(path: String) -> String:
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() > MAX_FILE_BYTES:
		return ""
	file.close()
	var image := Image.load_from_file(path)
	if image == null or image.is_empty() or image.get_width() > MAX_IMAGE_SIDE or image.get_height() > MAX_IMAGE_SIDE:
		return ""
	var side := mini(image.get_width(), image.get_height())
	var offset := (image.get_size() - Vector2i(side, side)) / 2
	var square := image.get_region(Rect2i(offset, Vector2i(side, side)))
	square.convert(Image.FORMAT_RGBA8)
	square.resize(SIDE, SIDE, Image.INTERPOLATE_LANCZOS)
	return Marshalls.raw_to_base64(square.get_data())


static func pixels(data: String) -> PackedByteArray:
	if data.length() != ENCODED_SIZE:
		return PackedByteArray()
	var decoded := Marshalls.base64_to_raw(data)
	if decoded.size() != PIXEL_BYTES or Marshalls.raw_to_base64(decoded) != data:
		return PackedByteArray()
	return decoded


static func texture(data: String) -> Texture2D:
	var decoded := pixels(data)
	if decoded.is_empty():
		return null
	return ImageTexture.create_from_image(Image.create_from_data(SIDE, SIDE, false, Image.FORMAT_RGBA8, decoded))

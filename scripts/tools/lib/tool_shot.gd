class_name ToolShot
extends RefCounted

## Pictures a tool saves for someone to look at. Always enlarged by whole numbers
## with NEAREST: at 1:1 a tile that sits 8 px too low is a couple of screen pixels
## and easy to talk yourself out of, and a smooth upscale averages it away.


static func upscaled(img: Image, times: int) -> Image:
	var big := img.duplicate() as Image
	big.resize(img.get_width() * times, img.get_height() * times, Image.INTERPOLATE_NEAREST)
	return big


static func centre(img: Image, size: Vector2i) -> Image:
	return img.get_region(Rect2i((img.get_size() - size) / 2, size))

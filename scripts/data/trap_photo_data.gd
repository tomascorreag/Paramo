class_name TrapPhotoData
extends PhotoData

## One real camera-trap photograph of an animal (AnimalData.trap_photos).

## Where the animal is, as fractions of the picture (0..1). The player's own box is compared
## with it (match_of), so author it close round the whole animal.
@export var subject: Rect2 = Rect2()
## Taken in daylight, in colour; off = an infrared night frame. A trap only shows a picture
## from its own half of the day (CameraTrap.photo_for).
@export var daylight: bool = false


## Whether `at`, in fractions of the picture, is on the animal.
func hits(at: Vector2) -> bool:
	return subject.has_point(at)


## How well `box`, in fractions of the picture, fits the animal: the ground both boxes cover
## over the ground either does (intersection over union, what image annotation is scored by).
## 1 = the same box; one twice as wide and twice as high, or half, is 0.25.
func match_of(box: Rect2) -> float:
	var both: float = subject.intersection(box).get_area()
	return both / maxf(subject.get_area() + box.get_area() - both, 0.000001)

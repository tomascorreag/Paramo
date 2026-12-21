class_name TrapPhotoData
extends Resource

## One real camera-trap photograph of a species (AnimalSpeciesData.trap_photos).
## The credit travels with the texture because the open licence that lets the
## photograph ship (CC BY) is conditional on it being shown.

@export var texture: Texture2D
## Photographer and licence, as printed under the picture. A proper noun, so it
## is literal text and not a translation key.
@export var credit: String = ""

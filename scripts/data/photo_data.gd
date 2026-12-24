@tool
class_name PhotoData
extends Resource

## A photograph and who took it. Provenance is in THIRD-PARTY-NOTICES.md.

## By path, so that the photographs are not all loaded with the species that has them.
@export_file("*.png") var file: String = ""
## Named on the pause menu's credits page. A CC BY picture may not ship without one.
@export var credit: PhotoCredit = null

## The picture, from disk unless somebody is still showing it: keep it while you need it.
var texture: Texture2D:
	get:
		return load(file) as Texture2D if file != "" else null

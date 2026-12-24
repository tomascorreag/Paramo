@tool
class_name PhotoCredit
extends Resource

## Who took one or more photographs (PhotoData.credit), under which licence, and where the
## original is. The credits page in the pause menu prints every one the game ships
## (PauseMenu.photo_credits). Full provenance is in THIRD-PARTY-NOTICES.md.
##
## Proper nouns, so literal text and not translation keys.

@export var author: String = ""
## A key of LICENCE_URLS.
@export var licence: String = ""
## The site the original is on, and its page there.
@export var source: String = ""
@export var source_url: String = ""

const LICENCE_URLS: Dictionary[String, String] = {
	"CC BY 4.0": "https://creativecommons.org/licenses/by/4.0/",
	"CC0 1.0": "https://creativecommons.org/publicdomain/zero/1.0/",
}


func licence_url() -> String:
	return LICENCE_URLS.get(licence, "")

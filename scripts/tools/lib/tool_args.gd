class_name ToolArgs
extends RefCounted

## The command line of a `--script` tool: everything after `--`. A tool asks for
## each option by name and hands over its default, whose type decides how the text
## is read:
##
##   _frames = ToolArgs.value("--frames", _frames)
##   _full = ToolArgs.has("--full")
##   _out_dir = ToolArgs.out_dir(_out_dir)
##
## Tools that take bare positional arguments read OS.get_cmdline_user_args().


static func has(flag: String) -> bool:
	return flag in OS.get_cmdline_user_args()


## The text after `flag`, as the type of `default`; `default` when the flag is
## absent or is the last word on the line.
static func value(flag: String, default: Variant) -> Variant:
	var argv := OS.get_cmdline_user_args()
	var i: int = argv.find(flag)
	if i < 0 or i + 1 >= argv.size():
		return default
	return type_convert(argv[i + 1], typeof(default))


## Where a tool writes: `--out`, or `default`. Created if missing, because
## Image.save_png fails without a word when it is; always ends in "/".
static func out_dir(default: String) -> String:
	var dir: String = value("--out", default)
	if not dir.ends_with("/"):
		dir += "/"
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(dir))
	return dir

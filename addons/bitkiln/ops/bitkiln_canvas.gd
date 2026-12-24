@tool
@icon("res://addons/bitkiln/icons/op.svg")
class_name BitKilnCanvas
extends BitKilnOp
## Changes the canvas size: adds transparent space or crops, on every frame or on the whole
## sheet. Give the new size and where the old image sits in it ([member anchor]), how much
## to add or cut on each edge (negative cuts), or the region to keep.
##
## On the whole sheet, cropping to a region that lines up with the frame grid keeps the
## frames that are inside it: cut rows 2–3 out of a 4-row sheet and they stay a 2-row sheet.
## To turn a sheet into several files instead, use a [BitKilnSplit].

enum Scope {
	FRAMES, ## Every frame gets the new size; the frames stay in their grid.
	SHEET, ## The whole image gets the new size.
}
enum Resize {
	SIZE, ## A new [member size], with the old image placed by [member anchor].
	EDGES, ## Pixels added (positive) or cut off (negative) on each edge.
	REGION, ## Keep [member region]; parts of it outside the image become transparent.
}

## What gets resized.
@export var scope := Scope.FRAMES
## How the new size is given.
@export var resize := Resize.SIZE:
	set(value):
		resize = value
		notify_property_list_changed()
## The new size, in pixels.
@export var size := Vector2i(32, 32):
	set(value):
		size = value.maxi(1)
## Where the old image sits in the new size: (0, 0) top left, (0.5, 0.5) centered, (0.5, 1)
## bottom middle (growing upward, cropping from the top).
@export var anchor := Vector2(0.5, 0.5)
## Pixels added on the left; negative cuts them off.
@export_range(-256, 256, 1, "or_less", "or_greater", "suffix:px") var left := 0
## Pixels added at the top; negative cuts them off.
@export_range(-256, 256, 1, "or_less", "or_greater", "suffix:px") var top := 0
## Pixels added on the right; negative cuts them off.
@export_range(-256, 256, 1, "or_less", "or_greater", "suffix:px") var right := 0
## Pixels added at the bottom; negative cuts them off.
@export_range(-256, 256, 1, "or_less", "or_greater", "suffix:px") var bottom := 0
## The part to keep, in pixels of a frame (or of the sheet, with Scope on Sheet).
@export var region := Rect2i(0, 0, 16, 16)


func _validate_property(property: Dictionary) -> void:
	var uses := {
		"size": Resize.SIZE, "anchor": Resize.SIZE, "region": Resize.REGION,
		"left": Resize.EDGES, "top": Resize.EDGES, "right": Resize.EDGES, "bottom": Resize.EDGES,
	}
	if uses.has(property.name) and uses[property.name] != resize:
		property.usage = PROPERTY_USAGE_STORAGE


func _apply(context: BitKilnContext) -> void:
	var whole := scope == Scope.SHEET and context.frames != Vector2i.ONE
	var old := Vector2i(context.width, context.height) if whole else context.frame_size
	var rect := new_rect(old)
	if rect.size.x < 1 or rect.size.y < 1:
		context.warn("Canvas: the new size would be %dx%d." % [rect.size.x, rect.size.y])
		return
	if not whole:
		context.remap_frames(rect.size, -rect.position)
		return
	# Whole sheet: keep the frame grid when the new edges fall on frame edges.
	var frame := context.frame_size
	var aligned := rect.position.x % frame.x == 0 and rect.position.y % frame.y == 0 \
		and rect.size.x % frame.x == 0 and rect.size.y % frame.y == 0
	var result := context.cut(rect, rect.size / frame if aligned else Vector2i.ONE)
	context.layers = result.layers
	context.frames = result.frames
	context.meta = result.meta
	if not aligned:
		context.reset_source_mapping()


## The new canvas as a rectangle in the old one's pixels, for an old canvas of
## [param old] pixels: its position is where the new top-left corner lies.
func new_rect(old: Vector2i) -> Rect2i:
	match resize:
		Resize.EDGES:
			return Rect2i(-left, -top, old.x + left + right, old.y + top + bottom)
		Resize.REGION:
			return region
	return Rect2i(-Vector2i((Vector2(size - old) * anchor).floor()), size)

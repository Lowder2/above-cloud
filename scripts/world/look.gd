extends Resource
## How the finished picture is graded: its colors and its exposure. Looks are kept in looks/ and
## edited in the inspector. A stage names one, and a scene or a mission can replace it.

@export var title := ""

@export_group("Color")
## Made by assets/luts/source/bake.py, which also converts .cube files. Without one the colors stay.
@export var lut: Texture3D
@export_range(0.0, 1.0, 0.01) var strength := 1.0
## Share of the strength that is left once the sun is down. Lower keeps sunsets and nights as they are.
@export_range(0.0, 1.0, 0.01) var after_dark := 1.0

@export_group("Exposure")
## Brightens or darkens everything, in stops. One stop doubles the light.
@export_range(-2.0, 2.0, 0.05) var exposure := 0.0
## The most that auto exposure may brighten a dark view, in stops. 0 turns that off.
@export_range(0.0, 2.0, 0.05) var brighten := 0.6
## The most that it may darken a bright view.
@export_range(0.0, 2.0, 0.05) var darken := 0.6

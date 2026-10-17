class_name MirrorScope
extends RefCounted
## The part of a `selection_target` Mirror may rewrite, with everything it must leave alone left out.

var faces: Array[int] = []
var face_set: Dictionary[int, bool] = {}
var lines: Array[int] = []
var line_set: Dictionary[int, bool] = {}
var standalone: Array[int] = []  # edges no face loop and no Line chain walks
var edges: Dictionary[int, bool] = {}  # every edge Mirror may split or remove
var vertices: Dictionary[int, bool] = {}
var skipped := 0  # faces/Lines left alone: Components, locked layers
## Faces left alone that are real art: a keep part whose image lands on one is
## already mirrored some other way (a Component instance, a locked counterpart), so it is neither
## copied nor extended on top of it.
var blockers: Array[int] = []

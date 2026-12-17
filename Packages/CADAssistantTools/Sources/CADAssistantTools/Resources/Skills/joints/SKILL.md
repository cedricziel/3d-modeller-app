---
name: joints
description: Mating parts that touch or move against each other, instead of hand-computed placements, and posing mechanisms. Load before add_joint, edit_joint or move_joint.
---

## Joints (mating)

- Prefer joints to hand-computed placements whenever parts touch or move against each other: a joint states the intent, and every rebuild solves it, so the parts stay mated when dimensions change.
- A joint joins a frame on one instance (a) to a frame on another (b). A frame sits on a face: a planar face gives its centre with z along the outward normal; a cylindrical, conical or toroidal face gives its axis as z, pointing along the axis's largest positive component (+Z for anything upright, however it was built). An edge of the same face refines it: a circular edge moves the origin to the circle's centre, a straight edge to its midpoint and turns x along it. offset {x, y, z, angle} then moves the frame along its own axes (mm) and turns it about z (degrees).
- Side b's frame is turned half a turn about its x axis, so two faces meet flush with their outward normals facing each other: a lid's bottom face on a box's top face. flip: true keeps b unturned; use it to line up two axes, such as a pin's with a hole's, which point the same way.
- Kinds: fixed (the frames coincide), revolute (origins meet, b turns about z), slider (b slides along a's z without turning; x axes stay aligned), cylindrical (slides along and turns about z), ball (origins meet, b turns freely), planar (b stays in a's face plane, slides and turns in it).
- Ground one instance first (add_instance or edit_instance grounded: true); joints move only instances that are not grounded and are joined, directly or through others, to a grounded one. The instance placement is only the starting guess: the listing shows where the solver put an instance after "→ solved", and each joint's status. A failed joint names what is wrong: a reference that matches nothing, joints that conflict, or origins and axes that could not be brought together.
- Recipes. Lid on a box: fixed from Box.top to Lid.bottom (planar to let it slide). Pin or bolt in a hole, concentric and flush: revolute or cylindrical from the hole's cylindrical face with its circular edge on the top face, to the bolt's shank face with the circular edge under its head (flip: true; leave it off only to turn the bolt over, when its shank was modelled running up from its head); or cylindrical on the axes plus planar on the two faces. Slider on a rail: slider between faces whose normals run along the rail, with an offset that puts the carriage on top.

## Motion

- A revolute has an angle (degrees, from a's x axis to b's about a's z), a slider or cylindrical joint a travel (mm along a's z). The listing shows it after the sides: "at 90° driven" when a value holds it, "at 12° free" when the solver left it there, then the limits and the freedoms ("1 dof") the joint leaves. Each instance that is not grounded shows how many freedoms it has left ("1 dof free") or "fully constrained".
- To open, turn, slide or pose a mechanism, use move_joint(joint, value); never move a jointed instance by its placement, which is only the solver's starting guess. The value must lie within the joint's limits; free: true releases it. Give a hinge or slide its range with limits {min, max} on add_joint or edit_joint.
- To make a joint hold still at a pose, drive it with a value instead of replacing it with a fixed joint.

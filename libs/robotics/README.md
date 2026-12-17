# Robotics helpers

Import `libs/robotics.flex` to use contact-driven axial travel and sampled tool
pose queries with an existing physics world.

Add [articulated links](../physics/README.md#articulated-links) to that world
with `ph_link_add_raw`. A contact pad on a moving link can drive the same
`rt_axial_update` as a fixed workpiece. The [tool test](../physics/tests/manipulation.flex)
lowers a kinematic tool onto a hinged lever and checks the motion of both bodies.

`rt_axial_tool(stroke, return_speed, contact_height, normal_limit, overlap_slack)`
creates the state for a kinematic tool along its local +Z axis. Inputs are
binary32 words. Update it with `rt_axial_update(world, body_id, mount, velocity)`
before each physics step, supplying the original commanded velocity vector.
Read `rt_axial_travel` and `rt_axial_offset` for the resulting travel and world
offset. Reset the mount after resetting its body and close it with
`rt_axial_close`. The model uses contact penetration and motion. It carries no
material calibration or suction sensor model.

`rt_planar_boxes_apart` checks a pair of oriented rectangular footprints in XY.
It can reject overlapping placements before a world is constructed. Touching
footprints count as overlap.

`ph_pose_overlaps` checks caller-provided samples of a tool or other shape
against cached world shapes. A byte mask can restrict the obstacles. The
function reports the first hit or inconclusive test with its sample and shape
indices. The caller sets sampling resolution and supplies the workspace from
`ph_pose_query_workspace_bytes`. The world and shape template are read-only.

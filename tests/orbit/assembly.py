"""Reopen the assembled .blend in a new location and compare against USD."""
import csv
import math
from pathlib import Path

import bpy
import numpy as np
from pxr import Usd, UsdGeom

root = Path(bpy.data.filepath).parent
with (root / "Timeline.tsv").open() as source:
    rows = [{k: int(v) for k, v in r.items()} for r in csv.DictReader(source, delimiter="\t")]

scene = bpy.context.scene
assert scene.camera and scene.frame_start == 0 and scene.frame_end == len(rows) - 1
assert (scene.render.resolution_x, scene.render.resolution_y) == (3840, 1608)
for item in [*bpy.data.cache_files, *bpy.data.volumes, *bpy.data.images, *bpy.data.sounds]:
    if item.filepath:
        assert item.filepath.startswith("//") and Path(bpy.path.abspath(item.filepath)).is_file(), item.filepath
assert {c.filepath for c in bpy.data.cache_files} == {"//Layout.usda", "//Breach.abc"}
assert sum(o.name.startswith("Ice_") for o in scene.objects) == 184
stage = Usd.Stage.Open(str(root / "Stage.usda"))
camera = UsdGeom.Camera.Get(stage, "/Shot/Camera")
breach = UsdGeom.Mesh.Get(stage, "/Shot/Breach/Geometry")
vol = scene.objects.get("Plume")
if vol:
    nodes = vol.data.materials[0].node_tree.nodes
    assert vol.data.render.space == "WORLD"
    assert {n.attribute_name for n in nodes if n.type == "ATTRIBUTE"} == {"emission_r", "emission_g", "emission_b"}
    assert next(n for n in nodes if n.type == "PRINCIPLED_VOLUME").inputs["Density Attribute"].default_value == "extinction"
axis = np.array([[1, 0, 0, 0], [0, 0, -1, 0], [0, 1, 0, 0], [0, 0, 0, 1]])
positions = 0
max_error = 0
for row in rows:
    frame = row["frame"]
    scene.frame_set(frame)
    depsgraph = bpy.context.evaluated_depsgraph_get()
    lens = scene.camera.data
    assert math.isclose(lens.lens, 100 * camera.GetFocalLengthAttr().Get(frame), abs_tol=0.0001)
    assert math.isclose(lens.dof.focus_distance, camera.GetFocusDistanceAttr().Get(frame), abs_tol=0.0001)
    assert math.isclose(lens.dof.aperture_fstop, camera.GetFStopAttr().Get(frame), abs_tol=0.0001)
    assert math.isclose(scene.view_settings.exposure, camera.GetExposureAttr().Get(frame), abs_tol=1e-5)
    assert sum(o.name.startswith("Escort_") and not o.hide_render for o in scene.objects) == row["escorts"]
    names = ["Camera", "Actor", "Habitat", "Flywheel", "Ice_1", "Ice_87", "Ice_184"]
    names += [f"Escort_{i + 1}" for i in range(row["escorts"])]
    for name in names:
        obj = scene.objects[name]
        usd = UsdGeom.Xformable.Get(stage, "/Shot/" + name)
        expected = axis @ np.asarray(usd.GetLocalTransformation(frame)).T
        error = abs(np.asarray(obj.matrix_world) - expected).max()
        assert error < 0.0001, (name, frame, error)
        max_error = max(max_error, error)
    if vol:
        assert bool(row["grid"]) != vol.hide_render
        if row["grid"]:
            resolved = vol.evaluated_get(depsgraph).data.grids.frame_filepath
            assert Path(resolved).resolve() == (root / "Gas" / f"Plume_{frame:04d}.vdb").resolve(), (frame, resolved)
    if scene.objects.get("Flash"):
        energy = scene.objects["Flash"].data.energy
        assert abs(energy - 4 * math.pi * row["flash_q12"] / 4096) < 0.0001
    jets = scene.objects["Trails"].evaluated_get(depsgraph).data
    assert len(jets.points) == row["jets"] * 2, (frame, len(jets.points))
    mesh = scene.objects["Breach"].evaluated_get(depsgraph).data
    assert len(mesh.polygons) == row["triangles"]
    actual = np.empty(len(mesh.vertices) * 3, np.float32)
    mesh.vertices.foreach_get("co", actual)
    expected = np.asarray(breach.GetPointsAttr().Get(frame)) @ axis[:3, :3].T
    assert abs(actual.reshape(-1, 3) - expected).max() < 0.00001
    ids = np.empty(len(mesh.polygons), dtype=np.int32)
    mesh.polygons.foreach_get("material_index", ids)
    mat = np.array([int(m.name.split("_")[1]) for m in mesh.materials])
    ids = mat[ids]
    for part in breach.GetPrim().GetChildren():
        indices = np.asarray(part.GetAttribute("indices").Get(frame), dtype=int)
        assert np.all(ids[indices] == int(part.GetName().split("_")[1])), (frame, part.GetName())
    positions += len(mesh.vertices)
print("Reopened project,", len(rows), "frames,", positions, "animated positions, max transform error", max_error)

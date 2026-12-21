"""Reopen a relocated assembly and evaluate every sample, without rendering."""
import csv
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector


root = Path(bpy.data.filepath).parent
scene = bpy.context.scene
assert (scene.frame_start, scene.frame_end, scene.render.fps) == (0, 124, 24)
assert scene.camera.name == "Glide" and scene.camera.data.sensor_fit == "VERTICAL"
expected_paths = {"//water.abc", "//grains.abc", "//silk.abc"}
assert {c.filepath for c in bpy.data.cache_files} == expected_paths
for cache in bpy.data.cache_files:
    assert Path(bpy.path.abspath(cache.filepath)).parent.samefile(root)
if (root / "Escapement.wav").exists():
    assert len(bpy.data.sounds) == 1 and bpy.data.sounds[0].filepath == "//Escapement.wav"
    sound = next(s for s in scene.sequence_editor.strips if s.type == "SOUND")
    assert sound.left_handle == 0 and sound.duration == 125
globe = scene.objects["Meridian"]
assert len(globe.data.polygons) == 49728
images = [node.image for node in globe.data.materials[0].node_tree.nodes if node.type == "TEX_IMAGE"]
assert len(images) == 3 and all(image.packed_file for image in images)
assert len(scene.objects["Observatory"].data.polygons) == 497616
assert len(scene.objects["Clock case"].data.polygons) > 75000
assert len([o for o in scene.objects if o.type == "LIGHT"]) == 3
water = scene.objects["Water"].material_slots[0].material
pbr = next(node for node in water.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
assert pbr.inputs["IOR"].default_value == 5460 / 4096
assert pbr.inputs["Transmission Weight"].default_value == 4020 / 4096
assert [s.material.name for s in scene.objects["Silk"].material_slots] == ["Midnight silk", "Gold braid"]
assert [s.material.name for s in scene.objects["Grains"].material_slots] == ["Brass", "Oxidized brass"]
with (root / "Glide.tsv").open() as f:
    camera = list(csv.DictReader(f, delimiter="\t"))
layers = {}
for layer in ("Water", "Grains", "Silk"):
    path = root / (layer.lower() + ".verify")
    if not path.exists():
        path = path.with_suffix(".frames")
    layers[layer] = np.loadtxt(path, dtype=np.int64, ndmin=2)
    assert len(layers[layer]) == 125


def xyz(row, prefix):
    x, y, z = [int(row[prefix + c]) / 65536 for c in "xyz"]
    return Vector((x, -z, y))


total = 0
for frame, row in enumerate(camera):
    scene.frame_set(frame)
    graph = bpy.context.evaluated_depsgraph_get()
    cam = scene.camera.evaluated_get(graph)
    assert (cam.matrix_world.translation - xyz(row, "e")).length < 0.00005
    axes = cam.matrix_world.to_3x3()
    for i, prefix in enumerate("ruf"):
        expected = xyz(row, prefix) * (-1 if i == 2 else 1)
        assert (axes.col[i] - expected).length < 0.0001, (frame, prefix)
    assert abs(cam.data.lens - int(row["lens_um"]) / 1000) < 0.0001
    assert abs(cam.data.dof.focus_distance - int(row["focus"]) / 65536) < 0.00005
    assert abs(cam.data.dof.aperture_fstop - int(row["fstop"]) / 65536) < 0.00005
    globe_matrix = globe.evaluated_get(graph).matrix_world
    expected = Matrix.Rotation(0.23, 3, "Y") @ Matrix.Rotation(0.337 + int(row["ms"]) * 0.00012, 3, "Z")
    assert max((expected.col[k] - globe_matrix.to_3x3().col[k]).length for k in range(3)) < 0.00005
    assert abs(globe_matrix.translation.z - 0.349) < 0.00001
    for layer, references in layers.items():
        mesh = scene.objects[layer].evaluated_get(graph).data
        index, time, count, *rest = map(int, references[frame])
        assert frame == index and time == int(row["ms"]) and len(mesh.polygons) == count
        if rest:
            x, y, z, squared, second = rest
            coords = np.empty(count * 9, dtype=np.float32)
            mesh.vertices.foreach_get("co", coords)
            points = np.rint(coords.reshape(-1, 3) * 65536).astype(np.int64)
            assert tuple(points.sum(axis=0)) == (x, -z, y)
            assert (points * points).sum() == squared
            ids = np.empty(count, dtype=np.int32)
            mesh.polygons.foreach_get("material_index", ids)
            assert (ids == 1).sum() == second
        total += count
assert len(camera) == 125
print("Relocated Tidekeeper · 125 camera poses · 375 mesh samples ·", total, "triangles")

"""Check the solver references from cache.flex with Blender's Ogawa decoder."""
import sys
from pathlib import Path

import bpy
import numpy as np


def verify(root, name, fps):
    expected = np.loadtxt(root / (name + ".verify"), dtype=np.int64, ndmin=2)
    assert len(expected) >= 2 and expected.shape[1] == 8
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.fps = fps
    result = bpy.ops.wm.alembic_import(
        filepath=str(root / (name + ".abc")), as_background_job=False
    )
    assert result == {"FINISHED"}
    assert (scene.frame_start, scene.frame_end) == (0, len(expected) - 1)
    mesh, = [obj for obj in scene.objects if obj.type == "MESH"]
    assert any(mod.type == "MESH_SEQUENCE_CACHE" for mod in mesh.modifiers)
    mats = ["Material_1"] if name == "water" else ["Material_1", "Material_2"]
    for i, row in enumerate(expected):
        index, ms, count, x, y, z, squared, second = map(int, row)
        assert i == index
        scene.frame_set(i)
        m = mesh.evaluated_get(bpy.context.evaluated_depsgraph_get()).data
        assert len(m.polygons) == count, (name, i, count, len(m.polygons))
        assert len(m.vertices) == 3 * count and len(m.loops) == 3 * count
        assert [mat.name for mat in m.materials] == mats
        ids = np.empty(count, dtype=np.int32)
        m.polygons.foreach_get("material_index", ids)
        assert ids.min() == 0 and ids.max() < len(mats) and (ids == 1).sum() == second
        coords = np.empty(count * 9, dtype=np.float32)
        m.vertices.foreach_get("co", coords)
        assert np.isfinite(coords).all()
        # Flexscript uses Y up, Blender Z up. These meshes are in metres,
        # small enough to preserve every bit of the source Q16 coordinates.
        pos = np.rint(coords.reshape(-1, 3) * 65536).astype(np.int64)
        total = tuple(pos.sum(axis=0)) + (int((pos * pos).sum()),)
        assert total == (x, -z, y, squared), (name, i, ms, total, row)
    assert np.any(expected[0, 3:6] != expected[-1, 3:6]), name
    assert (np.ptp(expected[:, 2]) != 0) == (name == "water")
    print(name, len(expected), "samples,", expected[:, 2].sum(), "faces verified")


args = sys.argv[sys.argv.index("--") + 1:]
for layer in ("water", "grains", "silk"):
    verify(Path(args[0]).resolve(), layer, int(args[1]) if len(args) > 1 else 24)

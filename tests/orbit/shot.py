"""Use Blender and OpenUSD to cross-check the film or the recorded flight."""
import math
import struct
import sys
from pathlib import Path

import bpy
from mathutils import Vector
from pxr import Gf, Usd, UsdGeom, UsdLux, UsdRender

root = Path(sys.argv[sys.argv.index("--") + 1]).resolve()
flight = "--flight" in sys.argv
layer, archive, samples, size, changes, scale = (
    ("Flight.usda", "Flight.abc", 216, (1536, 640), [26, 74, 132], 0.259)
    if flight else ("Periapsis.usda", "Peregrine.abc", 528, (3840, 1608), [288, 394], 0.867)
)
native = root / ("trial.bin" if flight else "reference.bin")
reference = list(struct.iter_unpack("<32q", native.read_bytes()))
stage = Usd.Stage.Open(str(root / layer))
assert len(reference) == samples and stage.GetDefaultPrim().GetName() == "Shot"
assert stage.GetStartTimeCode() == 0 and stage.GetEndTimeCode() == samples - 1
assert stage.GetTimeCodesPerSecond() == stage.GetFramesPerSecond() == 24
assert UsdGeom.GetStageMetersPerUnit(stage) == 1 and UsdGeom.GetStageUpAxis(stage) == "Y"
settings = UsdRender.Settings.Get(stage, stage.GetMetadata("renderSettingsPrimPath"))
assert tuple(settings.GetResolutionAttr().Get()) == size
camera = UsdGeom.Camera.Get(stage, settings.GetCameraRel().GetTargets()[0])
actor = UsdGeom.Xformable.Get(stage, "/Shot/Actor")
mesh = UsdGeom.Mesh.Get(stage, "/Shot/Actor/Geometry")
points = mesh.GetPointsAttr().Get()
assert len(points) == 7552 * 3 and actor.GetTimeSamples() == list(range(samples))
assert math.isclose(camera.GetShutterOpenAttr().Get(), -165 / 720)
assert math.isclose(camera.GetShutterCloseAttr().Get(), 165 / 720)
for i, (direction, radius, intensity) in enumerate([
    ((-43100, 8200, -50400), 1024, 20800),
    ((33000, 29100, 44000), 0, 4800),
], 1):
    light = UsdLux.DistantLight.Get(stage, f"/Shot/Sun_{i}")
    matrix = light.ComputeLocalToWorldTransform(0)
    assert (Vector(matrix[2][:3]) - Vector(direction).normalized()).length < 0.00005
    expected = math.degrees(2 * math.asin(radius / 65536))
    assert abs(light.GetAngleAttr().Get() - expected) < 1e-6
    assert light.GetIntensityAttr().Get() == intensity / 4096

def xyz(values):
    return Vector(q / 65536 for q in values)

def blender_coords(v):
    return Vector((v[0], -v[2], v[1]))

def load_scene(path):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.fps = 24
    if path.suffix == ".abc":
        result = bpy.ops.wm.alembic_import(filepath=str(path), as_background_job=False)
    else:
        result = bpy.ops.wm.usd_import(filepath=str(path))
    assert result == {"FINISHED"} and (scene.frame_start, scene.frame_end) == (0, samples - 1)
    return scene

scene = load_scene(root / layer)
eye = next(o for o in scene.objects if o.type == "CAMERA")
assert sum(o.type == "LIGHT" for o in scene.objects) == 2
worst = 0.0
cuts = []
for frame, row in enumerate(reference):
    scene.frame_set(frame)
    m = actor.ComputeLocalToWorldTransform(frame)
    c = camera.GetCamera(frame)
    lens = row[24] / 65536 * 24
    assert abs(eye.data.lens - lens) < 0.0001 and abs(c.focalLength * 100 - lens) < 0.0001
    assert abs(c.verticalAperture * 100 - 24) < 1e-5
    assert abs(c.horizontalAperture / c.verticalAperture - size[0] / size[1]) < 1e-6
    assert abs(eye.data.dof.focus_distance - row[25] / 65536) < 1e-5
    assert abs(c.fStop - row[30] / 65536) < 1e-5
    if row[30]:
        assert abs(eye.data.dof.aperture_fstop - row[30] / 65536) < 1e-5
    assert (eye.matrix_world.translation - blender_coords(xyz(row[12:15]))).length < 1e-5
    assert (Vector(m.ExtractTranslation()) - xyz(row[:3])).length < 1e-6
    for k in range(3):
        factor = int(65536 * scale) / 65536
        assert (Vector(m[k][:3]) - factor * xyz(row[3 + k * 3:6 + k * 3])).length < 1.5e-5
        axis = xyz(row[15 + k * 3:18 + k * 3]) * (-1 if k == 2 else 1)
        assert (Vector(c.transform[k][:3]) - axis).length < 1e-6
    # Project with the imported USD camera, independently of cine_project.
    x, y, z = c.transform.GetInverse().Transform(m.ExtractTranslation())
    ratio = c.focalLength / c.verticalAperture
    delta = max(abs(-x * ratio / z - row[27] / 65536), abs(-y * ratio / z - row[28] / 65536))
    worst = max(worst, delta * size[1])
    if frame and row[-1] != reference[frame - 1][-1]:
        cuts.append(frame)
        for sample, center in ((frame - 0.75, frame - 1), (frame - 0.25, frame)):
            a, b = camera.GetCamera(sample), camera.GetCamera(center)
            assert a.transform == b.transform and a.focalLength == b.focalLength
            assert a.fStop == b.fStop and a.focusDistance == b.focusDistance
assert cuts == changes and worst < 0.15, (cuts, worst)
print(f"OpenUSD and Blender verified {samples} camera samples and {len(cuts)} cuts, worst projection error {worst:.4f} px")

scene = load_scene(root / archive)
obj = next(o for o in scene.objects if o.type == "MESH")
indices = (0, 121, 6053, len(points) - 1)
worst = 0.0
for frame in range(samples):
    scene.frame_set(frame)
    sample = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
    assert len(sample.data.vertices) == len(points) and len(sample.data.polygons) == 7552
    assert len(sample.data.uv_layers) == 1 and len(sample.data.materials) >= 10
    transform = actor.ComputeLocalToWorldTransform(frame)
    for index in indices:
        expected = blender_coords(transform.Transform(Gf.Vec3d(points[index])))
        actual = sample.matrix_world @ sample.data.vertices[index].co
        worst = max(worst, (actual - expected).length)
assert worst < 0.00002, worst
print(f"Alembic and USD agree over {samples} frames, worst vertex error {worst * 1000:.5f} mm")

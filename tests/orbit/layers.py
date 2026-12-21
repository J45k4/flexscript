"""Verify the assembled shot against ordinary orbit_scene calls and the live gas grid."""
import csv
import math
import sys
from pathlib import Path

import numpy as np
import openvdb
from pxr import Usd, UsdGeom, UsdLux, UsdVol

directory, reference = (Path(s).resolve() for s in sys.argv[sys.argv.index("--") + 1:])
with (directory / "Timeline.tsv").open() as source:
    rows = [{k: int(v) for k, v in row.items()} for row in csv.DictReader(source, delimiter="\t")]

stage = Usd.Stage.Open(str(directory / "Stage.usda"))
assert stage and stage.GetDefaultPrim().GetName() == "Shot"
assert stage.GetStartTimeCode() == 0 and stage.GetEndTimeCode() == len(rows) - 1
assert UsdGeom.GetStageMetersPerUnit(stage) == 1 and UsdGeom.GetStageUpAxis(stage) == "Y"
assert len(stage.GetPrototypes()) == 5
camera = UsdGeom.Camera.Get(stage, "/Shot/Camera")
breach = UsdGeom.Mesh.Get(stage, "/Shot/Breach/Geometry")
trails = UsdGeom.BasisCurves.Get(stage, "/Shot/Trails")
plume = UsdVol.Volume.Get(stage, "/Shot/Plume")
flash = UsdLux.SphereLight.Get(stage, "/Shot/Flash")
sky = UsdLux.DomeLight.Get(stage, "/Shot/Horizon")
assert Path(sky.GetTextureFileAttr().Get().resolvedPath) == directory / "Horizon.hdr"
channels = ["density", "heat", "fuel"]
optical = ["extinction", "emission_r", "emission_g", "emission_b"]
if plume:
    assert set(plume.GetFieldPaths()) == set(channels + optical)
    fields = [UsdVol.OpenVDBAsset.Get(stage, plume.GetFieldPaths()[k]) for k in channels + optical]
    assert all(f.GetFieldNameAttr().Get() == k for f, k in zip(fields, channels + optical))


def matrix(name, frame):
    return np.array(UsdGeom.Xformable.Get(stage, "/Shot/" + name).GetLocalTransformation(frame))


def materials(mesh, frame, count):
    face_ids = np.zeros(count, dtype=int)
    for subset in mesh.GetPrim().GetChildren():
        indices = np.asarray(subset.GetAttribute("indices").Get(frame), dtype=int)
        assert not np.any(face_ids[indices]) and np.all((indices >= 0) & (indices < count))
        face_ids[indices] = int(subset.GetName().split("_")[-1])
    assert face_ids.min() > 0
    return face_ids


def gas(frame, row):
    path = directory / "Gas" / f"Plume_{frame:04d}.vdb"
    for field in fields:
        assert Path(field.GetFilePathAttr().Get(frame).resolvedPath) == path
    grids = {g.name: g for g in openvdb.readAll(str(path))[0]}
    assert set(grids) == set(channels + optical)
    for name in channels:
        assert grids[name].activeVoxelCount() == row[name + "_voxels"]
        assert grids[name].transform.voxelSize() == (1,) * 3
    scale = grids["extinction"].transform.voxelSize()[0]
    assert scale in (0.5, 1)
    for name in optical:
        grid = grids[name]
        assert grid.transform.voxelSize() == (scale,) * 3
        if grid.activeVoxelCount():
            low, high = grid.evalMinMax()
            assert 0 < low <= high < 1e6
    return grids


def visible(name, frame):
    item = UsdGeom.Imageable.Get(stage, "/Shot/" + name)
    return bool(item and item.ComputeVisibility(frame) != "invisible")


for frame, row in enumerate(rows):
    assert frame == row["frame"]
    assert abs(2 ** camera.GetExposureAttr().Get(frame) - row["gain_q12"] / 4096) < 3e-5
    assert row["escorts"] == sum(visible(f"Escort_{i}", frame) for i in range(1, 5))
    assert visible("Plume", frame) == bool(row["grid"])
    if row["grid"]:
        gas(frame, row)
    power = flash.GetIntensityAttr().Get(frame) if flash else 0
    assert abs(power - row["flash_q12"] / 4096) < 1e-5
    count = row["triangles"]
    assert len(breach.GetPointsAttr().Get(frame)) == len(breach.GetNormalsAttr().Get(frame)) == 3 * count
    assert len(breach.GetFaceVertexCountsAttr().Get(frame)) == count
    materials(breach, frame, count)
    assert len(trails.GetPointsAttr().Get(frame)) == len(trails.GetWidthsAttr().Get(frame)) == 2 * row["jets"]

data = np.memmap(reference, dtype="<i8", mode="r")
offset = 0


def read(n):
    global offset
    result = data[offset:offset + n]
    assert len(result) == n
    offset += n
    return result


def scalar():
    return int(read(1)[0])


checked = cells = triangles = 0
worst = {}
while offset < len(data):
    frame = scalar()
    row = rows[frame]
    lens = read(15) / 65536
    transform = matrix("Camera", frame)
    np.testing.assert_allclose(transform[3, :3], lens[:3], atol=1e-7)
    np.testing.assert_allclose(transform[:3, :3], lens[3:12].reshape(3, 3) * [[1], [1], [-1]], atol=1e-7)
    assert math.isclose(camera.GetFocalLengthAttr().Get(frame), lens[12] * 0.24, abs_tol=1e-6)
    assert math.isclose(camera.GetFocusDistanceAttr().Get(frame), lens[13], abs_tol=1e-6)
    lights = read(10 * scalar()).reshape(-1, 10)
    if row["flash_q12"]:
        assert len(lights) == 3 and lights[2, 5] == row["flash_q12"]
        np.testing.assert_allclose(matrix("Flash", frame)[3, :3], lights[2, 1:4] / 65536, atol=1e-7)
    native = read(9 * scalar()).reshape(-1, 9)
    assert len(native) == row["jets"]
    ends = native[:, :3] + ((native[:, 3:6] * native[:, 6:7]) >> 16)
    expected = np.stack((native[:, :3], ends), axis=1).reshape(-1, 3) / 65536
    np.testing.assert_allclose(trails.GetPointsAttr().Get(frame), expected, atol=1e-6)
    np.testing.assert_allclose(np.asarray(trails.GetWidthsAttr().Get(frame))[::2], native[:, 7] / 32768, atol=1e-7)
    for obj in read(scalar() * 14).reshape(-1, 14):
        identity = int(obj[0])
        label = "Actor"
        if identity >= 131072:
            label = f"Ice_{identity - 131071}"
        elif identity > 65536:
            label = f"Escort_{identity - 65536}"
        observed = matrix(label, frame)
        np.testing.assert_allclose(observed[3, :3], obj[1:4] / 65536, atol=1e-7)
        np.testing.assert_allclose(observed[:3, :3], obj[4:13].reshape(3, 3) * obj[13] / 2**32, atol=0.501/65536)
    for name in ("Habitat", "Flywheel", "Refinery", "Breach"):
        count = scalar()
        raw = read(count * 10).reshape(count, 10)
        mesh = UsdGeom.Mesh.Get(stage, f"/Shot/{name}/Geometry")
        assert np.array_equal(materials(mesh, frame, count), raw[:, 9])
        points = np.asarray(mesh.GetPointsAttr().Get(frame))
        pose = matrix(name, frame)
        world = points @ pose[:3, :3] + pose[3, :3]
        delta = np.linalg.norm(world - raw[:, :9].reshape(-1, 3) / 65536, axis=1)
        worst[name] = max(worst.get(name, 0), float(delta.max()) * 1000)
        # Recombining two rounded Q16 rotations differs slightly from the
        # film's directly evaluated angle. The other meshes are world-space.
        limit = 0.0007 if name in ("Habitat", "Flywheel") else 0.00001
        assert delta.max() < limit, (frame, name, delta.max())
        triangles += count
    n = scalar()
    assert bool(n) == bool(row["grid"])
    if n:
        origin = read(4) / 65536
        basis = read(9).reshape(3, 3) / 65536 * origin[3] / n
        model = matrix("Plume", frame)
        np.testing.assert_allclose(model[:3, :3], basis, atol=1e-9)
        np.testing.assert_allclose(model[3, :3], origin[:3] + basis.sum(axis=0) / 2, atol=1e-9)
        packed = read(n ** 3).reshape((n, n, n))
        grids = gas(frame, row)
        actual = np.zeros((n, n, n), dtype=np.float32)
        for k, name in enumerate(channels):
            actual.fill(0)
            grids[name].copyToArray(actual)
            assert np.array_equal(actual.T * 4096, (packed >> (16 * k)) & 65535), (frame, name)
        if row["density_voxels"] > 100:
            assert grids["extinction"].activeVoxelCount()
        cells += n ** 3
    checked += 1
assert checked and offset == len(data)
print(len(rows), "USD samples,", checked, "live worlds,", triangles, "triangles,", cells, "gas cells with three channels")
print("Largest positional differences in mm", worst)

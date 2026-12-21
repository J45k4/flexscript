"""Read the native interchange fixtures using the OpenUSD and OpenVDB APIs."""
from pathlib import Path
import sys

import openvdb
from pxr import Gf, Usd, UsdGeom, UsdShade

root = Path(sys.argv[sys.argv.index("--") + 1]).resolve()

grids = {g.name: g for g in openvdb.readAll(str(root / "fields.vdb"))[0]}
assert set(grids) == {"density", "heat", "fuel"}
for name, expected in {
    "density": {(1, 2, 0): 0.5, (5, 3, 1): 1.25},
    "heat": {(-4, -3, -1): 3.171875, (-3, 2, -1): 0.0625},
    "fuel": {},
}.items():
    field = grids[name]
    assert field.transform.voxelSize() == (0.25,) * 3 and field.background == 0
    assert field.activeVoxelCount() == len(expected)
    assert {v.min: v.value for v in field.citerOnValues()} == expected

grids = {g.name: g for g in openvdb.readAll(str(root / "resolution.vdb"))[0]}
assert grids["gas"].transform.voxelSize() == (0.25,) * 3
assert grids["detail"].transform.voxelSize() == (0.125,) * 3
assert {v.min: v.value for v in grids["detail"].citerOnValues()} == {(1, 0, 0): 0.5, (4, 0, 0): 2}

stage = Usd.Stage.Open(str(root / "changing.usda"))
assert stage.GetEndTimeCode() == 3 and stage.GetTimeCodesPerSecond() == 30
mesh = UsdGeom.Mesh.Get(stage, "/World/Geometry")
assert mesh.GetNormalsInterpolation() == "faceVarying"
st = UsdGeom.PrimvarsAPI(mesh).GetPrimvar("st")
assert st.GetInterpolation() == "faceVarying"
for frame, sizes in enumerate(((12, 0), (12, 16), (0, 28), (16, 0))):
    n = sum(sizes)
    assert list(mesh.GetFaceVertexCountsAttr().Get(frame)) == [3] * n
    assert list(mesh.GetFaceVertexIndicesAttr().Get(frame)) == list(range(3 * n))
    points = mesh.GetPointsAttr().Get(frame)
    normals = mesh.GetNormalsAttr().Get(frame)
    uv = st.Get(frame)
    assert len(points) == len(normals) == len(uv) == 3 * n
    for i in range(0, 3 * n, 3):
        a, b, c = points[i:i + 3]
        normal = Gf.Cross(b - a, c - a).GetNormalized()
        assert all(Gf.Dot(normal, normals[i + j]) > 0.999 for j in range(3))
    assert tuple(uv[1]) == ((1, 0) if frame < 3 else (0, 0.5))
    ids = []
    for i, size in enumerate(sizes, start=1):
        subset = mesh.GetPrim().GetChild(f"Faces_{i}")
        faces = subset.GetAttribute("indices").Get(frame)
        assert len(faces) == size
        ids.extend(faces)
        mat, _ = UsdShade.MaterialBindingAPI(subset).ComputeBoundMaterial()
        assert mat.GetPrim().GetName() == f"Material_{i}"
    assert sorted(ids) == list(range(n))

stage = Usd.Stage.Open(str(root / "still.usda"))
mesh = UsdGeom.Mesh.Get(stage, "/World/Geometry")
assert stage.GetEndTimeCode() == 254 and mesh.GetPointsAttr().GetTimeSamples() == [0]
assert len(mesh.GetPointsAttr().Get(254)) == 36
assert not UsdGeom.PrimvarsAPI(mesh).HasPrimvar("st")
print("OpenVDB fields and independent USD mesh, topology, attribute and material checks passed.")

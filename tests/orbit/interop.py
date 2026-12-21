"""Optional independent importer check, run inside Blender in background mode."""
import sys
import xml.etree.ElementTree as ET
from pathlib import Path
import bpy

root = Path(sys.argv[sys.argv.index("--") + 1]).resolve()

def empty():
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.context.scene.render.fps = 24

def count():
    objects = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    assert objects
    return sum(len(o.data.polygons) for o in objects)

def check_atlas():
    empty()
    assert bpy.ops.import_scene.gltf(filepath=str(root / "Meridian.glb")) == {"FINISHED"}
    globe = next(o for o in bpy.context.scene.objects if o.type == "MESH")
    assert count() == 49728 and max(abs(x - 0.464) for x in globe.dimensions) < 0.0002
    assert len(globe.data.uv_layers) == 1 and len(bpy.data.materials) == 1
    maps = [node.image for node in globe.data.materials[0].node_tree.nodes if node.type == "TEX_IMAGE"]
    assert len(maps) == 3 and all(tuple(im.size) == (2048, 1024) for im in maps)
    assert sorted(im.colorspace_settings.name for im in maps) == ["Non-Color", "sRGB", "sRGB"]
    print("Gilt globe", count(), tuple(globe.dimensions), "3 embedded maps")

def check_optics(name):
    empty()
    assert bpy.ops.import_scene.gltf(filepath=str(root / (name + ".glb"))) == {"FINISHED"}
    mapped = name == "glass"
    if name == "Tidekeeper":
        assert count() > 400000
        globe = next(m for m in bpy.data.materials if "Meridian" in m.name)
        assert sum(n.type == "TEX_IMAGE" for n in globe.node_tree.nodes) == 3
    elif name == "Water":
        assert count() > 5000
    tested = 0
    for mat in bpy.data.materials:
        if mapped or mat.name == "Refracting water":
            shader = next(n for n in mat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
            assert abs(shader.inputs["IOR"].default_value - 5460 / 4096) < 1e-5
            assert shader.inputs["Alpha"].default_value == 1
            tr = shader.inputs["Transmission Weight"]
            if mapped:
                assert tr.is_linked
                tex = next(n.image for n in mat.node_tree.nodes if n.type == "TEX_IMAGE")
                assert tex.colorspace_settings.name == "Non-Color"
            else:
                assert abs(tr.default_value - 4020 / 4096) < 1e-5
            tested += 1
    assert tested
    print(name, count(), "triangles and", tested, "transmissive materials")

check_atlas()
for model in ["Water", "Tidekeeper", "glass"]:
    check_optics(model)
empty()
assert bpy.ops.import_scene.gltf(filepath=str(root / "Peregrine.glb")) == {"FINISHED"}
courier = count()
assert courier > 7000 and len(bpy.data.materials) >= 10
print("Courier GLB", courier)
empty()
assert bpy.ops.wm.usd_import(filepath=str(root / "Peregrine.usda")) == {"FINISHED"}
assert count() == courier
print("Courier USD", count())
empty()
volume = bpy.data.volumes.new("Debris")
volume.filepath = str(root / "Plume.vdb")
volume.grids.load()
assert "density" in volume.grids and volume.grids["density"].data_type == "FLOAT"
print("Smoke", [(g.name, g.data_type) for g in volume.grids])
doc = ET.parse(root / "Peregrine.mtlx").getroot()
assert doc.tag == "materialx" and len(doc.findall("standard_surface")) == 13
assert len(doc.findall("surfacematerial")) == 13
print("MaterialX XML", doc.get("version"))
empty()
assert bpy.ops.import_scene.gltf(filepath=str(root / "Periapsis.glb")) == {"FINISHED"}
assert count() > 350000
print("Full evaluated world", count())

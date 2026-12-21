"""Assemble the exported assets in Blender, without rendering the film.

Run in background with --python-exit-code 1 --python examples/tide/blender.py
-- DIRECTORY. The output uses relative Ogawa cache paths. All models, maps,
simulation samples, animation and the optional soundtrack come from Flexscript.
"""
import csv
import math
import os
from pathlib import Path
import sys
import tempfile

import bpy
from mathutils import Matrix, Vector


def flex_vector(values, prefix):
    x, y, z = (int(values[prefix + c]) / 65536 for c in "xyz")
    return Vector((x, -z, y))


def group(scene, name):
    item = bpy.data.collections.new(name)
    scene.collection.children.link(item)
    return item


def import_mesh(path, label, parent):
    old = set(bpy.data.objects)
    if path.suffix == ".abc":
        result = bpy.ops.wm.alembic_import(filepath=str(path), as_background_job=False)
    else:
        result = bpy.ops.import_scene.gltf(filepath=str(path))
    if result != {"FINISHED"}:
        raise RuntimeError(f"Cannot import {path.name}")
    objects = set(bpy.data.objects) - old
    mesh, = [obj for obj in objects if obj.type == "MESH"]
    for obj in objects:
        for collection in list(obj.users_collection):
            collection.objects.unlink(obj)
        parent.objects.link(obj)
    mesh.name = label
    mesh.data.name = label
    mesh["flexscript_source"] = path.name
    return mesh


def paint(obj, i, name, color, metallic, roughness, transmission=0, ior=6144):
    # Keep the archive's Material_1, Material_2 names intact. These are
    # face sets. Each actor has its own independent object overrides.
    slot = obj.material_slots[i]
    mat = bpy.data.materials.new(name)
    slot.link = "OBJECT"
    slot.material = mat
    if not mat.node_tree:
        mat.use_nodes = True
    pbr = next(node for node in mat.node_tree.nodes if node.type == "BSDF_PRINCIPLED")
    mat.diffuse_color = tuple(value / 4096 for value in color) + (1,)
    pbr.inputs["Base Color"].default_value = mat.diffuse_color
    pbr.inputs["Metallic"].default_value = metallic / 4096
    pbr.inputs["Roughness"].default_value = roughness / 4096
    pbr.inputs["Transmission Weight"].default_value = transmission / 4096
    pbr.inputs["IOR"].default_value = ior / 4096


def light(parent, name, xyz, color, energy, radius, sun=False):
    data = bpy.data.lights.new(name, "SUN" if sun else "POINT")
    obj = bpy.data.objects.new(name, data)
    parent.objects.link(obj)
    x, y, z = xyz
    obj.location = Vector((x, -z, y))
    data.energy = energy
    data.color = tuple(value / 4096 for value in color)
    if sun:
        obj.rotation_euler = (-obj.location).to_track_quat("-Z", "Y").to_euler()
        data.angle = 2 * math.asin(radius)
    else:
        data.shadow_soft_size = radius
    return obj


def animate(scene, rig, globe, table):
    lens = bpy.data.cameras.new("Glide")
    camera = bpy.data.objects.new("Glide", lens)
    rig.objects.link(camera)
    scene.camera = camera
    lens.sensor_fit = "VERTICAL"
    lens.sensor_height = 24
    lens.clip_start, lens.clip_end = 0.01, 50.0
    lens.dof.use_dof = True
    lens.passepartout_alpha = 1.0
    camera.rotation_mode = globe.rotation_mode = "QUATERNION"
    globe.location = (0, 0, round(0.349 * 65536) / 65536)
    cast = Matrix.Rotation(0.23, 3, "Y")
    previous = None
    with table.open() as file:
        frames = list(csv.DictReader(file, delimiter="\t"))
    if len(frames) != 125:
        raise ValueError("Glide.tsv must contain 125 samples")
    for frame, row in enumerate(frames):
        ms = int(row["ms"])
        if int(row["frame"]) != frame or ms != 2 + frame * 4:
            raise ValueError(f"Unexpected time at frame {frame}")
        camera.location = flex_vector(row, "e")
        basis = Matrix((flex_vector(row, "r"), flex_vector(row, "u"), -flex_vector(row, "f")))
        q = basis.transposed().to_quaternion()
        if previous is not None and q.dot(previous) < 0:
            q.negate()
        previous = q
        camera.rotation_quaternion = q
        lens.lens = int(row["lens_um"]) / 1000
        lens.dof.focus_distance = int(row["focus"]) / 65536
        fstop = int(row["fstop"]) / 65536
        lens.dof.aperture_fstop = fstop or 256
        globe.rotation_quaternion = (cast @ Matrix.Rotation(0.337 + ms * 0.00012, 3, "Z")).to_quaternion()
        for obj, prop in (
            (camera, "location"), (camera, "rotation_quaternion"), (lens, "lens"),
            (lens, "dof.focus_distance"), (lens, "dof.aperture_fstop"),
            (globe, "rotation_quaternion"),
        ):
            obj.keyframe_insert(data_path=prop, frame=frame)
    return camera


def compose(root):
    scene = bpy.context.scene
    scene.name = "Tidekeeper"
    scene.render.fps = 24
    scene.render.fps_base = 1
    scene.render.resolution_x, scene.render.resolution_y = 1920, 1080
    scene.render.resolution_percentage = 100
    scene.unit_settings.system = "METRIC"
    scene.render.engine = "CYCLES"
    scene.world = bpy.data.worlds.new("Midnight")
    scene.world.color = (116 / 4096, 167 / 4096, 245 / 4096)
    actors = group(scene, "01  Simulation")
    models = group(scene, "02  Instrument")
    hall = group(scene, "03  Observatory")
    rig = group(scene, "04  Camera and light")
    water = import_mesh(root / "water.abc", "Water", actors)
    grains = import_mesh(root / "grains.abc", "Grains", actors)
    silk = import_mesh(root / "silk.abc", "Silk", actors)
    paint(water, 0, "Refracting water", (2940, 3960, 4096), 0, 165, 4020, 5460)
    paint(grains, 0, "Brass", (3250, 1695, 636), 4070, 710)
    paint(grains, 1, "Oxidized brass", (530, 250, 109), 3800, 1720)
    paint(silk, 0, "Midnight silk", (30, 148, 368), 210, 2950)
    paint(silk, 1, "Gold braid", (670, 351, 142), 2300, 2190)
    import_mesh(root / "Case.glb", "Clock case", models)
    globe = import_mesh(root / "Meridian.glb", "Meridian", models)
    import_mesh(root / "Observatory.glb", "Observatory", hall)
    for image in bpy.data.images:
        if image.source == "FILE" and image.has_data and not image.packed_file:
            image.pack()
    # Blender uses different emitter units. Preserve the radii, colors
    # and placement, and choose convenient starting powers for its lights.
    light(rig, "Key light", (-0.69, 0.76, -0.40), (4096, 3000, 1640), 3, 1740 / 65536, True)
    light(rig, "Blue rim", (0.98, 1.63, -0.54), (1130, 2690, 4096), 580, 0.195)
    light(rig, "Warm fill", (-1.37, 1.04, 1.55), (4096, 3260, 2180), 420, 0.325)
    camera = animate(scene, rig, globe, root / "Glide.tsv")
    scene.frame_start, scene.frame_end = 0, 124
    for at, name in [(0, "Valve opens"), (28, "First brass"), (44, "First water"), (116, "Crown")]:
        scene.timeline_markers.new(name, frame=at)
    if (root / "Escapement.wav").is_file():
        editor = scene.sequence_editor_create()
        editor.strips.new_sound("Escapement", str(root / "Escapement.wav"), 1, 0)
    scene.frame_set(65)
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = camera
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type == "VIEW_3D":
                view = area.spaces.active
                view.region_3d.view_perspective = "CAMERA"
                view.overlay.show_overlays = False
                view.shading.color_type = "MATERIAL"
    for cache in bpy.data.cache_files:
        cache.filepath = "//" + Path(cache.filepath).name
    for sound in bpy.data.sounds:
        sound.filepath = "//" + Path(sound.filepath).name


def assemble(root):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    # Keep the temporary file beside its final path. Even during the save,
    # every cache must resolve relative to the same parent directory.
    with tempfile.NamedTemporaryFile(dir=root, suffix=".blend", delete=False) as file:
        temporary = Path(file.name)
    versions = bpy.context.preferences.filepaths.save_version
    try:
        bpy.context.preferences.filepaths.save_version = 0
        # Give Blender a parent directory before resolving // paths.
        if bpy.ops.wm.save_as_mainfile(filepath=str(temporary)) != {"FINISHED"}:
            raise RuntimeError("Cannot create the exchange project")
        compose(root)
        result = bpy.ops.wm.save_as_mainfile(filepath=str(temporary), compress=True, relative_remap=False)
        if result != {"FINISHED"}:
            raise RuntimeError("Blender did not save the scene")
        os.replace(temporary, root / "Tidekeeper.blend")
    finally:
        bpy.context.preferences.filepaths.save_version = versions
        temporary.unlink(missing_ok=True)
    print("Saved portable Blender scene", root / "Tidekeeper.blend")


if __name__ == "__main__":
    assemble(Path(sys.argv[sys.argv.index("--") + 1]).resolve())

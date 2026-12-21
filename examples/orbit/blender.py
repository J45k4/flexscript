"""Assemble the native layers into an editable Blender 5.2 project.

blender --background --factory-startup --python-exit-code 1 \
    --python examples/orbit/blender.py -- build/orbit/layers

Only this optional importer needs Blender. Run the Flexscript layers target first.
"""
import argparse
import csv
import math
import os
import sys
import xml.etree.ElementTree as ET
from pathlib import Path

import bpy
from mathutils import Matrix
from pxr import Usd, UsdGeom, UsdLux


def import_breach(root):
    # Blender's USD modifier loses the face sets on topology changes.
    # Alembic updates them. Keep its slot names for subsequent reads.
    result = bpy.ops.wm.alembic_import(filepath=str(root / "Breach.abc"), as_background_job=False)
    if result != {"FINISHED"}:
        raise RuntimeError("Cannot load the fracture cache")
    obj, = [o for o in bpy.context.scene.objects if o.type == "MESH"]
    obj.name = "Breach"
    doc = ET.parse(root / "Alloys.mtlx")
    for mat in obj.data.materials:
        name = mat.name.replace("Material_", "Surface_")
        surface = doc.find(f"standard_surface[@name='{name}']")
        fields = {i.get("name"): i.get("value") for i in surface.findall("input")}
        tree = mat.node_tree
        tree.nodes.clear()
        node = link_node(tree, "ShaderNodeBsdfPrincipled", -340, 0)
        out = link_node(tree, "ShaderNodeOutputMaterial", 0, 0)
        tree.links.new(node.outputs[0], out.inputs[0])
        for field, socket in (("base_color", "Base Color"), ("emission_color", "Emission Color")):
            node.inputs[socket].default_value = (*map(float, fields[field].split(",")), 1.0)
        mat.diffuse_color = node.inputs["Base Color"].default_value
        for field, socket in (("metalness", "Metallic"), ("specular_roughness", "Roughness"),
                              ("emission", "Emission Strength")):
            node.inputs[socket].default_value = float(fields[field])
    return obj


def link_node(tree, kind, x, y):
    node = tree.nodes.new(kind)
    node.location = (x, y)
    return node


def environment(scene, root):
    scene.world = bpy.data.worlds.new("Horizon")
    tree = scene.world.node_tree
    tree.nodes.clear()
    light = link_node(tree, "ShaderNodeBackground", -100, 0)
    out = link_node(tree, "ShaderNodeOutputWorld", 170, 0)
    tex = link_node(tree, "ShaderNodeTexEnvironment", -480, 0)
    # The scene is rotated from (x, y, z) into Blender's (x, -z, y).
    # Blender's panoramic U uses the negative azimuth around world Z.
    tex.image = bpy.data.images.load(str(root / "Horizon.hdr"))
    tree.links.new(tex.outputs["Color"], light.inputs["Color"])
    tree.links.new(light.outputs[0], out.inputs[0])


def material(obj, name):
    item = bpy.data.materials.new(name)
    obj.data.materials.clear()
    obj.data.materials.append(item)
    tree = item.node_tree
    tree.nodes.clear()
    return tree, link_node(tree, "ShaderNodeOutputMaterial", 300, 0)


def trails(obj):
    tree, out = material(obj, "Ion trails")
    colour = link_node(tree, "ShaderNodeAttribute", -420, 0)
    colour.attribute_name = "displayColor"
    emit = link_node(tree, "ShaderNodeEmission", -50, 0)
    emit.inputs["Strength"].default_value = 5
    tree.links.new(colour.outputs["Color"], emit.inputs["Color"])
    tree.links.new(emit.outputs[0], out.inputs["Surface"])


def smoke(obj, rows):
    tree, out = material(obj, "Heated gas")
    cloud = link_node(tree, "ShaderNodeVolumePrincipled", 0, 0)
    cloud.inputs["Color"].default_value = (0.04, 0.04, 0.05, 1)
    cloud.inputs["Density Attribute"].default_value = "extinction"
    cloud.inputs["Density"].default_value = 1
    cloud.inputs["Emission Strength"].default_value = 1
    rgb = link_node(tree, "ShaderNodeCombineColor", -250, -180)
    rgb.mode = "RGB"
    for i, channel in enumerate("rgb"):
        source = link_node(tree, "ShaderNodeAttribute", -550, -190 * i)
        source.attribute_name = "emission_" + channel
        tree.links.new(source.outputs["Fac"], rgb.inputs[i])
    tree.links.new(rgb.outputs[0], cloud.inputs["Emission Color"])
    tree.links.new(cloud.outputs[0], out.inputs["Volume"])
    active = [r["frame"] for r in rows if r["grid"]]
    grid = obj.data
    # The VDB coefficients are integrated in metres, not voxel units.
    grid.render.space = "WORLD"
    grid.is_sequence = True
    grid.frame_start = active[0]
    grid.frame_duration = active[-1] - active[0] + 1
    grid.frame_offset = active[0] - 1
    grid.sequence_mode = "CLIP"
    visibility(obj, [r["grid"] for r in rows])


def visibility(obj, visible):
    for frame, on in enumerate(visible):
        if not frame or on != visible[frame - 1]:
            obj.hide_render = obj.hide_viewport = not on
            obj.keyframe_insert("hide_render", frame=frame)
            obj.keyframe_insert("hide_viewport", frame=frame)


def linear(datablock, cuts=()):
    animation = datablock.animation_data
    if not animation or not animation.action:
        return
    for layer in animation.action.layers:
        for strip in layer.strips:
            for bag in strip.channelbags:
                for curve in bag.fcurves:
                    for key in curve.keyframe_points:
                        key.interpolation = "CONSTANT" if round(key.co[0]) + 1 in cuts else "LINEAR"
                    curve.update()


def key_rig(stage, obj, cuts=()):
    transform = UsdGeom.Xformable.Get(stage, "/Shot/" + obj.name)
    obj.constraints.clear()
    obj.animation_data_clear()
    obj.rotation_mode = "QUATERNION"
    previous = None
    for frame in transform.GetTimeSamples():
        pose = Matrix(transform.GetLocalTransformation(frame)).transposed()
        location, rotation, scale = pose.decompose()
        if previous is not None and previous.dot(rotation) < 0:
            rotation.negate()
        previous = rotation.copy()
        obj.location, obj.rotation_quaternion, obj.scale = location, rotation, scale
        for name in ("location", "rotation_quaternion", "scale"):
            obj.keyframe_insert(name, frame=frame)
    linear(obj, cuts)


def optics(scene, stage, rows):
    scene.camera = camera = scene.objects["Camera"]
    source = UsdGeom.Camera.Get(stage, "/Shot/Camera")
    cuts = {math.ceil(t) for t in source.GetFocalLengthAttr().GetTimeSamples() if not t.is_integer()}
    key_rig(stage, camera, cuts)
    lens = camera.data
    lens.animation_data_clear()
    lens.sensor_fit = "VERTICAL"
    lens.sensor_height = 100 * source.GetVerticalApertureAttr().Get()
    for row in rows:
        t = row["frame"]
        lens.lens = 100 * source.GetFocalLengthAttr().Get(t)
        lens.dof.focus_distance = source.GetFocusDistanceAttr().Get(t)
        lens.dof.aperture_fstop = source.GetFStopAttr().Get(t)
        lens.dof.use_dof = lens.dof.aperture_fstop > 0
        for name in ("lens", "dof.focus_distance", "dof.aperture_fstop", "dof.use_dof"):
            lens.keyframe_insert(name, frame=t)
        scene.view_settings.exposure = source.GetExposureAttr().Get(t)
        scene.keyframe_insert("view_settings.exposure", frame=t)
    linear(lens, cuts)
    linear(scene)
    scene.render.motion_blur_shutter = source.GetShutterCloseAttr().Get() - source.GetShutterOpenAttr().Get()
    for i, frame in enumerate([0, *sorted(cuts)]):
        scene.timeline_markers.new(f"Camera {i + 1}", frame=frame)
    for label, key in (("Breach", "ruptures"), ("Plume", "grid")):
        first = next((r["frame"] for r in rows if r[key]), None)
        if first is not None:
            scene.timeline_markers.new(label, frame=first)


def lighting(scene, stage, rows):
    for i in (1, 2):
        name = f"Sun_{i}"
        sun = UsdLux.DistantLight.Get(stage, "/Shot/" + name)
        data = scene.objects[name].data
        data.energy = sun.GetIntensityAttr().Get()
        data.color = tuple(sun.GetColorAttr().Get())
        data.angle = math.radians(sun.GetAngleAttr().Get())
    if "Flash" in scene.objects:
        flash = scene.objects["Flash"].data
        flash.animation_data_clear()
        source = UsdLux.SphereLight.Get(stage, "/Shot/Flash")
        for r in rows:
            t = r["frame"]
            flash.energy = 4 * math.pi * source.GetIntensityAttr().Get(t)
            flash.color = tuple(source.GetColorAttr().Get(t))
            flash.keyframe_insert("energy", frame=t)
            flash.keyframe_insert("color", frame=t)
        linear(flash)


def arrange(scene):
    groups = {}
    for name in ("Camera and light", "Flight", "Foundry", "Breach and plume", "Drift"):
        group = bpy.data.collections.new(name)
        scene.collection.children.link(group)
        groups[name] = group
    for obj in list(scene.objects):
        if obj.name.startswith("Looks") and not obj.children:
            bpy.data.objects.remove(obj, do_unlink=True)
            continue
        if obj.name in ("Shot", "Render") or not obj.users_collection:
            continue
        target = obj
        while target.parent and target.parent.name != "Shot":
            target = target.parent
        name = target.name
        if name.startswith("Ice_"):
            key = "Drift"
        elif name.startswith("Escort_") or name in ("Actor", "Trails"):
            key = "Flight"
        elif name in ("Breach", "Plume", "Flash"):
            key = "Breach and plume"
        elif name in ("Camera", "Sun_1", "Sun_2"):
            key = "Camera and light"
        else:
            key = "Foundry"
        for group in list(obj.users_collection):
            group.objects.unlink(obj)
        groups[key].objects.link(obj)
    for group in groups.values():
        for obj in group.objects:
            if obj.type == "MESH" and obj.parent:
                obj.name = obj.parent.name + " mesh"


def assemble(root, audio):
    with (root / "Timeline.tsv").open() as source:
        rows = [{k: int(v) for k, v in r.items()} for r in csv.DictReader(source, delimiter="\t")]
    layout = root / "Layout.usda"
    stage = Usd.Stage.Open(str(layout))
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    scene.render.fps = int(stage.GetFramesPerSecond())
    import_breach(root)
    result = bpy.ops.wm.usd_import(filepath=str(layout), import_usd_preview=True, import_visible_only=False,
                                   support_scene_instancing=True, create_world_material=False)
    if result != {"FINISHED"}:
        raise RuntimeError("Cannot load layout")
    scene.frame_start, scene.frame_end = 0, len(rows) - 1
    scene.render.resolution_x, scene.render.resolution_y = 3840, 1608
    scene.render.resolution_percentage = 100
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 128
    scene.render.use_motion_blur = True
    environment(scene, root)
    optics(scene, stage, rows)
    lighting(scene, stage, rows)
    for name in ("Actor", "Flywheel", "Habitat"):
        key_rig(stage, scene.objects[name])
    for i in range(1, 5):
        obj = scene.objects.get(f"Escort_{i}")
        if obj:
            key_rig(stage, obj)
            visibility(obj, [r["escorts"] >= i for r in rows])
    if "Plume" in scene.objects:
        smoke(scene.objects["Plume"], rows)
    trails(scene.objects["Trails"])
    arrange(scene)
    if audio:
        scene.sequence_editor_create().strips.new_sound("Return Vector", str(audio.resolve()), 1, 0)
    hero = max(rows, key=lambda r: r["triangles"])["frame"]
    scene.frame_set(hero)
    bpy.ops.object.select_all(action="DESELECT")
    bpy.context.view_layer.objects.active = scene.camera
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type == "VIEW_3D":
                space = area.spaces.active
                space.region_3d.view_perspective = "CAMERA"
                space.overlay.show_overlays = False
                space.shading.color_type = "MATERIAL"
    return scene


def save(root, scene):
    # Keep every cache, environment image and optional soundtrack relative.
    dest = root / "Periapsis.blend"
    temporary = root / f".assembly-{os.getpid()}.blend"
    versions = bpy.context.preferences.filepaths.save_version
    try:
        bpy.context.preferences.filepaths.save_version = 0
        # Establish Blender's // directory before changing live cache paths.
        if bpy.ops.wm.save_as_mainfile(filepath=str(temporary)) != {"FINISHED"}:
            raise RuntimeError("Blender could not establish the scene directory")
        for item in [*bpy.data.cache_files, *bpy.data.volumes, *bpy.data.images, *bpy.data.sounds]:
            if item.filepath:
                source = Path(bpy.path.abspath(item.filepath)).resolve()
                if not source.is_file():
                    raise FileNotFoundError(source)
                item.filepath = "//" + os.path.relpath(source, root)
        result = bpy.ops.wm.save_as_mainfile(filepath=str(temporary), compress=True, relative_remap=False)
        if result != {"FINISHED"}:
            raise RuntimeError("Blender save failed")
        os.replace(temporary, dest)
    finally:
        bpy.context.preferences.filepaths.save_version = versions
        temporary.unlink(missing_ok=True)
    print("Saved", dest, scene.frame_end + 1, "frames")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("directory", type=Path)
    parser.add_argument("--score", type=Path)
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
    directory = args.directory.resolve()
    save(directory, assemble(directory, args.score))

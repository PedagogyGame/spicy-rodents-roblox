# D56 line B. Usage (bpy, CPU): taskset -c 2,3 <venv>/python -I tools/ground/engine/render_sink.py --blend build/heroes/rodent/rodent.blend --out <dir>
# (rodent.blend from tools/blender/heroes/build_all.sh rodent). Compare the sunk renders with the owner screenshots.
# Render the Spicy Rodent hero (rodent.blend) on a grass plane: bind pose, Idle frame 0 as authored, Idle frame 0
# without its Root channel (what the engine shows: the Root key is dropped), and that pose sunk 0.3 / 0.5 st.
import bpy, math, sys, os
from mathutils import Vector, Matrix
OUT = sys.argv[sys.argv.index('--out') + 1]
os.makedirs(OUT, exist_ok=True)
bpy.ops.wm.open_mainfile(filepath=sys.argv[sys.argv.index('--blend') + 1])
sc = bpy.context.scene
sc.render.engine = 'CYCLES'
sc.cycles.device = 'CPU'
sc.cycles.samples = 24
sc.render.resolution_x, sc.render.resolution_y = 900, 585
sc.render.film_transparent = False
arm = bpy.data.objects['Rig']
# ground: a big plane, grass-green, at z = 0 (moved for the sunk renders)
bpy.ops.mesh.primitive_plane_add(size=200, location=(0, 0, 0))
ground = bpy.context.active_object
gm = bpy.data.materials.new('Grass'); gm.use_nodes = True
bsdf = gm.node_tree.nodes.get('Principled BSDF')
bsdf.inputs['Base Color'].default_value = (0.20, 0.33, 0.10, 1); bsdf.inputs['Roughness'].default_value = 0.9
ground.data.materials.append(gm)
# light and sky
bpy.ops.object.light_add(type='SUN', location=(0, 0, 10)); sun = bpy.context.active_object
sun.data.energy = 3.5; sun.rotation_euler = (math.radians(40), math.radians(15), math.radians(30))
w = bpy.data.worlds.new('Sky') if sc.world is None else sc.world
sc.world = w; w.use_nodes = True
bg = w.node_tree.nodes.get('Background'); bg.inputs['Color'].default_value = (0.55, 0.7, 0.9, 1); bg.inputs['Strength'].default_value = 0.8
bpy.ops.object.camera_add(); cam = bpy.context.active_object; sc.camera = cam
cam.data.lens = 35

def aim(loc, target=(0, 0.2, 0.5)):
    cam.location = loc
    d = Vector(target) - Vector(loc)
    cam.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()

# Roblox -Z forward = Blender -Y. Owner_5/7: from the body's left-behind, camera ~1.5 st up, ~7 st away.
VIEWS = {
    'side_low': (( -6.5, 2.5, 1.6), (0, 0.2, 0.5)),
    'front_low': ((0.6, -6.0, 1.0), (0, 0.0, 0.5)),
    'top_oblique': ((-3.0, 5.5, 5.0), (0, 0.2, 0.4)),
}
def pose_basis():
    return {pb.name: pb.matrix_basis.copy() for pb in arm.pose.bones}
def set_pose(basis, drop_root=False):
    ad = arm.animation_data
    if ad: ad.action = None
    for pb in arm.pose.bones:
        pb.matrix_basis = basis.get(pb.name, Matrix.Identity(4)) if basis else Matrix.Identity(4)
    if drop_root:
        arm.pose.bones['Root'].matrix_basis = Matrix.Identity(4)
    bpy.context.view_layer.update()

act = bpy.data.actions['Idle']
arm.animation_data_create(); arm.animation_data.action = act
try:
    slot = act.slots[0]; arm.animation_data.action_slot = slot
except Exception:
    pass
sc.frame_set(1)
idle0 = pose_basis()
print('Root basis at Idle frame 1:', [round(v, 3) for v in idle0['Root'].to_translation()], [round(math.degrees(a), 1) for a in idle0['Root'].to_euler()])
cases = [('bind', None, False, 0.0), ('idle_authored', idle0, False, 0.0), ('idle_engine', idle0, True, 0.0),
         ('idle_engine_sunk030', idle0, True, 0.30), ('idle_engine_sunk050', idle0, True, 0.50)]
for name, basis, drop, sink in cases:
    set_pose(basis, drop)
    ground.location.z = sink  # the ground raised = the body sunk by `sink`
    for v, (loc, tgt) in VIEWS.items():
        if sink > 0 and v == 'top_oblique':
            pass
        aim(loc, tgt)
        sc.render.filepath = os.path.join(OUT, f'{name}_{v}.png')
        bpy.ops.render.render(write_still=True)
        print('wrote', sc.render.filepath)

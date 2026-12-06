"""Génère tous les modèles 3D low-poly du jeu, en code, et les exporte en .glb.

Usage (Blender en ligne de commande ou module bpy) :
    blender --background --python tools/blender/generate_models.py -- assets/models
    python tools/blender/generate_models.py assets/models      (avec le module bpy)

Convention : 1 unité = 1 case de la grille, origine au centre de la case, au sol.
Pas de textures : des couleurs unies tirées de la palette ci-dessous.
"""

import math
import os
import sys

import bpy

PALETTE = {
    "sol": (0.36, 0.38, 0.44),
    "sol_joint": (0.27, 0.28, 0.33),
    "mur": (0.24, 0.25, 0.31),
    "mur_haut": (0.31, 0.32, 0.40),
    "bois": (0.55, 0.35, 0.17),
    "bois_fonce": (0.36, 0.22, 0.11),
    "or": (0.95, 0.76, 0.31),
    "metal": (0.79, 0.80, 0.82),
    "metal_fonce": (0.29, 0.29, 0.31),
    "pierre": (0.55, 0.56, 0.60),
    "pierre_fonce": (0.40, 0.41, 0.45),
    "mousse": (0.42, 0.55, 0.32),
    "yeux": (0.31, 0.95, 0.88),
    "peau": (0.95, 0.76, 0.49),
    "rouge": (0.75, 0.22, 0.17),
    "bleu": (0.18, 0.53, 0.87),
    "argent": (0.65, 0.70, 0.76),
    "violet": (0.42, 0.25, 0.63),
    "flamme": (1.0, 0.55, 0.15),
}
EMISSIVE = {"yeux": 4.0, "violet": 1.5, "flamme": 6.0, "or": 0.3}

_materials = {}


def mat(name):
    if name in _materials:
        return _materials[name]
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes["Principled BSDF"]
    # La palette est en sRGB (comme un sélecteur de couleur) ; Blender attend du linéaire.
    col = tuple(c ** 2.2 for c in PALETTE[name]) + (1.0,)
    bsdf.inputs["Base Color"].default_value = col
    bsdf.inputs["Roughness"].default_value = 0.35 if name in ("metal", "or", "argent") else 0.85
    bsdf.inputs["Metallic"].default_value = 0.8 if name in ("metal", "or", "argent") else 0.0
    if name in EMISSIVE:
        bsdf.inputs["Emission Color"].default_value = col
        bsdf.inputs["Emission Strength"].default_value = EMISSIVE[name]
    _materials[name] = m
    return m


def reset():
    bpy.ops.object.select_all(action="SELECT")
    bpy.ops.object.delete()


def _finish(obj, material):
    obj.data.materials.clear()
    obj.data.materials.append(mat(material))
    for p in obj.data.polygons:
        p.use_smooth = False
    return obj


def box(size, loc, material, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    o = bpy.context.active_object
    o.scale = size
    bpy.ops.object.transform_apply(scale=True)
    return _finish(o, material)


def cyl(radius, depth, loc, material, verts=8, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cylinder_add(vertices=verts, radius=radius, depth=depth, location=loc, rotation=rot)
    return _finish(bpy.context.active_object, material)


def cone(r1, r2, depth, loc, material, verts=6, rot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cone_add(vertices=verts, radius1=r1, radius2=r2, depth=depth, location=loc, rotation=rot)
    return _finish(bpy.context.active_object, material)


def ball(radius, loc, material, subdiv=1):
    bpy.ops.mesh.primitive_ico_sphere_add(subdivisions=subdiv, radius=radius, location=loc)
    return _finish(bpy.context.active_object, material)


def export(name, out_dir):
    bpy.ops.object.select_all(action="SELECT")
    objs = bpy.context.selected_objects
    bpy.context.view_layer.objects.active = objs[0]
    if len(objs) > 1:
        bpy.ops.object.join()
    obj = bpy.context.active_object
    obj.name = name
    # Origine au sol, au centre de la case
    bpy.context.scene.cursor.location = (0, 0, 0)
    bpy.ops.object.origin_set(type="ORIGIN_CURSOR")
    path = os.path.join(out_dir, name + ".glb")
    bpy.ops.export_scene.gltf(filepath=path, export_format="GLB", use_selection=True, export_apply=True)
    print("  ->", path)
    reset()


# Remarque : Blender a l'axe Z vers le haut ; l'export glTF le convertit en Y vers le haut pour Godot.

def make_sol():
    box((0.98, 0.98, 0.1), (0, 0, -0.05), "sol")
    box((0.44, 0.44, 0.02), (-0.24, -0.24, 0.005), "sol_joint")
    box((0.44, 0.44, 0.02), (0.24, 0.24, 0.005), "sol_joint")


def make_mur():
    box((1.0, 1.0, 1.1), (0, 0, 0.55), "mur")
    box((1.04, 1.04, 0.12), (0, 0, 1.16), "mur_haut")
    for i, (x, z) in enumerate([(-0.25, 0.3), (0.2, 0.7), (-0.15, 0.95)]):
        box((0.35, 1.02, 0.12), (x, 0, z), "pierre_fonce")


def make_tresor():
    box((0.6, 0.42, 0.3), (0, 0, 0.15), "bois")
    cyl(0.21, 0.6, (0, 0, 0.3), "bois_fonce", verts=8, rot=(0, math.pi / 2, 0))
    box((0.64, 0.08, 0.5), (0, 0, 0.27), "or")
    for x in (-0.12, 0.05, 0.16):
        cyl(0.06, 0.02, (x, 0.0, 0.53), "or", verts=8)


def make_piques_base():
    box((0.9, 0.9, 0.06), (0, 0, 0.03), "metal_fonce")
    for ix in range(3):
        for iy in range(3):
            cyl(0.07, 0.02, (-0.27 + ix * 0.27, -0.27 + iy * 0.27, 0.065), "sol_joint", verts=6)


def make_piques_pointes():
    for ix in range(3):
        for iy in range(3):
            cone(0.07, 0.0, 0.45, (-0.27 + ix * 0.27, -0.27 + iy * 0.27, 0.225), "metal", verts=5)


def make_golem():
    box((0.62, 0.48, 0.55), (0, 0, 0.75), "pierre")  # torse
    box((0.5, 0.42, 0.25), (0, 0, 0.38), "pierre_fonce")  # bassin
    box((0.22, 0.24, 0.32), (-0.15, 0, 0.13), "pierre_fonce")  # jambes
    box((0.22, 0.24, 0.32), (0.15, 0, 0.13), "pierre_fonce")
    box((0.2, 0.22, 0.6), (-0.43, 0, 0.62), "pierre")  # bras
    box((0.2, 0.22, 0.6), (0.43, 0, 0.62), "pierre")
    box((0.26, 0.28, 0.2), (-0.45, 0, 0.27), "pierre_fonce")  # poings
    box((0.26, 0.28, 0.2), (0.45, 0, 0.27), "pierre_fonce")
    box((0.34, 0.32, 0.26), (0, 0, 1.15), "pierre")  # tête
    box((0.07, 0.04, 0.05), (-0.08, -0.165, 1.17), "yeux")
    box((0.07, 0.04, 0.05), (0.08, -0.165, 1.17), "yeux")
    box((0.3, 0.5, 0.08), (-0.1, 0, 1.06), "mousse", rot=(0, 0.3, 0))
    box((0.25, 0.5, 0.06), (0.2, 0, 0.98), "mousse", rot=(0, -0.2, 0))


def _heros_corps(armure, casque_col, plume=None):
    cyl(0.16, 0.3, (0, 0, 0.22), "bois_fonce", verts=8)  # jambes / pantalon
    cyl(0.2, 0.32, (0, 0, 0.52), armure, verts=8)  # torse
    ball(0.17, (0, 0, 0.86), "peau", subdiv=1)  # tête
    box((0.05, 0.02, 0.05), (-0.06, -0.16, 0.88), "metal_fonce")  # yeux
    box((0.05, 0.02, 0.05), (0.06, -0.16, 0.88), "metal_fonce")
    cyl(0.185, 0.1, (0, 0, 0.98), casque_col, verts=8)  # casque
    if plume:
        cone(0.05, 0.0, 0.22, (0, 0.03, 1.13), plume, verts=5)
    cyl(0.06, 0.28, (-0.25, 0, 0.52), armure, verts=6)  # bras
    cyl(0.06, 0.28, (0.25, 0, 0.52), armure, verts=6)


def make_guerrier():
    _heros_corps("rouge", "metal")
    box((0.05, 0.03, 0.42), (0.3, -0.08, 0.6), "metal")  # épée
    box((0.16, 0.05, 0.04), (0.3, -0.08, 0.4), "bois_fonce")


def make_chevalier():
    _heros_corps("argent", "argent", plume="bleu")
    box((0.06, 0.32, 0.36), (-0.3, -0.02, 0.5), "bleu")  # bouclier
    box((0.05, 0.03, 0.46), (0.3, -0.08, 0.62), "metal")
    box((0.16, 0.05, 0.04), (0.3, -0.08, 0.4), "or")


def make_portail():
    box((0.9, 0.9, 0.05), (0, 0, 0.025), "violet")
    for x in (-0.38, 0.38):
        box((0.16, 0.16, 1.0), (x, 0.38, 0.5), "pierre")
    box((0.92, 0.18, 0.16), (0, 0.38, 1.05), "pierre")


def make_torche():
    cyl(0.04, 0.35, (0, 0, 0.18), "bois_fonce", verts=6)
    cone(0.08, 0.0, 0.2, (0, 0, 0.45), "flamme", verts=5)


MODELS = {
    "sol": make_sol,
    "mur": make_mur,
    "tresor": make_tresor,
    "piques_base": make_piques_base,
    "piques_pointes": make_piques_pointes,
    "golem": make_golem,
    "guerrier": make_guerrier,
    "chevalier": make_chevalier,
    "portail": make_portail,
    "torche": make_torche,
}


def main():
    argv = sys.argv
    args = argv[argv.index("--") + 1:] if "--" in argv else argv[1:]
    out_dir = os.path.abspath(args[0] if args else "assets/models")
    os.makedirs(out_dir, exist_ok=True)
    reset()
    for name, fn in MODELS.items():
        print("Génération :", name)
        fn()
        export(name, out_dir)


if __name__ == "__main__":
    main()

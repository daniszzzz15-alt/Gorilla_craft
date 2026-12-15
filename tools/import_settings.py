"""Writes Godot .import files before the first import: GPU compression with mip-maps for the
textures, and models imported as they are (no mesh compression, no generated LODs).

    python3 import_settings.py
"""
import glob, os

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
TEXTURE = """[remap]

importer="texture"
type="CompressedTexture2D"

[params]

compress/mode=2
compress/high_quality=true
compress/normal_map=2
mipmaps/generate=true
process/fix_alpha_border=true
detect_3d/compress_to=0
"""
MODEL = """[remap]

importer="scene"
type="PackedScene"

[params]

meshes/ensure_tangents=false
meshes/generate_lods=false
meshes/create_shadow_meshes=false
meshes/light_baking=0
meshes/force_disable_compression=true
animation/import=false
"""

for path in glob.glob(os.path.join(ROOT, "textures", "*.png")):
    if not os.path.basename(path).startswith("shadow_"):
        open(path + ".import", "w").write(TEXTURE)
for path in glob.glob(os.path.join(ROOT, "models", "*.glb")):
    open(path + ".import", "w").write(MODEL)

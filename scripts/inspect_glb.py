#!/usr/bin/env python3
"""Dump glTF/GLB structure: node tree, meshes, skins, animations."""
import json, os, struct, sys

def parse_glb(path):
    with open(path, "rb") as f:
        data = f.read()
    assert data[:4] == b"glTF", f"bad magic {data[:4]}"
    version, length = struct.unpack("<II", data[4:12])
    off = 12
    json_data = None
    while off < len(data):
        clen, ctype = struct.unpack("<II", data[off:off+8])
        chunk = data[off+8:off+8+clen]
        if ctype == 0x4E4F534A:  # JSON
            json_data = json.loads(chunk)
            break
        off += 8 + clen
    return json_data

def node_tree(path, g):
    nodes = g.get("nodes", [])
    meshes = g.get("meshes", [])
    skins = g.get("skins", [])
    anims = g.get("animations", [])
    name = g.get("asset", {}).get("generator", "")

    def mesh_info(mi):
        parts = []
        for p in meshes[mi].get("primitives", []):
            mat = p.get("material")
            matn = g.get("materials", [{}])[mat].get("name", str(mat)) if mat is not None else "none"
            parts.append(f"{meshes[mi].get('name', f'mesh{mi}')}[{matn}]")
        return parts

    def walk(idx, depth):
        n = nodes[idx]
        nm = n.get("name", f"node{idx}")
        pad = "  " * depth
        extra = []
        if "mesh" in n:
            extra.append("MESH:" + ",".join(mesh_info(n["mesh"])))
        if "skin" in n:
            extra.append(f"SKIN:{skins[n['skin']].get('name', '')} joints={len(skins[n['skin']].get('joints', []))}")
        if "translation" in n and any(v != 0 for v in n["translation"]):
            extra.append("t=" + str([round(v, 3) for v in n["translation"]]))
        print(f"{pad}- {nm} {' '.join(extra)}")
        for c in n.get("children", []):
            walk(c, depth + 1)

    print(f"== {os.path.basename(path)} | gen={name}")
    print(f"   nodes={len(nodes)} meshes={len(meshes)} skins={len(skins)} animations={len(anims)} materials={len(g.get('materials', []))}")
    # roots
    roots = [i for i, n in enumerate(nodes) if "parent" not in n]
    for r in roots:
        walk(r, 0)
    for a in anims:
        chans = len(a.get("channels", []))
        print(f"   ANIM: {a.get('name', '?')} ({chans} channels)")
    print()

if __name__ == "__main__":
    for p in sys.argv[1:]:
        try:
            node_tree(p, parse_glb(p))
        except Exception as e:
            print(f"ERROR {p}: {e}")

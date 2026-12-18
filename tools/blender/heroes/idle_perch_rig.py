"""Write tests/lib/IdlePerchRig.luau: the squirrel rig's back, legs, paws and tail at the Idle clip's first frame, for
tests/unit/idle.spec.luau (owner D55: on a wire the paws stay on the line whatever the idle layer does).

  python3 -I tools/blender/heroes/idle_perch_rig.py [--clips build/heroes/squirrel/clips] [--out tests/lib/IdlePerchRig.luau]

Numpy only (motion_pose.py). Needs the built hero's exported clips (build_hero.py). For each bone from the Root
to the toes: its parent, its joint (head) at rest, where its segment ends (tail) and the clip's Bone.Transform
at 0 s (a rotation as nine numbers, row-major, and an offset), in Roblox axes and studs, the model's own frame
(the feet point at the origin). Animation/AnimationDriver holds the Idle clip at this frame on a narrow perch
(heroIdle), and Animation/Liveliness's P.perch.adduct was solved on it.
"""
import argparse
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import motion_pose as mp  # noqa: E402

BONES = ["Root", "Hips", "Spine1", "Spine2", "Spine3", "Chest"]
for leg in ("FrontL", "FrontR", "BackL", "BackR"):
    BONES += [f"{leg}_{seg}" for seg in ("Upper", "Lower", "Foot", "Toe")]
BONES += [f"Tail{i}" for i in range(1, 9)]


def num(x):
    v = round(float(x), 6)
    return "0" if v == 0 else repr(v)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--clips", default="build/heroes/squirrel/clips")
    ap.add_argument("--out", default="tests/lib/IdlePerchRig.luau")
    opts = ap.parse_args()
    clips = mp.load_clips(opts.clips)
    idle = clips["Idle"]
    rig = mp.Rig(idle.doc["bones"])
    pose = idle.sample(0.0)
    lines = [
        "--!strict",
        "-- WRITTEN BY tools/blender/heroes/idle_perch_rig.py (do not edit): the squirrel rig's back, legs, paws, tail at",
        "-- the Idle clip's first frame (what Animation/AnimationDriver holds on a narrow perch), Roblox axes, studs,",
        "-- the model's own frame. Per bone: parent, head (the joint at rest), tail (where the segment ends) and the",
        "-- clip's Bone.Transform there: R (row-major) and t.",
        "",
        "export type Bone = { name: string, parent: string?, head: { number }, tail: { number }, R: { number }, t: { number } }",
        "",
        "return {",
    ]
    for name in BONES:
        R, t = pose[name]
        parent = rig.parent[name]
        lines.append("\t{")
        lines.append(f'\t\tname = "{name}",')
        lines.append(f'\t\tparent = {"nil" if parent is None else chr(34) + parent + chr(34)},')
        lines.append("\t\thead = { " + ", ".join(num(v) for v in rig.head[name]) + " },")
        lines.append("\t\ttail = { " + ", ".join(num(v) for v in rig.tail[name]) + " },")
        lines.append("\t\tR = { " + ", ".join(num(v) for v in R.reshape(-1)) + " },")
        lines.append("\t\tt = { " + ", ".join(num(v) for v in t) + " },")
        lines.append("\t},")
    lines.append("} :: { Bone }")
    with open(opts.out, "w") as fh:
        fh.write("\n".join(lines) + "\n")
    print(f"wrote {opts.out} ({len(BONES)} bones)")


if __name__ == "__main__":
    main()

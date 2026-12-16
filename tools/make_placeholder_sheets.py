#!/usr/bin/env python3
"""make_placeholder_sheets.py: builds PLACEHOLDER sprite sheets for Eli.

Real art will come from Aseprite (see design/art-pipeline.md). Until then this
script draws simple sheets so the layered "paper doll" code can be seen
working in the game:

  art/eli/body/body.png                Mitch's prototype Eli, nudged a little per
                                       frame so every animation looks different
  art/eli/<layer>/<item id>.png        a simple shape for each piece of gear
                                       (helmet band on the head, plate on the
                                       chest...) painted partly in the magenta
                                       accent KEY colours, so the accent shader
                                       visibly recolours them

Which items get a sheet: every row of design/content/armor.csv and weapons.csv
whose status is approved or implemented (the rows the game loads).

Every sheet uses the same grid: 64x80 frames, 6 columns, one row per animation
(10 rows), so 384x800 pixels. Eli's feet stand on the line 8 px above the
bottom of each frame (y = 72).

Needs Python 3 and Pillow (pip install pillow). Run from anywhere:
    python tools/make_placeholder_sheets.py
To rebuild the 1x body reference from a 3x upscaled drawing first:
    python tools/make_placeholder_sheets.py --reference-from path/to/eli_3x.png
It overwrites the sheets it makes, so don't point it at real art.
(tools/.gdignore keeps Godot from looking inside this folder.)
"""

import argparse
import csv
import math
import os

from PIL import Image, ImageDraw

# ---------------------------------------------------------------- the shared grid
# Keep these in sync with scripts/eli_sprite.gd (FRAME_SIZE, FEET_FROM_TOP,
# SHEET_COLUMNS, ANIMATIONS) and design/art-pipeline.md.
FRAME_W, FRAME_H = 64, 80
FEET_Y = 72                  # feet line, in pixels from the top of a frame
COLUMNS = 6
ANIMATIONS = [               # (name, frame count), in sheet-row order
    ("idle", 4),
    ("step", 4),
    ("shoot", 3),
    ("charge", 4),
    ("swing", 6),
    ("cast", 4),
    ("hurt", 2),
    ("defeat", 5),
    ("teleport_in", 6),
    ("teleport_out", 6),
]

# The 1x body drawing is 38x65. It sits centred in the frame with its feet on
# the feet line: x = (64 - 38) / 2 = 13, y = 72 - 65 = 7.
BODY_SIZE = (38, 65)
BODY_POS = (13, 7)
# Rows of the frame above this belong to the "upper body" (they bob and lean);
# rows below are the legs, which stay planted.
WAIST_Y = BODY_POS[1] + 45

# ---------------------------------------------------------------- colours
# The three reserved accent key colours. The accent shader swaps exactly these
# for the item's card colour, so never shade, blend or blur them.
KEY_LIGHT = (255, 0, 255, 255)   # #FF00FF
KEY_MID = (200, 0, 200, 255)     # #C800C8
KEY_DARK = (140, 0, 140, 255)    # #8C008C
KEYS = {KEY_LIGHT, KEY_MID, KEY_DARK}

OUTLINE = (24, 26, 34, 255)
STEEL_DARK = (58, 64, 78, 255)
STEEL = (96, 106, 124, 255)
STEEL_LIGHT = (156, 166, 184, 255)
BLADE = (205, 215, 228, 255)
WOOD = (110, 72, 40, 255)
WOOD_DARK = (70, 44, 24, 255)
CHAIN = (120, 112, 96, 255)
FLASH = (255, 246, 190, 255)
BEAM = (190, 245, 255, 255)

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ART_DIR = os.path.join(ROOT, "art", "eli")
REFERENCE = os.path.join(ART_DIR, "reference", "eli_prototype_38x65.png")
CONTENT_DIR = os.path.join(ROOT, "design", "content")
PLAYABLE = {"approved", "implemented"}


# ---------------------------------------------------------------- small drawing helpers

def blank():
    """An empty, fully transparent frame."""
    return Image.new("RGBA", (FRAME_W, FRAME_H), (0, 0, 0, 0))


def b(x, y):
    """Body coordinates (0-37, 0-64 on the 38x65 drawing) -> frame coordinates."""
    return (x + BODY_POS[0], y + BODY_POS[1])


def box(draw, x0, y0, x1, y1, fill, outline=None):
    """A filled rectangle in BODY coordinates, both corners included."""
    draw.rectangle([b(x0, y0), b(x1, y1)], fill=fill, outline=outline)


def tint(img, rgb, amount):
    """Mixes every pixel `amount` (0-1) of the way toward `rgb`, keeping its
    transparency. Key-colour pixels are left exactly as they are, or the
    shader would no longer recognise them."""
    if amount <= 0:
        return img
    out = img.copy()
    px = out.load()
    for y in range(out.height):
        for x in range(out.width):
            r, g, bl, a = px[x, y]
            if a == 0 or (r, g, bl, a) in KEYS:
                continue
            px[x, y] = (
                round(r + (rgb[0] - r) * amount),
                round(g + (rgb[1] - g) * amount),
                round(bl + (rgb[2] - bl) * amount),
                a,
            )
    return out


def shifted(img, dx, dy):
    """The image moved by whole pixels (what falls off the edge is lost)."""
    out = blank()
    out.paste(img, (dx, dy), img)
    return out


# ---------------------------------------------------------------- motion per frame
# Each animation is the same drawing moved a little per frame. The SAME motion
# is applied to the body and to every gear layer, so the gear stays on him.
# Per frame: (whole_dx, whole_dy, upper_dx, upper_dy, effect)
#   whole_*: moves everything; upper_*: moves only the part above the waist
#   effect:  None, ("light", amount), ("red", amount), ("dark", amount),
#            ("squash", scale), ("beam", width), "scan", "empty"
MOTION = {
    "idle": [(0, 0, 0, 0, None), (0, 0, 0, 0, None), (0, 0, 0, 1, None), (0, 0, 0, 1, None)],
    "step": [(0, -3, 0, 0, None), (0, -1, 0, 0, None), (0, 0, 0, 1, None), (0, 0, 0, 0, None)],
    "shoot": [(0, 0, -2, 0, None), (0, 0, -1, 0, None), (0, 0, 0, 0, None)],
    "charge": [(0, 0, 0, 0, None), (0, 0, 0, 1, ("light", 0.2)), (0, 0, 0, 0, None), (0, 0, 0, 1, ("light", 0.35))],
    "swing": [(0, 0, -1, 0, None), (0, 0, -2, 0, None), (0, 0, 2, 0, None),
              (0, 0, 3, 0, None), (0, 0, 2, 0, None), (0, 0, 1, 0, None)],
    "cast": [(0, 0, 0, 0, None), (0, 0, 0, -1, ("light", 0.15)), (0, 0, 0, -2, ("light", 0.35)), (0, 0, 0, -1, ("light", 0.15))],
    "hurt": [(-3, 0, 0, 0, ("red", 0.45)), (-2, 0, 0, 0, None)],
    "defeat": [(-1, 0, 0, 1, ("dark", 0.1)), (-2, 0, 0, 0, ("squash", 0.8)), (-3, 0, 0, 0, ("squash", 0.6)),
               (-4, 0, 0, 0, ("squash", 0.45)), (-4, 0, 0, 0, ("squash", 0.35))],
    "teleport_in": [(0, 0, 0, 0, ("beam", 2)), (0, 0, 0, 0, ("beam", 6)), (0, 0, 0, 0, "scan"),
                    (0, 0, 0, 0, ("light", 0.5)), (0, 0, 0, 0, ("light", 0.2)), (0, 0, 0, 0, None)],
    "teleport_out": [(0, 0, 0, 0, ("light", 0.2)), (0, 0, 0, 0, ("light", 0.5)), (0, 0, 0, 0, "scan"),
                     (0, 0, 0, 0, ("beam", 6)), (0, 0, 0, 0, ("beam", 2)), (0, 0, 0, 0, "empty")],
}


def apply_motion(img, anim, frame, is_body):
    """Moves and recolours one frame's drawing for this animation frame."""
    whole_dx, whole_dy, upper_dx, upper_dy, effect = MOTION[anim][frame]
    # Split at the waist so the upper body can bob or lean on planted legs.
    upper = img.crop((0, 0, FRAME_W, WAIST_Y))
    legs = img.crop((0, WAIST_Y, FRAME_W, FRAME_H))
    out = blank()
    out.paste(legs, (0, WAIST_Y), legs)
    out.paste(upper, (upper_dx, upper_dy), upper)
    out = shifted(out, whole_dx, whole_dy)

    if effect is None:
        return out
    if effect == "empty":
        return blank()
    if effect == "scan":
        # Every other row missing, half lit: Eli flickering in or out.
        out = tint(out, (220, 250, 255), 0.5)
        px = out.load()
        for y in range(0, FRAME_H, 2):
            for x in range(FRAME_W):
                px[x, y] = (0, 0, 0, 0)
        return out
    kind, value = effect
    if kind == "light":
        return tint(out, (255, 255, 255), value)
    if kind == "red":
        return tint(out, (255, 70, 70), value)
    if kind == "dark":
        return tint(out, (20, 20, 30), value)
    if kind == "squash":
        # Squashed down onto the feet line (nearest-neighbour keeps pixels sharp),
        # and darker the further he falls.
        top = out.crop((0, 0, FRAME_W, FEET_Y))
        new_h = max(1, round(FEET_Y * value))
        top = top.resize((FRAME_W, new_h), Image.NEAREST)
        squashed = blank()
        squashed.paste(top, (0, FEET_Y - new_h), top)
        return tint(squashed, (20, 20, 30), (1.0 - value) * 0.7)
    if kind == "beam":
        # A teleport beam. Only the body layer draws it; gear is hidden.
        beam = blank()
        if is_body:
            d = ImageDraw.Draw(beam)
            half = value // 2
            d.rectangle([FRAME_W // 2 - half, BODY_POS[1], FRAME_W // 2 + max(half, 1) - 1, FEET_Y - 1], fill=BEAM)
        return beam
    raise ValueError("unknown effect %r" % (effect,))


# ---------------------------------------------------------------- gear drawings
# Each function draws one piece of gear in its resting spot, in a 64x80 frame.
# `anim` and `frame` are passed in so weapons can change pose (swing, muzzle flash).

def draw_helmet(d, anim, frame):
    box(d, 10, 9, 30, 11, STEEL, OUTLINE)        # headband over the hair
    box(d, 18, 9, 22, 10, KEY_MID)                # badge on the band
    box(d, 10, 12, 13, 19, STEEL_DARK, OUTLINE)   # ear piece (left)
    box(d, 27, 12, 30, 19, STEEL_DARK, OUTLINE)   # ear piece (right)
    box(d, 11, 14, 12, 15, KEY_LIGHT)             # ear light
    box(d, 13, 14, 28, 17, OUTLINE)               # visor frame
    box(d, 14, 15, 27, 15, KEY_LIGHT)             # visor glass (light)
    box(d, 14, 16, 27, 16, KEY_DARK)              # visor glass (dark)


def draw_breastplate(d, anim, frame):
    box(d, 13, 24, 28, 37, STEEL, OUTLINE)        # the plate
    box(d, 14, 25, 27, 26, STEEL_LIGHT)           # top highlight
    box(d, 18, 28, 23, 32, KEY_MID, OUTLINE)      # chest emblem
    box(d, 20, 29, 21, 30, KEY_LIGHT)
    box(d, 14, 35, 27, 35, KEY_DARK)              # trim along the bottom


def draw_amulet(d, anim, frame):
    d.line([b(15, 23), b(19, 27)], fill=CHAIN)    # chain, left half
    d.line([b(26, 23), b(22, 27)], fill=CHAIN)    # chain, right half
    box(d, 19, 27, 22, 30, KEY_DARK)              # gem setting
    box(d, 20, 28, 21, 29, KEY_LIGHT)             # the gem


def draw_greaves(d, anim, frame):
    for x0, x1 in ((11, 19), (24, 32)):           # one plate per leg
        box(d, x0, 45, x1, 55, STEEL, OUTLINE)
        box(d, x0 + 1, 46, x1 - 1, 48, KEY_MID)   # knee pad
        box(d, x0 + 1, 53, x1 - 1, 53, KEY_DARK)  # stripe near the ankle


def draw_boots(d, anim, frame):
    box(d, 7, 58, 15, 64, STEEL_DARK, OUTLINE)    # left boot
    box(d, 26, 58, 34, 64, STEEL_DARK, OUTLINE)   # right boot
    box(d, 8, 61, 10, 63, KEY_LIGHT)              # toe caps
    box(d, 31, 61, 33, 63, KEY_LIGHT)
    box(d, 8, 59, 14, 59, KEY_DARK)               # cuffs
    box(d, 27, 59, 33, 59, KEY_DARK)


def draw_ranged(d, anim, frame, family):
    """A ranged weapon on Eli's front arm (the right side of the drawing)."""
    if family == "magic":
        # A wand: a stick held up and forward, with an orb on top.
        d.line([(46, 47), (55, 35)], fill=WOOD_DARK, width=3)
        d.line([(46, 46), (55, 34)], fill=WOOD)
        d.rectangle([54, 29, 59, 34], fill=KEY_MID, outline=OUTLINE)
        d.rectangle([55, 30, 57, 32], fill=KEY_LIGHT)
        muzzle = (57, 31)
    elif family == "human":
        # A crossbow: wooden stock and a bow across the front.
        d.rectangle([43, 41, 58, 43], fill=WOOD, outline=WOOD_DARK)
        d.line([(56, 34), (56, 50)], fill=STEEL_DARK, width=2)
        d.rectangle([47, 41, 49, 43], fill=KEY_DARK)
        muzzle = (60, 42)
    else:
        # Arm cannon (Buster, tech guns).
        d.rectangle([43, 39, 59, 46], fill=STEEL, outline=OUTLINE)
        d.rectangle([44, 40, 58, 40], fill=STEEL_LIGHT)
        d.rectangle([44, 42, 58, 43], fill=KEY_MID)           # stripe
        d.rectangle([44, 40, 46, 45], fill=KEY_DARK)          # back band
        d.rectangle([58, 40, 59, 45], fill=KEY_LIGHT)         # muzzle ring
        muzzle = (61, 42)
    if anim == "shoot" and frame == 0:
        mx, my = muzzle
        d.rectangle([mx, my - 2, min(mx + 3, FRAME_W - 1), my + 2], fill=FLASH)   # muzzle flash


# Melee poses: (pivot x, pivot y, angle in degrees). 0 = pointing right,
# -90 = straight up (screen y grows downward).
MELEE_REST = (17, 45, -100)
MELEE_SWING = [(17, 45, -125), (22, 40, -80), (32, 38, -40), (40, 40, 0), (40, 44, 35), (24, 45, 70)]


def draw_melee(d, anim, frame, family):
    """A melee weapon in Eli's back hand (the left side of the drawing)."""
    px, py, angle = MELEE_SWING[frame] if anim == "swing" else MELEE_REST
    a = math.radians(angle)
    ux, uy = math.cos(a), math.sin(a)

    def along(dist):
        return (round(px + ux * dist), round(py + uy * dist))

    if family == "human":
        # Hatchet / sledge: a wooden handle with a heavy head at the end.
        d.line([along(-4), along(16)], fill=WOOD, width=2)
        hx, hy = along(16)
        d.rectangle([hx - 3, hy - 3, hx + 3, hy + 3], fill=STEEL, outline=OUTLINE)
        d.rectangle([hx - 1, hy - 1, hx + 1, hy + 1], fill=KEY_DARK)
    else:
        # A blade: grip, crossguard, then the blade with an accent fuller.
        d.line([along(-5), along(0)], fill=OUTLINE, width=2)            # grip
        d.line([along(2), along(26)], fill=OUTLINE, width=4)            # blade outline
        d.line([along(2), along(26)], fill=BLADE, width=2)              # blade
        d.line([along(4), along(20)], fill=KEY_LIGHT, width=1)          # fuller (accent)
        gx, gy = along(1)
        d.line([(round(gx - uy * 4), round(gy + ux * 4)), (round(gx + uy * 4), round(gy - ux * 4))],
               fill=KEY_MID, width=2)                                   # crossguard
        d.point(along(-6), fill=KEY_DARK)                               # pommel


# ---------------------------------------------------------------- building sheets

def build_sheet(draw_rest, is_body=False):
    """Draws every frame of every animation into one 384x800 sheet.
    draw_rest(anim, frame) returns that frame's drawing before motion."""
    sheet = Image.new("RGBA", (COLUMNS * FRAME_W, len(ANIMATIONS) * FRAME_H), (0, 0, 0, 0))
    for row, (anim, count) in enumerate(ANIMATIONS):
        assert len(MOTION[anim]) == count, "MOTION[%s] needs %d frames" % (anim, count)
        for frame in range(count):
            img = apply_motion(draw_rest(anim, frame), anim, frame, is_body)
            sheet.paste(img, (frame * FRAME_W, row * FRAME_H), img)
    return sheet


def gear_drawer(fn, *extra):
    """Wraps a gear drawing function so build_sheet can call it per frame."""
    def draw_rest(anim, frame):
        img = blank()
        fn(ImageDraw.Draw(img), anim, frame, *extra)
        return img
    return draw_rest


def read_rows(sheet_name):
    path = os.path.join(CONTENT_DIR, sheet_name + ".csv")
    with open(path, newline="", encoding="utf-8") as f:
        return [r for r in csv.DictReader(f) if r.get("status", "").strip() in PLAYABLE]


def save(sheet, layer, item_id):
    folder = os.path.join(ART_DIR, layer)
    os.makedirs(folder, exist_ok=True)
    path = os.path.join(folder, item_id + ".png")
    sheet.save(path)
    print("wrote", os.path.relpath(path, ROOT))


def make_reference(source):
    """Shrinks a drawing upscaled 3x (114x195) back to true size (38x65)."""
    img = Image.open(source).convert("RGBA")
    small = img.resize((img.width // 3, img.height // 3), Image.NEAREST)
    if small.size != BODY_SIZE:
        print("warning: reference is %dx%d, expected %dx%d" % (small.width, small.height, *BODY_SIZE))
    os.makedirs(os.path.dirname(REFERENCE), exist_ok=True)
    small.save(REFERENCE)
    print("wrote", os.path.relpath(REFERENCE, ROOT))


ARMOR_DRAWERS = {
    "helmet": draw_helmet,
    "breastplate": draw_breastplate,
    "amulet": draw_amulet,
    "greaves": draw_greaves,
    "boots": draw_boots,
}


def main():
    parser = argparse.ArgumentParser(description="Build placeholder sprite sheets for Eli.")
    parser.add_argument("--reference-from", metavar="PNG",
                        help="first rebuild the 1x body reference from this 3x drawing")
    args = parser.parse_args()
    if args.reference_from:
        make_reference(args.reference_from)

    # Body: the prototype drawing on every frame.
    body = Image.open(REFERENCE).convert("RGBA")

    def body_rest(anim, frame):
        img = blank()
        img.paste(body, BODY_POS, body)
        return img

    save(build_sheet(body_rest, is_body=True), "body", "body")

    # Armor: one sheet per playable row, drawn by its slot.
    for row in read_rows("armor"):
        slot = row["slot"].strip()
        if slot not in ARMOR_DRAWERS:
            print("skipped %s: no placeholder drawing for slot '%s'" % (row["id"], slot))
            continue
        save(build_sheet(gear_drawer(ARMOR_DRAWERS[slot])), slot, row["id"].strip())

    # Weapons: ranged ones go on the weapon_ranged layer, melee on weapon_melee.
    for row in read_rows("weapons"):
        family = row["family"].strip()
        if row["type"].strip() == "ranged":
            save(build_sheet(gear_drawer(draw_ranged, family)), "weapon_ranged", row["id"].strip())
        else:
            save(build_sheet(gear_drawer(draw_melee, family)), "weapon_melee", row["id"].strip())


if __name__ == "__main__":
    main()

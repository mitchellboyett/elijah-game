"""Checks Eli's sprite sheets against the art spec (design/art-pipeline.md).

This is the MECHANICAL half of a sprite review: things a script can measure exactly. The
sprite-reviewer agent runs it first, then looks at the zoomed contact sheets it writes and checks
the visual rules in design/sprite-rules.md (things like "the visor sits on the eyes").

Run it (from the repo root):
    python tools/check_sprites.py                 # every sheet under art/eli/
    python tools/check_sprites.py art/eli/helmet/visor_helmet.png   # one or more sheets

It prints a report and writes, for every sheet, a 4x contact sheet with a frame grid, the feet
line and the body outline to tools/review_out/ (Godot ignores the tools folder).
Exit code 1 if any check FAILED (warnings don't count).

Needs Pillow (pip install pillow).
"""
import re
import sys
from pathlib import Path

from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
ART = ROOT / "art" / "eli"
OUT = ROOT / "tools" / "review_out"

# --- The spec (kept in step with scripts/eli_sprite.gd and design/art-pipeline.md) ---------------
FRAME_W, FRAME_H = 64, 80
COLUMNS = 6
FEET_Y = 72                     # soles rest on this line: the lowest body pixel is row 71
KEY_COLORS = {(0xFF, 0x00, 0xFF), (0xC8, 0x00, 0xC8), (0x8C, 0x00, 0x8C)}   # accent keys
MAX_COLORS = 48                 # a pixel-art sheet with more colours than this is probably blurred
GEAR_MARGIN = 3                 # gear may stick out this many px past the body's outline
LOOSE_LAYERS = {"weapon_melee", "weapon_ranged"}   # weapons may reach well past the body


def animation_table():
    """Reads the animation rows (name, frame count) straight from eli_sprite.gd, so the checker
    never disagrees with the game."""
    text = (ROOT / "scripts" / "eli_sprite.gd").read_text(encoding="utf-8")
    rows = re.findall(r'\{"name":\s*"(\w+)",\s*"frames":\s*(\d+)', text)
    return [(name, int(n)) for name, n in rows]


ANIMS = animation_table()
SHEET_W, SHEET_H = COLUMNS * FRAME_W, len(ANIMS) * FRAME_H


def frame_box(col, row):
    return (col * FRAME_W, row * FRAME_H, (col + 1) * FRAME_W, (row + 1) * FRAME_H)


def opaque_points(img):
    """Set of (x, y) for every non-transparent pixel of an RGBA frame."""
    w, h = img.size
    px = img.load()
    return {(x, y) for y in range(h) for x in range(w) if px[x, y][3] > 0}


def check_sheet(path, body_masks):
    """Returns (fails, warns, notes) for one sheet. body_masks: per-frame opaque sets of the body
    sheet (or None), used to check that gear sits on the body."""
    fails, warns, notes = [], [], []
    layer = path.parent.name
    img = Image.open(path).convert("RGBA")
    if img.size != (SHEET_W, SHEET_H):
        fails.append(f"size is {img.size[0]}x{img.size[1]}, must be {SHEET_W}x{SHEET_H}")
        return fails, warns, notes

    px = img.load()
    half_alpha = 0
    colors = set()
    stray_magenta = 0
    key_pixels = 0
    for y in range(SHEET_H):
        for x in range(SHEET_W):
            r, g, b, a = px[x, y]
            if a == 0:
                continue
            if a != 255:
                half_alpha += 1
            colors.add((r, g, b))
            if (r, g, b) in KEY_COLORS:
                key_pixels += 1
            elif r > 120 and b > 120 and g < 60 and abs(r - b) < 40:
                stray_magenta += 1
    if half_alpha:
        fails.append(f"{half_alpha} half-transparent pixels (edges must be fully on or off)")
    if len(colors) > MAX_COLORS:
        warns.append(f"{len(colors)} colours (over {MAX_COLORS}): blurred or AI noise? reduce the palette")
    if stray_magenta:
        fails.append(f"{stray_magenta} near-magenta pixels that aren't exact accent keys (they won't recolour)")
    if layer == "body" and key_pixels:
        fails.append(f"{key_pixels} accent-key pixels on the BODY (accents belong on gear only)")
    if layer not in ("body", "drafts", "reference") and key_pixels == 0:
        warns.append("no accent-key pixels: this item won't show any card colour")

    for row, (name, count) in enumerate(ANIMS):
        bottoms, centres = [], []
        for col in range(COLUMNS):
            frame = img.crop(frame_box(col, row))
            pts = opaque_points(frame)
            # Teleport rows may fade to nothing on purpose (Eli beams in / out).
            if col < count and not pts and layer == "body" and not name.startswith("teleport"):
                fails.append(f"{name} frame {col}: empty (the body must be drawn in every frame)")
            if col >= count and pts:
                fails.append(f"{name} frame {col}: has pixels, but {name} only has {count} frames")
            if not pts or col >= count:
                continue
            if layer == "body":
                bottoms.append(max(y for _, y in pts))
                xs = [x for x, _ in pts]
                centres.append((min(xs) + max(xs)) / 2)
            elif body_masks is not None and layer not in LOOSE_LAYERS:
                body = body_masks.get((col, row))
                if body:
                    near = {(x + dx, y + dy) for (x, y) in body
                            for dx in range(-GEAR_MARGIN, GEAR_MARGIN + 1)
                            for dy in range(-GEAR_MARGIN, GEAR_MARGIN + 1)}
                    off = len(pts - near)
                    if off:
                        warns.append(f"{name} frame {col}: {off} px float off the body (misaligned layer?)")
        if layer == "body" and bottoms:
            grounded = name not in ("defeat", "teleport_in", "teleport_out", "hurt")
            if grounded and any(b != FEET_Y - 1 for b in bottoms):
                warns.append(f"{name}: feet rows {bottoms}, expected {FEET_Y - 1} in every frame")
            if centres and max(centres) - min(centres) > 4 and name in ("idle", "charge"):
                warns.append(f"{name}: body drifts {max(centres) - min(centres):.0f} px sideways (jitter?)")
    notes.append(f"{len(colors)} colours, {key_pixels} accent-key pixels")
    return fails, warns, notes


def body_masks_from(path):
    img = Image.open(path).convert("RGBA")
    if img.size != (SHEET_W, SHEET_H):
        return None
    return {(c, r): opaque_points(img.crop(frame_box(c, r)))
            for r in range(len(ANIMS)) for c in range(COLUMNS)}


def contact_sheet(path, body_path):
    """4x zoom with a frame grid, the feet line, and the body faintly underneath gear layers, so a
    reviewer (person or agent) can judge alignment by eye."""
    scale = 4
    img = Image.open(path).convert("RGBA")
    base = Image.new("RGBA", img.size, (24, 28, 48, 255))
    if body_path and body_path.exists() and path != body_path:
        body = Image.open(body_path).convert("RGBA")
        if body.size == img.size:
            ghost = body.copy()
            ghost.putalpha(ghost.getchannel("A").point(lambda a: 90 if a else 0))
            base.alpha_composite(ghost)
    base.alpha_composite(img)
    big = base.resize((img.width * scale, img.height * scale), Image.NEAREST)
    d = ImageDraw.Draw(big)
    for r in range(len(ANIMS)):
        for c in range(COLUMNS):
            x0, y0 = c * FRAME_W * scale, r * FRAME_H * scale
            d.rectangle([x0, y0, x0 + FRAME_W * scale - 1, y0 + FRAME_H * scale - 1], outline=(60, 80, 140))
            fy = y0 + FEET_Y * scale
            d.line([x0, fy, x0 + FRAME_W * scale - 1, fy], fill=(60, 240, 255))
        d.text((4, r * FRAME_H * scale + 4), f"{ANIMS[r][0]} ({ANIMS[r][1]})", fill=(255, 255, 255))
    OUT.mkdir(parents=True, exist_ok=True)
    out = OUT / f"{path.parent.name}__{path.stem}_contact.png"
    big.save(out)
    return out


def main(argv):
    sheets = [Path(a).resolve() for a in argv] if argv else sorted(
        p for p in ART.rglob("*.png") if p.parent.name not in ("drafts", "reference"))
    body_path = ART / "body" / "body.png"
    masks = body_masks_from(body_path) if body_path.exists() else None
    any_fail = False
    for path in sheets:
        fails, warns, notes = check_sheet(path, masks)
        rel = path.relative_to(ROOT) if path.is_relative_to(ROOT) else path
        status = "FAIL" if fails else ("WARN" if warns else "OK")
        print(f"\n[{status}] {rel}  ({'; '.join(notes)})")
        for f in fails:
            print(f"   FAIL  {f}")
        for w in warns:
            print(f"   warn  {w}")
        if not fails and Image.open(path).size == (SHEET_W, SHEET_H):
            print(f"   contact sheet: {contact_sheet(path, body_path).relative_to(ROOT)}")
        any_fail = any_fail or bool(fails)
    return 1 if any_fail else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

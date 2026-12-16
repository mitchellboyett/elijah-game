#!/usr/bin/env python3
"""
generate_scenes.py: builds design/content/scenes.csv and checks it.

WHAT IS A SCENE?
    A scene is a preset enemy placement on the 8x4 board for one regular round.
    Each difficulty has 10 scenes for every regular round (boss rounds have none):
        Easy   8 regular rounds x 10 =  80
        Normal 13 regular rounds x 10 = 130
        Hard   17 regular rounds x 10 = 170   (total 380)

HOW TO USE IT (from the project folder):
    python tools/generate_scenes.py           build scenes.csv from scratch, then check it
    python tools/generate_scenes.py --check   only check the scenes.csv that is there now
                                               (use this after editing scenes.csv by hand)
    python tools/generate_scenes.py --check --file some/other.csv   check a different file

    WARNING: running it WITHOUT --check overwrites scenes.csv, so hand edits are lost.
    If you want to keep a hand-made scene, add it to CURATED_SCENES below instead.

HOW IT WORKS, IN SHORT:
    1. Read enemies.csv to learn which rounds each enemy may appear in (the `rounds` column).
    2. A list of THEMES (hand-written below) says which enemies go well together and why,
       with names and a design note for each.
    3. For every round, pick 10 themes that fit that round (right enemies available, right
       difficulty level), place their enemies on legal panels, and write them out.
    4. The CHECKER then tests every rule Mitch set, on the finished file. It knows nothing
       about themes, so it also works on a scenes.csv you edited by hand.

Everything is driven by a fixed random seed, so running it twice gives the same file.
Only the Python standard library is used (nothing to install).
"""

import argparse
import csv
import itertools
import random
import re
import sys
from collections import Counter, defaultdict
from pathlib import Path

# ---------------------------------------------------------------------------
# Files and settings
# ---------------------------------------------------------------------------
ROOT = Path(__file__).resolve().parent.parent
ENEMIES_CSV = ROOT / "design" / "content" / "enemies.csv"
SCENES_CSV = ROOT / "design" / "content" / "scenes.csv"

SEED = 2100  # the year the game is set in; change it to get a different (but still fixed) file

SCENE_COLUMNS = ["id", "difficulty", "round", "name", "enemies", "size", "theme", "notes", "status"]
VALID_STATUS = ["idea", "approved", "implemented"]
SCENES_PER_ROUND = 10

# ---------------------------------------------------------------------------
# Run structure (from CLAUDE.md). Boss rounds get no scenes.
# ---------------------------------------------------------------------------
DIFFICULTIES = ["easy", "normal", "hard"]
TOTAL_ROUNDS = {"easy": 10, "normal": 15, "hard": 20}
BOSS_ROUNDS = {"easy": [5, 10], "normal": [8, 15], "hard": [7, 14, 20]}
ID_LETTER = {"easy": "e", "normal": "n", "hard": "h"}   # scene ids look like e01_01
CSV_LETTER = {"easy": "E", "normal": "N", "hard": "H"}  # how enemies.csv writes the difficulty


def regular_rounds(difficulty):
    """All round numbers of a difficulty that are not boss rounds, in order."""
    return [r for r in range(1, TOTAL_ROUNDS[difficulty] + 1) if r not in BOSS_ROUNDS[difficulty]]


def early_rounds(difficulty):
    """The first third (rounded) of a difficulty's regular rounds.
    Easy: rounds 1-3, Normal: 1-4, Hard: 1-6. Weak 2-enemy scenes are only allowed here."""
    regular = regular_rounds(difficulty)
    count = round(len(regular) / 3)
    return regular[:count]


# ---------------------------------------------------------------------------
# Enemy facts that enemies.csv says in words, written here as numbers.
# If enemies.csv changes an enemy's columns, update this table too.
# (Rounds and HP are read straight from enemies.csv, so those never go stale.)
# ---------------------------------------------------------------------------
BOARD_ROWS = [0, 1, 2, 3]

# Which columns an enemy may START a scene in.
START_COLUMNS = {
    "clunk_rivet":     [6, 7],           # bolted to column 6 or 7
    "clunk_stamper":   [5, 6, 7],        # own side only
    "clunk_sparkplug": [5, 6, 7],        # own side only
    "clunk_ramjack":   [6, 7],           # may drive into 3-7, but waits in its back columns
    "clunk_gantry":    [7],              # rides the rail in column 7
    "clunk_chiller":   [5, 6, 7],        # own side only
    "clunk_picket":    [5],              # patrols its front column
    "clunk_isotope":   [5, 6, 7],        # own side only
    "clunk_strafer":   [6, 7],           # keeps to its back two columns
    "clunk_warden":    [7],              # stays in its back column
    "amal_bilehopper": [5, 6, 7],        # own side only
    "amal_snapjaw":    [3, 4, 5, 6, 7],  # own side + neutral
    "amal_glintcrow":  [3, 4, 5, 6, 7],  # own side + neutral
    "amal_grubsack":   [6, 7],           # never leaves columns 6-7
    "amal_cinder":     [3, 4, 5, 6, 7],  # own side + neutral
    "amal_mirebloom":  [5, 6, 7],        # own side only
    "amal_leyleech":   [3, 4, 5, 6, 7],  # own side + neutral (prefers neutral)
    "amal_gloam":      [3, 4, 5, 6, 7],  # own side + neutral
    "amal_hydraling":  [3, 4, 5, 6, 7],  # body may use neutral; its heads may not
    "amal_lullmoth":   [3, 4, 5, 6, 7],  # own side + neutral
}

# Enemies that are never placed in scenes (the prototype test enemy). Bosses are skipped
# automatically because their `tier` is not "regular".
EXCLUDED = ["clunk_test"]

# "Stronger" enemies for the 2-enemy rule: 150 HP or more (read from enemies.csv).
STRONG_HP = 150

# At most this many copies in one scene. These enemies share a rail or a column, or their
# attacks would overlap so much that the fight stops being readable (two Strafer sweeps
# could leave no safe row; two Gantrys would collide on the column-7 rail).
# The checker only WARNS about these, because Mitch never set this as a hard rule.
MAX_COPIES = {
    "clunk_gantry": 1, "clunk_warden": 1, "clunk_strafer": 1, "clunk_picket": 1,
    "clunk_ramjack": 1, "amal_lullmoth": 1,
}

# Rough danger rating per enemy (my estimate: HP plus how nasty the attacks are).
# The generator uses it to make later rounds tougher. It is NOT a game number.
THREAT = {
    "clunk_rivet": 1.0, "amal_bilehopper": 1.0, "clunk_stamper": 1.3, "amal_snapjaw": 1.4,
    "amal_glintcrow": 1.4, "clunk_sparkplug": 1.6, "clunk_ramjack": 2.0, "amal_grubsack": 2.0,
    "clunk_gantry": 2.2, "amal_cinder": 2.2, "clunk_chiller": 2.4, "amal_mirebloom": 2.5,
    "amal_leyleech": 2.6, "clunk_picket": 2.6, "clunk_isotope": 2.8, "amal_lullmoth": 3.0,
    "amal_gloam": 3.2, "clunk_warden": 3.3, "amal_hydraling": 3.4, "clunk_strafer": 3.8,
}

# Short names used in the theme list below, so the themes stay easy to read.
SHORT = {
    "rivet": "clunk_rivet", "stamper": "clunk_stamper", "sparkplug": "clunk_sparkplug",
    "ramjack": "clunk_ramjack", "gantry": "clunk_gantry", "chiller": "clunk_chiller",
    "picket": "clunk_picket", "isotope": "clunk_isotope", "strafer": "clunk_strafer",
    "warden": "clunk_warden", "bilehopper": "amal_bilehopper", "snapjaw": "amal_snapjaw",
    "glintcrow": "amal_glintcrow", "grubsack": "amal_grubsack", "cinder": "amal_cinder",
    "mirebloom": "amal_mirebloom", "leyleech": "amal_leyleech", "gloam": "amal_gloam",
    "hydraling": "amal_hydraling", "lullmoth": "amal_lullmoth",
}


# ---------------------------------------------------------------------------
# Reading enemies.csv
# ---------------------------------------------------------------------------
def parse_round_ranges(text):
    """Turn 'E 1-4; N 1-5; H 1-5' (or 'E -; ...') into {'easy': (1, 4), ...}.
    A difficulty with '-' gets None (the enemy never appears there)."""
    letter_to_difficulty = {v: k for k, v in CSV_LETTER.items()}
    ranges = {d: None for d in DIFFICULTIES}
    for part in text.split(";"):
        part = part.strip()
        match = re.fullmatch(r"([ENH])\s+(-|\d+(?:\s*-\s*\d+)?)", part)
        if not match:
            raise ValueError(f"can't read rounds part '{part}' in '{text}'")
        letter, span = match.groups()
        if span == "-":
            continue
        numbers = [int(n) for n in re.findall(r"\d+", span)]
        ranges[letter_to_difficulty[letter]] = (numbers[0], numbers[-1])
    return ranges


def load_enemies():
    """Return {enemy_id: info} for every regular enemy that may appear in scenes."""
    enemies = {}
    with open(ENEMIES_CSV, newline="", encoding="utf-8") as f:
        for row in csv.DictReader(f):
            enemy_id = row["id"].strip()
            if not enemy_id or row["tier"].strip() != "regular" or enemy_id in EXCLUDED:
                continue
            enemies[enemy_id] = {
                "name": row["name"].strip(),
                "faction": row["faction"].strip(),
                "hp": int(row["hp"]),
                "rounds": parse_round_ranges(row["rounds"]),
            }
    return enemies


def is_available(enemies, enemy_id, difficulty, round_number):
    """True if enemies.csv allows this enemy in this difficulty and round."""
    window = enemies[enemy_id]["rounds"][difficulty]
    return window is not None and window[0] <= round_number <= window[1]


# ---------------------------------------------------------------------------
# Scene text helpers: "clunk_rivet@6,1; amal_bilehopper@5,3"
# A layout is a list of (enemy_id, column, row) tuples.
# ---------------------------------------------------------------------------
def parse_enemies_field(text):
    layout = []
    for part in text.split(";"):
        part = part.strip()
        if not part:
            continue
        match = re.fullmatch(r"([a-z_]+)@(\d+),(\d+)", part)
        if not match:
            raise ValueError(f"bad enemy entry '{part}' (expected enemy_id@col,row)")
        layout.append((match.group(1), int(match.group(2)), int(match.group(3))))
    return layout


def format_enemies_field(layout):
    # Sorted by column then row so the text reads front-to-back, top-to-bottom.
    ordered = sorted(layout, key=lambda e: (e[1], e[2], e[0]))
    return "; ".join(f"{eid}@{col},{row}" for eid, col, row in ordered)


def layout_key(layout):
    """Same enemies on the same panels = same key, whatever order they are written in."""
    return tuple(sorted(layout))


def layout_distance(a, b):
    """How far apart two layouts with the same enemies are: the smallest total number of
    panel steps (up/down/left/right) needed to move a's enemies onto b's.
    Returns None if the two layouts don't have exactly the same enemies."""
    if Counter(e[0] for e in a) != Counter(e[0] for e in b):
        return None
    total = 0
    for enemy_id in sorted(set(e[0] for e in a)):
        panels_a = [(c, r) for eid, c, r in a if eid == enemy_id]
        panels_b = [(c, r) for eid, c, r in b if eid == enemy_id]
        # Try every way of pairing copies of the same enemy (at most 4 copies, so it's quick).
        total += min(
            sum(abs(pa[0] - pb[0]) + abs(pa[1] - pb[1]) for pa, pb in zip(panels_a, order))
            for order in itertools.permutations(panels_b)
        )
    return total


def mirrored(layout):
    """The same layout flipped top to bottom (row 0 <-> row 3)."""
    return [(eid, c, 3 - r) for eid, c, r in layout]


def near_duplicate(a, b):
    """Two layouts feel the same if they have the same enemies and either
    - at most 2 panel steps move one onto the other, or
    - one is (almost) the other flipped top to bottom."""
    d = layout_distance(a, b)
    if d is None:
        return False
    return d <= 2 or layout_distance(mirrored(a), b) <= 1


# ---------------------------------------------------------------------------
# THE CHECKER: every rule Mitch set, tested on a finished scenes.csv.
# ---------------------------------------------------------------------------
def check_scenes(rows, enemies):
    """Return (errors, warnings). Errors break a rule; warnings are worth a look."""
    errors, warnings = [], []
    seen_ids = set()
    keys_by_difficulty = defaultdict(dict)       # difficulty -> {layout key: scene id}
    layouts_by_round = defaultdict(list)         # (difficulty, round) -> [(id, layout)]
    names_by_difficulty = defaultdict(dict)      # difficulty -> {name: scene id}
    count_by_round = Counter()

    for line_number, row in enumerate(rows, start=2):  # line 1 is the header
        sid = row.get("id", "").strip()
        where = f"{sid or '(no id)'} (line {line_number})"

        # --- basic fields ---
        difficulty = row.get("difficulty", "").strip()
        if difficulty not in DIFFICULTIES:
            errors.append(f"{where}: difficulty '{difficulty}' must be easy, normal or hard")
            continue
        try:
            round_number = int(row.get("round", ""))
        except ValueError:
            errors.append(f"{where}: round '{row.get('round')}' is not a number")
            continue
        if round_number not in regular_rounds(difficulty):
            errors.append(f"{where}: round {round_number} is not a regular round of {difficulty} "
                          f"(boss rounds {BOSS_ROUNDS[difficulty]} have no scenes)")
        count_by_round[(difficulty, round_number)] += 1

        if sid in seen_ids:
            errors.append(f"{where}: id is used twice")
        seen_ids.add(sid)
        expected_prefix = f"{ID_LETTER[difficulty]}{round_number:02d}_"
        if not re.fullmatch(re.escape(expected_prefix) + r"\d{2}", sid):
            errors.append(f"{where}: id should look like {expected_prefix}01 for {difficulty} round {round_number}")

        name = row.get("name", "").strip()
        if not name:
            errors.append(f"{where}: name is empty")
        elif name in names_by_difficulty[difficulty]:
            warnings.append(f"{where}: name '{name}' is also used by {names_by_difficulty[difficulty][name]}")
        else:
            names_by_difficulty[difficulty][name] = sid
        if not row.get("theme", "").strip():
            warnings.append(f"{where}: theme is empty")
        if not row.get("notes", "").strip():
            warnings.append(f"{where}: notes are empty")
        if row.get("status", "").strip() not in VALID_STATUS:
            errors.append(f"{where}: status '{row.get('status')}' must be one of {VALID_STATUS}")

        # --- enemies ---
        try:
            layout = parse_enemies_field(row.get("enemies", ""))
        except ValueError as problem:
            errors.append(f"{where}: {problem}")
            continue
        size = len(layout)
        if str(size) != row.get("size", "").strip():
            errors.append(f"{where}: size says {row.get('size')} but {size} enemies are listed")
        if not 2 <= size <= 4:
            errors.append(f"{where}: {size} enemies (must be 2-4)")

        known = True
        for eid, col, rnd_row in layout:
            if eid not in enemies:
                errors.append(f"{where}: '{eid}' is not a regular enemy in enemies.csv (or is excluded)")
                known = False
                continue
            if not is_available(enemies, eid, difficulty, round_number):
                errors.append(f"{where}: {eid} is not allowed in {difficulty} round {round_number} "
                              f"(enemies.csv rounds: {enemies[eid]['rounds'][difficulty]})")
            if col not in START_COLUMNS.get(eid, []):
                errors.append(f"{where}: {eid} can't stand in column {col} (allowed: {START_COLUMNS.get(eid)})")
            if rnd_row not in BOARD_ROWS:
                errors.append(f"{where}: {eid} is on row {rnd_row} (rows are 0-3)")
        panels = [(c, r) for _, c, r in layout]
        if len(panels) != len(set(panels)):
            errors.append(f"{where}: two enemies share a panel")
        if not known:
            continue

        types = Counter(e[0] for e in layout)
        if size == 4 and len(types) > 2:
            errors.append(f"{where}: 4 enemies but {len(types)} different types (max 2)")
        if size == 2:
            both_strong = all(enemies[e[0]]["hp"] >= STRONG_HP for e in layout)
            if round_number not in early_rounds(difficulty) and not both_strong:
                errors.append(f"{where}: 2-enemy scene outside the early rounds "
                              f"{early_rounds(difficulty)} needs two enemies with {STRONG_HP}+ HP")
        if shares_rail(layout):
            warnings.append(f"{where}: another enemy stands on Gantry's rail column")
        for eid, copies in types.items():
            if copies > MAX_COPIES.get(eid, 4):
                warnings.append(f"{where}: {copies} copies of {eid} (suggested max {MAX_COPIES[eid]})")

        # --- uniqueness ---
        key = layout_key(layout)
        if key in keys_by_difficulty[difficulty]:
            errors.append(f"{where}: same enemies and placements as {keys_by_difficulty[difficulty][key]}")
        else:
            keys_by_difficulty[difficulty][key] = sid
        for other_id, other in layouts_by_round[(difficulty, round_number)]:
            if layout_key(other) != key and near_duplicate(layout, other):
                errors.append(f"{where}: near-duplicate of {other_id} in the same round")
        layouts_by_round[(difficulty, round_number)].append((sid, layout))

    for difficulty in DIFFICULTIES:
        for round_number in regular_rounds(difficulty):
            n = count_by_round[(difficulty, round_number)]
            if n != SCENES_PER_ROUND:
                errors.append(f"{difficulty} round {round_number}: {n} scenes (expected {SCENES_PER_ROUND})")
    return errors, warnings


def read_scenes(path):
    with open(path, newline="", encoding="utf-8") as f:
        reader = csv.DictReader(f)
        if reader.fieldnames != SCENE_COLUMNS:
            raise SystemExit(f"{path}: header must be {','.join(SCENE_COLUMNS)}")
        return list(reader)


def print_stats(rows, enemies):
    """Counts per difficulty/round, size mix, and how often each enemy shows up."""
    print("\nScenes per round (size mix 2/3/4):")
    for difficulty in DIFFICULTIES:
        parts = []
        for round_number in regular_rounds(difficulty):
            sizes = Counter(int(r["size"]) for r in rows
                            if r["difficulty"] == difficulty and int(r["round"]) == round_number)
            parts.append(f"r{round_number}:{sum(sizes.values())}({sizes[2]}/{sizes[3]}/{sizes[4]})")
        print(f"  {difficulty:7s} " + " ".join(parts))

    print("\nSize distribution:")
    for difficulty in DIFFICULTIES + ["all"]:
        chosen = [r for r in rows if difficulty == "all" or r["difficulty"] == difficulty]
        sizes = Counter(int(r["size"]) for r in chosen)
        total = len(chosen) or 1
        print(f"  {difficulty:7s} {len(chosen):4d} scenes | " +
              " | ".join(f"{s} enemies: {sizes[s]:3d} ({100 * sizes[s] / total:4.1f}%)" for s in (2, 3, 4)))

    # "Fair share": in each round, every enemy allowed there gets an equal slice of the enemies
    # placed in that round. Share 1.0 = exactly fair; below 0.5 = rare, above 2.0 = very common.
    print("\nEnemy usage per difficulty: scenes containing it / copies placed / share of a fair slice")
    print(f"  {'enemy':18s} {'easy':>16s} {'normal':>16s} {'hard':>16s}   flags")
    layouts = [(r["difficulty"], int(r["round"]), parse_enemies_field(r["enemies"])) for r in rows]
    for eid in sorted(enemies, key=lambda e: (enemies[e]["faction"], THREAT.get(e, 0))):
        cells, flags = [], []
        for difficulty in DIFFICULTIES:
            scenes = copies = 0
            fair = 0.0
            for round_number in regular_rounds(difficulty):
                if not is_available(enemies, eid, difficulty, round_number):
                    continue
                in_round = [lay for d, rn, lay in layouts if d == difficulty and rn == round_number]
                allowed = [e for e in enemies if is_available(enemies, e, difficulty, round_number)]
                fair += sum(len(lay) for lay in in_round) / len(allowed)
                scenes += sum(1 for lay in in_round if any(e[0] == eid for e in lay))
                copies += sum(1 for lay in in_round for e in lay if e[0] == eid)
            if fair == 0:
                cells.append(f"{'-':>16s}")
                continue
            share = copies / fair
            cells.append(f"{scenes:3d} /{copies:3d} / {share:4.2f}")
            if share < 0.5:
                flags.append(f"RARE in {difficulty}")
            elif share > 2.0:
                flags.append(f"VERY COMMON in {difficulty}")
        print(f"  {eid:18s} " + " ".join(cells) + "   " + ", ".join(flags))


def run_check(path, enemies):
    rows = read_scenes(path)
    errors, warnings = check_scenes(rows, enemies)
    print(f"Checked {len(rows)} scenes in {path}")
    for w in warnings:
        print("  WARNING:", w)
    for e in errors:
        print("  ERROR:", e)
    print(f"{len(errors)} errors, {len(warnings)} warnings")
    print_stats(rows, enemies)
    return 1 if errors else 0


# ---------------------------------------------------------------------------
# THEMES: the hand-written part. Each theme is a combo of enemies that works for a reason.
#
#   members:  comma-separated slots, each "enemy" or "enemy:hint".
#             "a|b|c" means "one of these" (the generator picks one the round allows).
#             "$x" means "the enemy chosen for x" (see choices), so two slots can share a pick.
#   hints:    where on the board the slot should start:
#             own (5-7, the default), front (5), mid (6), back (7), neutral (3-4), open (3-7).
#             The hint is narrowed by the enemy's own START_COLUMNS.
#   rules:    "adj 0 1" slot 0 and 1 touch (8 panels around), "row 0 1" same row,
#             "diffrow 0 1" different rows, "nextrow 0 1" neighbouring rows,
#             "farrow 0 1" rows at least 2 apart, "rows" every enemy on a different row.
#   names:    one is used each time the theme is used, so a theme appears at most
#             len(names) times per difficulty and names never repeat in a difficulty.
#   only:     optional list of difficulties the theme is limited to (default: all three).
#   note:     the one-line design note. {x} is replaced by the enemy chosen for $x,
#             {s2} by the enemy in slot 2.
# ---------------------------------------------------------------------------
HINT_COLUMNS = {
    "own": [5, 6, 7], "front": [5], "mid": [6], "back": [7],
    "neutral": [3, 4], "open": [3, 4, 5, 6, 7],
}

# Fillers for the flexible third slot of late themes.
LATE_X = "isotope|picket|chiller|mirebloom|leyleech|hydraling|gloam|warden|lullmoth|strafer|cinder|grubsack|gantry"


def late_x(*without):
    """LATE_X minus some enemies, e.g. late_x("isotope") for a theme that already has a hauler,
    so the filler is always a different enemy from the ones the note talks about."""
    return "|".join(e for e in LATE_X.split("|") if e not in without)


class Theme:
    def __init__(self, key, tag, members, names, note, rules="", choices=None, only=None):
        self.key = key
        self.only = only or DIFFICULTIES   # difficulties this theme may be used in
        self.tag = tag
        self.names = names
        self.note = note
        self.choices = {var: [SHORT[o] for o in opts.split("|")] for var, opts in (choices or {}).items()}
        self.slots = []
        for part in members.split(","):
            part = part.strip()
            enemy_part, _, hint = part.partition(":")
            hint = hint or "own"
            if hint not in HINT_COLUMNS:
                raise ValueError(f"theme {key}: unknown hint '{hint}'")
            if enemy_part.startswith("$"):
                options = enemy_part  # resolved from choices
            else:
                options = [SHORT[o] for o in enemy_part.split("|")]
            self.slots.append((options, hint))
        self.rules = [r.split() for r in rules.split(";") if r.strip()]
        self.size = len(self.slots)


def T(key, tag, members, names, note, rules="", choices=None, only=None):
    THEMES.append(Theme(key, tag, members, names, note, rules, choices, only))


THEMES = []

# ----- First lessons: Rivet Turret and Bilehopper only (all difficulties, rounds 1-4/5) -----
T("welcome_mat", "first lessons", "rivet, bilehopper", rules="diffrow 0 1",
  names=["Welcome Mat", "First Contact", "Bolt and Bile", "Scrapyard Greeting", "Ditch Patrol"],
  note="The two first dodges side by side: the turret's row says step up or down, the hopper's shadow says step off.")
T("twin_rivets", "row crossfire", "rivet, rivet", rules="diffrow 0 1",
  names=["Twin Rivets", "Fastener Pair", "Double Tap", "Matched Bolts"],
  note="Two turrets on different rows drift out of sync, so Eli learns to read each barrel glow on its own.")
T("ditch_frogs", "erratic lobs", "bilehopper, bilehopper",
  names=["Ditch Frogs", "Puddle Pair", "Bog Hop", "Croakers"],
  note="Two random hoppers: the shadows are the only tell, so Eli learns to watch the floor, not the frogs.")
T("rivet_line", "row crossfire", "rivet, rivet, bilehopper", rules="rows; farrow 0 1",
  names=["Rivet Line", "Assembly Line", "Hull Crew", "Fasten Down", "Bolt Row"],
  note="Two turret rows far apart plus a hopper whose shadows push Eli toward them; the quiet rows are the answer.")
T("rivet_band", "row crossfire", "rivet, rivet, bilehopper", rules="nextrow 0 1; diffrow 0 2; diffrow 1 2",
  names=["Rivet Band", "Bolt Belt", "Two-Lane Closure", "Tight Squeeze"],
  note="The turrets close two neighbouring rows, so the safe ground is one 2-row band that the hopper keeps shelling.")
T("back_frogs", "erratic lobs", "bilehopper:back, bilehopper:back, rivet:mid",
  names=["Back Row Frogs", "Long Lobs", "Lazy Pond", "Far Bank"],
  note="Hoppers in column 7 lob 4 ahead, into the neutral zone: Eli is safe at home until one hops forward. Watch who moves.")
T("front_frogs", "erratic lobs", "bilehopper:front, bilehopper:front, rivet",
  names=["Front Row Frogs", "Short Lobs", "Bank Raiders", "Mud Line"],
  note="Hoppers in column 5 lob straight into column 1, Eli's home: their shadows land where he likes to stand.")
T("frog_pond", "erratic lobs", "bilehopper, bilehopper, rivet",
  names=["Frog Pond", "Drainage Ditch", "Croak Chorus", "Bile Run", "Sump Hole"],
  note="Two shadows to read at once while one turret keeps a row closed. Slow from a glob makes the next bolt harder.")
T("hop_choir", "erratic lobs", "bilehopper, bilehopper, bilehopper",
  names=["Hop Choir", "Bile Rain", "Ditchwater", "Leapfrog"],
  note="Three hoppers, nothing else: a pure floor-reading drill where shadows overlap in random columns.")
T("bolt_gallery", "row crossfire", "rivet, rivet, rivet", rules="rows",
  names=["Bolt Gallery", "Shooting Gallery", "Three Bolts", "Rivet Rack"],
  note="Three turrets on three rows leave one row always quiet: find the gap, then shoot from it.")
T("scrap_marsh", "swarm", "rivet, rivet, bilehopper, bilehopper", rules="diffrow 0 1",
  names=["Scrap Marsh", "Swamp Shop", "Junk Pond", "Rust Bog"],
  note="Four weak enemies, two kinds: each quick kill removes a tell, a first lesson in focus fire.")
T("rivet_wall", "row crossfire", "rivet, rivet, rivet, bilehopper", rules="rows",
  names=["Rivet Wall", "Bolted Shut", "Hull Breach"],
  note="Three bolt rows and a hopper on the fourth: kill one turret early to open a second safe lane.")
T("frog_march", "swarm", "bilehopper, bilehopper, bilehopper, rivet",
  names=["Frog March", "Spawning Season", "Bog Riot"],
  note="Three erratic hoppers flood the floor with shadows while the lone turret keeps one row closed.")

# ----- Stamper and Snapjaw join (E 2-4, N 2-6, H 2-8) -----
T("press_line", "floor decay", "stamper, rivet",
  names=["Press Line", "Stamp and Fasten", "Shop Floor", "Punch Clock"],
  note="Stamper cracks the panel Eli just left while the turret pins a row: move after the mark, but not into the bolt.")
T("factory_floor", "floor decay", "stamper, rivet, rivet", rules="diffrow 1 2",
  names=["Factory Floor", "Hull Press", "Rivet Press", "Plate Shop"],
  note="Two bolt rows plus cracking stamps: the safe panels shrink every 4s, so kill the turrets before the floor runs out.")
T("crack_and_bite", "floor decay", "stamper, snapjaw",
  names=["Crack and Bite", "Broken Floor", "Bitten Ground", "Split Lip"],
  note="Stamper cracks Eli's panels; Snapjaw's lunge forces a vertical dodge, often onto a crack. Read both before stepping.")
T("fault_line", "floor decay", "stamper, snapjaw, bilehopper|rivet",
  names=["Fault Line", "Shattered Shore", "Stamp Feet", "Kennel Floor"],
  note="Mark, lunge and {s2}: three different tells at one panel per press, and every crack makes the next dodge narrower.")
T("pack_hunt", "lunge punish", "snapjaw, snapjaw, bilehopper|glintcrow", rules="diffrow 0 1",
  names=["Pack Hunt", "Vault Hounds", "Eel Wolves", "Feeding Time"],
  note="Two Snapjaws drift toward Eli's row; dodge one crouch and the other may be lined up. Both sprawl in Longsword range.")
T("snap_pair", "lunge punish", "snapjaw, snapjaw", rules="diffrow 0 1",
  names=["Snap Pair", "Jaws", "Two Bites", "Kennel Pair"],
  note="Two lungers and nothing else: practice the crouch read and the sprawl punish with no other noise.")
T("lunge_lane", "row crossfire", "snapjaw, rivet, rivet", rules="diffrow 1 2",
  names=["Lunge Lane", "Row Brawl", "Bolt and Bite", "Gauntlet Run"],
  note="Every attack here is a row: turrets fix two rows and Snapjaw hunts the rest, so Eli plans his row ahead.")
T("stamping_ground", "floor decay", "stamper, stamper, bilehopper|snapjaw|glintcrow",
  names=["Stamping Ground", "Double Press", "Pothole Row", "Hammerfall"],
  note="Two stamps a cycle crack Eli's side fast; {s2} punishes the panic step. Kill one Stamper before the floor is gone.")
T("demolition_crew", "floor decay", "stamper, stamper, snapjaw, snapjaw",
  names=["Demolition Crew", "Wrecking Pack", "Rubble Run"],
  note="Cracked floor plus two lungers: kill a Snapjaw while it sprawls to buy room before the stamps eat the board.")
T("reject_bin", "faction mix", "stamper, rivet, bilehopper",
  names=["Reject Bin", "Odds and Ends", "Bargain Bin", "Mixed Scrap"],
  note="One of each early tell (mark, row, shadow): a check that Eli can read three different warnings at once.")
T("watchdog", "lunge punish", "snapjaw, rivet",
  names=["Watchdog", "Guard Post", "Fang and Bolt"],
  note="Snapjaw only lunges from Eli's row, and the turret makes him change rows: dodging one can line up the other.")
T("frog_and_fang", "lunge punish", "snapjaw, bilehopper, bilehopper",
  names=["Frog and Fang", "Bog Kennel", "Marsh Hounds", "Swamp Pack"],
  note="Slow from a bile glob turns a clean crouch-dodge into a late one: clear the hoppers or keep moving.")

# ----- Sparkplug, Glintcrow, Ramjack (E 3-6/7, N 3/4-9, H 2/3-10) -----
T("live_wire", "floor decay", "sparkplug, rivet, rivet", rules="diffrow 1 2",
  names=["Live Wire", "Hot Rows", "Grounding Test", "Overvolt"],
  note="Charged panels speed up Eli's attacks but draw arcs; the turrets make him leave one at the worst moment.")
T("short_circuit", "floor decay", "sparkplug, stamper",
  names=["Short Circuit", "Spark Press", "Shock Floor"],
  note="Cracked and Charged panels both shrink safe ground: count your floor before every step.")
T("blown_fuse", "floor decay", "sparkplug, stamper, snapjaw|glintcrow|bilehopper",
  names=["Blown Fuse", "Brownout", "Live Floor", "Fault Current"],
  note="Cracks and Charged panels squeeze Eli's side while {s2} hunts him on what's left.")
T("magpie_raid", "erratic lobs", "glintcrow, bilehopper, bilehopper",
  names=["Magpie Raid", "Glitter Ditch", "Shiny Things", "Nest Robbers"],
  note="One orthogonal step clears a feather X, but check for a bile shadow first: the two can overlap.")
T("beak_and_bite", "lunge punish", "glintcrow, snapjaw",
  names=["Beak and Bite", "Wing and Jaw", "Feather and Fang"],
  note="Feather X's shove Eli around; Snapjaw punishes whichever row he lands in. Fast, fragile, erratic.")
T("hunting_party", "lunge punish", "glintcrow, snapjaw, snapjaw", rules="diffrow 1 2",
  names=["Hunting Party", "Crow's Hounds", "Carrion Run", "Pack and Plume"],
  note="The crow flushes Eli out with X volleys and two Snapjaws wait for him in the new row.")
T("brake_check", "row crossfire", "ramjack, rivet|stamper",
  names=["Brake Check", "Hit and Run", "Traffic Stop"],
  note="Ramjack revs in Eli's row while {s1} keeps him moving. After a ram it sits in column 3: Longsword time.")
T("plow_lane", "row crossfire", "ramjack, rivet, rivet", rules="diffrow 1 2",
  names=["Plow Lane", "Ram Raid", "Rush Hour", "Gridlock"],
  note="Turrets close two rows and Ramjack charges whichever row Eli settles in. Parking in the neutral zone hurts.")
T("ram_and_roost", "neutral pressure", "ramjack, glintcrow:neutral, glintcrow|snapjaw",
  names=["Ram and Roost", "Junkyard Dogfight", "Flock and Plow", "Roadside Nest"],
  note="A Glintcrow starts in the neutral zone, baiting Eli forward for a Longsword swing; Ramjack punishes the step.")
T("twin_coils", "floor decay", "sparkplug, sparkplug, bilehopper|glintcrow|snapjaw",
  names=["Twin Coils", "Sparks Fly", "Arc Weld", "Static Pond"],
  note="Two Sparkplugs paint up to four Charged panels: the floor becomes a timing game while {s2} pressures it.")
T("quality_control", "clunk line", "stamper|gantry, sparkplug, ramjack",
  names=["Quality Control", "Reject Line", "Scrap Conveyor", "Assembly Floor"],
  note="Three Clunk rhythms, all fixed: learn the beat of {s0}, arcs and rams and the fight plays itself.")
T("glitter_static", "faction mix", "glintcrow, sparkplug, snapjaw|bilehopper",
  names=["Glitter and Static", "Magpie Wiring", "Spark Thief", "Copper Nest"],
  note="Feather X's land on Charged panels: an X dodge onto a charged tile right before an arc is the trap.")
T("no_parking", "neutral pressure", "ramjack, snapjaw, glintcrow:neutral",
  names=["No Parking", "Tow Zone", "Kerbside", "Loading Zone"],
  note="The crow sits in the neutral zone as bait; Ramjack and Snapjaw both punish Eli for stepping into columns 3-4.")
T("mark_and_flock", "erratic lobs", "stamper, glintcrow, glintcrow",
  names=["Mark and Flock", "Crow Press", "Pecking Order", "Scarecrow"],
  note="Two feather X's plus a stamp mark: three area tells on Eli's panel, each beaten by one step, but not the same step.")
T("rookery", "swarm", "glintcrow, glintcrow, bilehopper, bilehopper",
  names=["Rookery", "Magpie Market", "Flock and Frog"],
  note="Four fragile Amalgamites and a floor full of shadows and X's: area Skills and charged shots clean up fast.")
T("power_plant", "row crossfire", "sparkplug, sparkplug, rivet, rivet", rules="diffrow 2 3",
  names=["Power Plant", "Generator Row", "Turbine Hall"],
  note="Charged floor plus two fixed bolt rows: the charged panels you want are usually in the rows you can't use.")
T("wild_hunt", "lunge punish", "snapjaw, snapjaw, glintcrow, glintcrow",
  names=["Wild Hunt", "Feral Flock", "Moonlit Chase"],
  note="Four erratic hunters, two kinds: crows push Eli out of position and the Snapjaws lunge at the new row.")
T("foundry", "floor decay", "stamper, stamper, sparkplug, sparkplug",
  names=["Foundry", "Smelter", "Press Shop"],
  note="Cracks and Charged panels from four Clunks: the floor shrinks fast, so pick one kind and kill it first.")
T("roadkill_roost", "neutral pressure", "ramjack, glintcrow, glintcrow:open, glintcrow:open",
  names=["Roadkill Roost", "Crow Crossing", "Hard Shoulder"],
  note="Three crows roam into the neutral zone to bait Eli forward, and the Ramjack waits for exactly that.")

# ----- Gantry, Grubsack, Cinder (E 4-8, N 4/5-10, H 4-12/13) -----
T("rows_and_columns", "rows vs columns", "gantry, rivet, rivet", rules="diffrow 1 2",
  names=["Rows and Columns", "Crossbeam", "Grid Lock", "Load Bay"],
  note="The lesson pairing: girders say step sideways, rivets say step vertically. Both at once is the first real crossfire.")
T("crane_yard", "rows vs columns", "gantry, stamper, snapjaw|bilehopper|sparkplug",
  names=["Crane Yard", "Dock Work", "Heavy Lifting", "Drop Zone"],
  note="Girders punish standing in a column, stamps punish standing still: keep moving sideways across uncracked panels.")
T("crossbeam_duo", "rows vs columns", "gantry, rivet",
  names=["Girder and Bolt", "Rail and Rivet", "Two Axes"],
  note="The rows-vs-columns lesson in its smallest form: one column threat, one row threat, no noise.")
T("brood_line", "body block", "grubsack, rivet, rivet", rules="diffrow 1 2",
  names=["Brood Line", "Grub Shield", "Nursery Row", "Living Wall"],
  note="Grubs crawl down the rows and eat Eli's row shots, so the turrets get a living shield. Lobs and area Skills pay off.")
T("grub_shield", "body block", "grubsack, rivet|stamper",
  names=["Sack and Bolt", "Larva Guard", "First Brood"],
  note="A first summoner: shoot the grubs before they reach column 3, then go for the sack behind them.")
T("crane_and_brood", "body block", "grubsack, gantry, glintcrow|bilehopper|sparkplug|snapjaw",
  names=["Crane and Brood", "Shipping Grubs", "Cargo Hold", "Container Nest"],
  note="Gantry and Grubsack both hide in the back behind a wall of grubs; girders stop Eli camping one column to shoot them.")
T("ember_ditch", "floor decay", "cinder, bilehopper, bilehopper",
  names=["Ember Ditch", "Hot Spring", "Smoulder Pond", "Peat Fire"],
  note="Slow from a bile glob can leave Eli standing in fresh lava: dodge the glob first, then the fireball.")
T("ember_pair", "floor decay", "cinder, bilehopper|snapjaw",
  names=["Ember and Bile", "Kindling", "Brush Fire"],
  note="Cinder's lava trail and 3-tall splashes eat Eli's side; {s1} keeps him from settling on the safe panels.")
T("hot_floor", "floor decay", "cinder, stamper, stamper|snapjaw",
  names=["Hot Floor", "Forge Floor", "Kiln", "Anvil Yard"],
  note="Cracks and lava both eat Eli's side; by the end he's choosing between two bad panels. Kill Cinder first.")
T("grub_run", "body block", "grubsack, snapjaw, snapjaw",
  names=["Grub Run", "Larder", "Kennel and Brood", "Feeding Pen"],
  note="Snapjaw lunges stop at the first fighter, so grubs in a row shorten the bite: watch which rows are blocked.")
T("swamp_fire", "floor decay", "grubsack, cinder, glintcrow|snapjaw|bilehopper",
  names=["Swamp Fire", "Burning Nest", "Smoke Brood", "Ashen Clutch"],
  note="Grub bursts poison columns 2-4 and Cinder's lava covers the rest: hang back in columns 0-1 and pick the gaps.")
T("brood_mothers", "body block", "grubsack, grubsack, gantry|sparkplug|chiller",
  names=["Brood Mothers", "Nursery", "Grub Season", "Hatching Day"],
  note="Up to four grubs on the board at once, with {s2} behind them: keep shooting crawlers or get pushed to column 0.")
T("scaffold_roost", "rows vs columns", "gantry, glintcrow, glintcrow",
  names=["Scaffold Roost", "Crane Nest", "High Perch", "Rafters"],
  note="A sideways X dodge can step straight into the girder column: prefer vertical steps out of the feathers.")
T("night_shift", "clunk line", "gantry, sparkplug, ramjack",
  names=["Night Shift", "Overtime", "Heavy Industry", "Graveyard Crew"],
  note="The full early Clunk toolbox: column girders, row rams and charged floor, all on fixed beats.")
T("scorched_middle", "neutral pressure", "cinder:neutral, ramjack, sparkplug|glintcrow",
  names=["Scorched Middle", "Burnt Crossing", "Hot Median"],
  note="Cinder starts in the neutral zone: the middle fills with lava and becomes a ram lane. Fight from columns 0-2.")
T("hot_wiring", "floor decay", "cinder, sparkplug, ramjack|gantry",
  names=["Hot Wiring", "Live Coals", "Arc Furnace", "Short Fuse"],
  note="Lava and Charged panels from two factions: the floor on Eli's side is never fully safe, so keep stepping.")
T("fire_swamp", "floor decay", "cinder, cinder, bilehopper, bilehopper",
  names=["Fire Swamp", "Ash Bog", "Burning Marsh"],
  note="Two lava trails and slowing bile: Eli's side runs out of cool panels unless he kills a Cinder quickly.")
T("brood_den", "body block", "grubsack, grubsack, snapjaw, snapjaw",
  names=["Brood Den", "Nest of Teeth", "Grub Pit"],
  note="Grubs clog the rows the Snapjaws lunge down: a crowded, messy fight where area damage is king.")
T("iron_lattice", "rows vs columns", "gantry, rivet, rivet, rivet", rules="rows",
  names=["Iron Lattice", "Girder Grid", "Steel Web"],
  note="A girder and three bolt rows: one row and one column are always safe; stand where they cross.")

# ----- Chiller, Picket, Mirebloom, Leyleech (E 6-9, N 5/6/7-10/11/13, H 5/6-13/15/17) -----
T("cold_storage", "floor decay", "chiller, gantry, sparkplug|glintcrow|grubsack|isotope",
  names=["Cold Storage", "Freezer Aisle", "Frost Yard", "Cold Chain"],
  note="Ice turns a one-panel dodge into a slide, and a slide that stops in the girder column eats 22 damage.")
T("black_ice", "floor decay", "chiller, ramjack, glintcrow|sparkplug|cinder",
  names=["Black Ice", "Skid Row", "Ice Road", "Spinout"],
  note="Sliding on ice into Ramjack's lit row is the danger: leave the row early, never mid-slide.")
T("checkpoint", "column ownership", "picket, gantry, glintcrow|sparkplug|grubsack|isotope",
  names=["Checkpoint", "Border Post", "Customs", "Inspection"],
  note="Cordon shrinks Eli to columns 0-2 while girders hit his column: break the pylon or get squeezed.")
T("permit_office", "column ownership", "picket, chiller, mirebloom|leyleech|isotope|glintcrow",
  names=["Permit Office", "Toll Gate", "Frozen Border", "Red Tape"],
  note="Cordon pushes Eli back onto his own iced panels: slides in a 3-column box with {s2} adding pressure.")
T("no_mans_land", "neutral pressure", "leyleech:neutral, cinder, chiller|mirebloom|gantry|sparkplug",
  names=["No Man's Land", "Scorched Earth", "Dead Zone", "Burning Ley"],
  note="Leyleech regenerates in the neutral zone while Cinder's lava makes walking there to hit it hurt. Area Steal solves it.")
T("tidal_pull", "neutral pressure", "leyleech:neutral, ramjack, sparkplug|glintcrow|gantry",
  names=["Tidal Pull", "Ley Line", "Feeding Ground", "Undertow"],
  note="The tongue pulls Eli forward into Ramjack's ram lane: leave the leech's row while it paints.")
T("spore_garden", "floor decay", "mirebloom, cinder, glintcrow|grubsack|sparkplug",
  names=["Spore Garden", "Hothouse", "Compost Heap", "Greenhouse Fire"],
  note="Poison clouds and lava both deny floor and the vine root makes a late dodge stick. Keep two exits open.")
T("rooted", "control combo", "mirebloom, ramjack, gantry|sparkplug|chiller",
  names=["Rooted", "Root and Ram", "Tangled Lane", "Bramble Road"],
  note="Vine lash roots for 0.8s, Ramjack revs for 1.0s: rooted in Ramjack's row is the combo to fear.")
T("bog_bloom", "floor decay", "mirebloom, grubsack, glintcrow|cinder|leyleech",
  names=["Bog Bloom", "Rot Garden", "Mulch Pit", "Fen Nursery"],
  note="Grub bursts poison columns 2-4 and spore clouds poison the rest: stay mobile in columns 0-1.")
T("fire_and_ice", "floor decay", "chiller, cinder, mirebloom|glintcrow|ramjack",
  names=["Fire and Ice", "Thermal Shock", "Steam Vent", "Flashfreeze"],
  note="Ice and lava both linger on Eli's side; sliding off ice onto lava is the trap. Faction mix.")
T("cold_nursery", "body block", "grubsack, chiller, sparkplug|glintcrow|mirebloom",
  names=["Cold Nursery", "Frozen Brood", "Ice Clutch", "Winter Larvae"],
  note="Grubs block Eli's shots at the Chiller while its pellets come the other way; ice makes grub bursts harder to escape.")
T("turf_war", "column ownership", "picket, leyleech:neutral, mirebloom|chiller|isotope|cinder",
  names=["Turf War", "Contested Ground", "Border Dispute", "Claim Jump"],
  note="Picket's Cordon takes the neutral zone, which starves Leyleech's Regen: burst the leech while the Cordon holds.")
T("cold_snap", "floor decay", "chiller, sparkplug, sparkplug|glintcrow|ramjack",
  names=["Cold Snap", "Frost Circuit", "Cryo Line", "Static Frost"],
  note="Ice slides can carry Eli onto a Charged panel right before an arc: stop on clean floor.")
T("frost_bloom", "floor decay", "chiller, mirebloom, leyleech|isotope|picket|hydraling",
  names=["Frost Bloom", "Winter Garden", "Hoarfrost", "Rime Marsh"],
  note="Ice and poison clouds both cover Eli's side, and the vine root stops a slide dead: pick panels, not directions.")
T("swamp_leech", "neutral pressure", "mirebloom, leyleech:neutral, glintcrow|grubsack|hydraling|isotope",
  names=["Swamp Leech", "Mire Feast", "Sinkhole", "Peat Bog"],
  note="Spore clouds push Eli forward and Leyleech feeds in the middle: lobs and area Skills beat it without stepping up.")
T("cold_front", "row crossfire", "chiller, chiller, gantry|picket|ramjack",
  names=["Cold Front", "Freezer Burn", "Twin Coolers", "Polar Line"],
  note="Two sprays and two pellet rows ice most of Eli's side; {s2} punishes the slide. Chillers never chain a freeze.")
T("snow_squall", "swarm", "chiller, chiller, glintcrow, glintcrow",
  names=["Snow Squall", "Frost Flock", "Sleet Storm"],
  note="Feather X's push Eli across ice; two Chillers keep re-icing. Kill the crows first to make the floor readable.")
T("cryo_plant", "floor decay", "sparkplug, sparkplug, chiller, chiller",
  names=["Cryo Plant", "Cooling Tower", "Coolant Grid"],
  note="Ice slides and Charged panels from four Clunks: every step needs a plan for where it ends.")
T("deep_nursery", "body block", "grubsack, grubsack, chiller, chiller",
  names=["Deep Nursery", "Frozen Hatchery", "Cold Brood"],
  note="Four grubs soak shots while two Chillers ice Eli's rows: area Skills or a lot of patience.")
T("border_leeches", "column ownership", "picket, leyleech:open, leyleech:open, leyleech:open",
  names=["Border Leeches", "Siege of the Middle", "Leech Line"],
  note="Three leeches feed on the neutral zone until Picket's Cordon claims it: their Regen stops while the Cordon holds.")
T("wildfire_marsh", "floor decay", "mirebloom, mirebloom, cinder, cinder",
  names=["Wildfire Marsh", "Burning Bog", "Swamp Blaze"],
  note="Two kinds of floor denial doubled: by the end only a few panels are clean. Kill the Cinders to stop the lava.")
T("burning_lowlands", "neutral pressure", "leyleech:neutral, leyleech:neutral, cinder, cinder",
  names=["Burning Lowlands", "Ember Feeders", "Lava Leeches"],
  note="Leeches feed in the neutral zone behind a lava screen: lobs, columns and Area Steal, or a hot walk.")
T("leech_marsh", "neutral pressure", "mirebloom, mirebloom, leyleech:neutral, leyleech",
  names=["Leech Marsh", "Bloodmire", "Fen Feeders"],
  note="Spore clouds crowd Eli forward and Leyleech tongues pull him further: hold column 1 and use lobs.")
T("standoff", "column ownership", "picket, leyleech:neutral",
  names=["Standoff", "No Trespassing", "Two Claims"],
  note="Two strong enemies fighting over the neutral zone: wait for the Cordon to starve the leech, then burst it.")
T("leech_pair", "neutral pressure", "leyleech:neutral, leyleech:open", rules="diffrow 0 1",
  names=["Leech Pair", "Twin Siphons", "Ley Drinkers"],
  note="Two Regen leeches: out-damage them with Area Steal (Deny) or lobs, or the fight never ends.")

# ----- Late enemies: Isotope Hauler, Aegis Warden, Hydraling, Strafer, Gloam, Lullmoth -----
T("hot_cargo", "blast chain", "isotope, $x, $y", rules="adj 0 1; adj 0 2",
  choices={"x": late_x("isotope"), "y": late_x("isotope")},
  names=["Hot Cargo", "Spent Cores", "Meltdown Row", "Leaky Haul", "Fallout"],
  note="Isotope Hauler stands next to {xy}: kill it there and its 30-damage death blast hits them both.")
T("chain_reaction", "blast chain", "isotope, isotope, " + late_x("isotope"), rules="adj 0 1",
  names=["Chain Reaction", "Critical Mass", "Core Breach", "Domino Cores", "Half-Life"],
  note="Two haulers side by side: one kill can set off the other. Pop one while they touch, and never next to a crystal.")
T("escort_duty", "kill order", "warden, isotope, " + late_x("warden", "isotope"),
  names=["Escort Duty", "Armored Convoy", "Hazmat Escort", "Guarded Load"],
  note="Warden shields whichever ally is lowest: chip evenly or stun the tether, and kill the hauler beside its friends.")
T("shield_wall", "kill order", "warden, picket, " + late_x("warden", "picket"),
  names=["Shield Wall", "Riot Line", "Garrison", "Bulwark"],
  note="Picket takes Eli's reach while the Warden tops everyone up: stun the tether, then break the pylon.")
T("firing_line", "kill order", "warden, strafer, " + late_x("warden", "strafer"),
  names=["Firing Line", "Overwatch", "Covering Fire", "Gun Nest"],
  note="Warden keeps the Strafer shielded through every sweep: break the tether or the fight runs long.")
T("cold_sweep", "control combo", "chiller, strafer, " + late_x("chiller", "strafer"),
  names=["Cold Sweep", "Ice Rink", "Whiteout", "Slipstream"],
  note="Ice turns 'step into the green row' into a slide past it. Get onto clean floor before the sweep starts.")
T("sleepwalk", "control combo", "lullmoth, strafer, " + late_x("lullmoth", "strafer"),
  names=["Sleepwalk", "Lights Out", "Night Watch", "Dead Asleep"],
  note="The sweep never waits for a sleeper: dodge the dust (1.2s warning) first, always, then find the green row.")
T("hydra_pit", "blast chain", "hydraling, isotope, " + late_x("hydraling", "isotope"), rules="adj 0 1",
  names=["Hydra Pit", "Spare Heads", "Head Count", "Hydra Fuse"],
  note="Hydraheads spawn beside the body: kill the hydra first, then the hauler next to the heads clears them in one blast.")
T("phantom_shift", "stealth", "gloam, picket|chiller|warden, isotope|hydraling|lullmoth",
  names=["Phantom Shift", "Shadow Play", "Mirror Room", "Ghost Shift"],
  note="Row shots pass through a stealthed Gloam: Buster players hit {s1} and {s2} and wait for the 2s solid window.")
T("meat_shield", "body block", "grubsack, strafer, gloam|chiller|isotope|cinder",
  names=["Meat Shield", "Brood Cover", "Grub Bunker", "Fodder Line"],
  note="Grubs crawl in front of the Strafer and eat Eli's row shots: lobs, columns and area Skills earn their keep.")
T("ghost_escort", "stealth", "gloam, warden, " + late_x("gloam", "warden"),
  names=["Ghost Escort", "Phantom Guard", "Veiled Convoy", "Shroud"],
  note="Warden shields the lowest ally, and a stealthed Gloam is hard to lower: focus the Warden first.")
T("lullaby_hydra", "control combo", "lullmoth, hydraling, " + late_x("lullmoth", "hydraling"),
  names=["Lullaby Hydra", "Cradle Song", "Nursery Rhyme", "Sleeping Heads"],
  note="Sleep plus a 3-row spit: the hydra's dark row is the only safe one, so never fall asleep outside it.")
T("hex_sweep", "stealth", "gloam, strafer, " + late_x("gloam", "strafer"),
  names=["Hex and Sweep", "Ghost Gunner", "Blind Fire", "Shadow Barrage"],
  note="Blind from a sigil makes Eli's shots miss while the sweep keeps coming: dodge the sigils above all.")
T("night_garden", "control combo", "lullmoth, mirebloom|leyleech, " + late_x("lullmoth"),
  names=["Night Garden", "Moonflower", "Dream Bog", "Nightshade"],
  note="A sleeping Eli can't dodge {s1}'s area denial: the dust's one-step dodge always comes first.")
T("grid_sweep", "rows vs columns", "strafer, gantry, " + late_x("strafer", "gantry"),
  names=["Grid Sweep", "Crosshatch", "Plaid", "Lattice Fire"],
  note="Eli dodges a girder column and a row sweep at once: step sideways into the green row when you can.")
T("kill_box", "column ownership", "picket, strafer, " + late_x("picket", "strafer"),
  names=["Kill Box", "Penned In", "Corral", "Holding Pen"],
  note="Cordon pins Eli to columns 0-2 and the sweep combs every row: break the pylon to get room to dodge.")
T("hibernation", "control combo", "chiller, lullmoth, " + late_x("chiller", "lullmoth"),
  names=["Hibernation", "Long Winter", "Cold Sleep", "Frost Dream"],
  note="Freeze and Sleep both stop Eli; control immunity keeps them from chaining, but the third enemy cashes in.")
T("leech_haunt", "neutral pressure", "leyleech:neutral, gloam, " + late_x("leyleech", "gloam"),
  names=["Leech Haunt", "Haunted Middle", "Ley Ghost", "Hollow Ground"],
  note="Two enemies that row shots struggle with (Regen and stealth): lobs, columns and area Skills carry this one.")
T("many_heads", "kill order", "hydraling, hydraling, warden|isotope|lullmoth|picket", rules="diffrow 0 1",
  names=["Many Heads", "Hydra Brood", "Twin Hydras", "Heads Up"],
  note="Each hydra splits into two heads: kill them one at a time and clear the heads, or four heads swarm at once.")
T("shade_pair", "stealth", "gloam, gloam, " + late_x("gloam"),
  names=["Shade Pair", "Double Vision", "Mirrors", "Afterimages"],
  note="Two Gloams blink and fade on different beats: area and column attacks are the reliable answer.")
T("quarantine", "column ownership", "picket, isotope, " + late_x("picket", "isotope"),
  names=["Quarantine", "Hot Zone", "Exclusion Zone", "Containment"],
  note="Cordon holds Eli back while canisters stack Radiation: kill the hauler next to its friends, far from crystals.")
T("graveyard_shift", "control combo", "isotope, lullmoth, " + late_x("isotope", "lullmoth"),
  names=["Graveyard Shift", "Glow in the Dark", "Sleeping Sickness", "Night Haul"],
  note="Canisters land on a sleeping Eli for free Radiation stacks: the dust dodge matters more than the canister.")
T("menagerie", "faction mix", "hydraling, gloam, lullmoth",
  names=["Wixer Menagerie", "Failed Familiars", "Bestiary"],
  note="Three late Amalgamites with three different tricks: split, stealth and sleep. Erratic, but each one is readable.")
T("reject_battalion", "kill order", "strafer, warden, isotope",
  names=["Reject Battalion", "Cybyte Leftovers", "Decommissioned"],
  note="The late Clunk line: shielded sweeps and a hauler to blow up beside them. Kill order decides this fight.")
T("picket_hydra", "column ownership", "picket, hydraling, " + late_x("picket", "hydraling"),
  names=["Hydra Pen", "Moat", "Gatekeeper", "Dragon's Gate"],
  note="Cordon pushes Eli back while three rows of globs come in: the dark row and the pylon are both priorities.")
T("scorch_sweep", "floor decay", "cinder, strafer, " + late_x("cinder", "strafer"),
  names=["Scorch Sweep", "Firestorm", "Burn Line", "Heat Haze"],
  note="Lava cuts off the green row's panels: watch where the safe row is before the fire lands there.")
T("tangle_sweep", "control combo", "mirebloom, strafer, " + late_x("mirebloom", "strafer"),
  names=["Tangle Sweep", "Bramble Barrage", "Thorn Gun", "Snare Line"],
  note="The vine root (0.8s) never syncs on purpose, but a rooted Eli can't reach the green row: leave the vine row early.")
T("frozen_spit", "control combo", "hydraling, chiller, " + late_x("hydraling", "chiller"),
  names=["Frozen Spit", "Ice Hydra", "Glacier Serpent", "Cold Blood"],
  note="Ice slides can overshoot the hydra's dark row: step early and short.")
T("haunted_cargo3", "stealth", "gloam, isotope, isotope", rules="adj 1 2",
  names=["Haunted Cargo", "Ghost Freight", "Spectral Haul"],
  note="The two haulers touch: pop one for a chain blast that hits the Gloam even while it's stealthed.")
T("leyleech_late", "neutral pressure", "leyleech:neutral, hydraling|isotope|picket, " + late_x("leyleech"),
  names=["Leyline Feast", "Drinking Hole", "Watering Hole", "Wellspring"],
  note="Leyleech heals in the middle while {s1} keeps Eli busy: Area Steal or Deny Skills turn this fight around.")

# ----- Late 4-enemy scenes (two types only) -----
T("hot_zone", "column ownership", "picket, isotope, isotope, isotope", rules="adj 1 2",
  names=["Reactor Gate", "Exclusion Line", "Rad Checkpoint"],
  note="Three haulers behind a Cordon: blasts chain if Eli waits for two to touch. Radiation stacks fast if he doesn't dodge.")
T("hazmat_convoy", "kill order", "warden, isotope, isotope, isotope", rules="adj 1 2",
  names=["Hazmat Convoy", "Waste Train", "Dirty Parade", "Toxic Escort"],
  note="The Warden shields the lowest hauler, so chain blasts are the fast way through: kill one next to two.")
T("bombardment", "blast chain", "strafer, isotope, isotope, isotope", rules="adj 1 2",
  names=["Bombardment", "Shelling", "Fallout Barrage"],
  note="Canisters on Eli's panel and a sweep through every row: chain the haulers early or drown in Radiation.")
T("toxic_heads", "blast chain", "hydraling, hydraling, isotope, isotope", rules="adj 0 2",
  names=["Toxic Heads", "Rad Hydras", "Mutant Pool", "Glowing Brood"],
  note="Hydraheads spawn next to the body, and a hauler blast beside them clears the heads: kill in the right order.")
T("haunted_cargo4", "stealth", "gloam, gloam, isotope, isotope", rules="adj 2 3",
  names=["Ghost Train", "Phantom Freight", "Haunted Depot", "Midnight Cargo"],
  note="Blasts hit stealthed Gloams too: the haulers are the best weapon in the scene if Eli lets them touch.")
T("nightmare_pond", "stealth", "gloam, gloam, hydraling, hydraling",
  names=["Nightmare Pond", "Black Water", "Drowned Mirror", "Sunken Shrine"],
  note="A late Wixer horror show: stealth, splits and sigils. Area Skills and Longsword reach decide it.")
T("shade_guard", "stealth", "warden, gloam, gloam, gloam",
  names=["Shade Guard", "Veil Wall", "Night Escort", "Umbral Watch"],
  note="Three Gloams fade on different beats behind a shield-tethering Warden: stun the tether, then hunt the solid ones.",
  only=["hard"])
T("leyline_haunt", "neutral pressure", "leyleech:neutral, leyleech:open, gloam, gloam",
  names=["Leyline Haunt", "Wraith Well", "Ghost Ley"],
  note="Regen leeches and stealthed Gloams both laugh at row shots: lobs, columns and Area Steal carry this.")
T("coolant_leak", "blast chain", "isotope, isotope, chiller, chiller", rules="adj 0 1",
  names=["Coolant Leak", "Cold Fusion", "Reactor Ice"],
  note="Ice slides into canister lobs; the touching haulers are a free chain blast if Eli can stand still long enough.")
T("rot_and_rads", "floor decay", "isotope, isotope, mirebloom, mirebloom", rules="adj 0 2",
  names=["Rot and Rads", "Sludge Yard", "Toxic Garden"],
  note="Poison clouds and Radiation stack on Eli's side: blow a hauler next to a Mirebloom to thin both at once.")
T("nightshift_haul", "control combo", "lullmoth, isotope, isotope, isotope", rules="adj 1 2",
  names=["Nightshift Haul", "Sleeping Cargo", "Dreamless Freight"],
  note="Three canister lobs aimed at a sleeping Eli: the dust dodge is everything. Chain the haulers to end it fast.")
T("glacier_gun", "control combo", "strafer, chiller, chiller, chiller",
  names=["Glacier Gun", "Permafrost Battery", "Frozen Front"],
  note="Most of Eli's side is ice when the sweep starts: slides past the green row are the danger. Kill one Chiller early.")
T("cold_garrison", "kill order", "warden, chiller, chiller, chiller",
  names=["Cold Garrison", "Ice Wall", "Frost Bastion"],
  note="Shielded Chillers ice Eli's rows on rotation: stun the Warden's tether and focus one Chiller at a time.")
T("ghost_checkpoint", "column ownership", "picket, gloam, gloam, gloam",
  names=["Ghost Checkpoint", "Haunted Border", "Phantom Post"],
  note="Cordon pins Eli back while three Gloams fade in and out: break the pylon, then time the solid windows.",
  only=["hard"])
T("dreamwalkers", "control combo", "lullmoth, gloam, gloam, gloam",
  names=["Dreamwalkers", "Sleep Paralysis", "Night Terrors", "Waking Dream"],
  note="Sigils land on a sleeping Eli: dodge the dust first, every time. Area Skills catch the Gloams while they fade.",
  only=["hard"])
T("cinder_haulers", "floor decay", "cinder, cinder, isotope, isotope", rules="adj 2 3",
  names=["Burning Cargo", "Furnace Yard", "Slag Heap"],
  note="Lava trails and Radiation canisters: pop the touching haulers to blast the Cinders before the floor is gone.")

T("ghost_battery", "stealth", "strafer, gloam, gloam, gloam",
  names=["Ghost Battery", "Phantom Artillery", "Spectral Guns"],
  note="Three Gloams blink between sweeps and their Blind makes Eli's return fire miss: dodge sigils first, then the sweep.",
  only=["hard"])
T("mist_hydra", "stealth", "hydraling, gloam, gloam, gloam",
  names=["Hydra in the Mist", "Fogbound Serpent", "Veiled Heads"],
  note="The hydra is the only enemy that's always solid: kill it in a Gloam blind spot, then hunt the shades.",
  only=["hard"])
T("rad_serpent", "blast chain", "hydraling, isotope, isotope, isotope", rules="adj 0 1; adj 1 2",
  names=["Rad Serpent", "Glowing Coils", "Fallout Hydra"],
  note="Haulers packed around the hydra: kill the hydra first, then pop a hauler beside its heads for a chain that clears them.",
  only=["hard"])

# ----- Late 2-enemy scenes (both 150+ HP) -----
T("firing_squad", "kill order", "warden, strafer",
  names=["Firing Squad", "Gun and Shield", "Sentry Pair"],
  note="Warden shields the Strafer between sweeps: stun the tether or burst through the 40 shield.")
T("hydra_den", "kill order", "hydraling, hydraling", rules="diffrow 0 1",
  names=["Hydra Den", "Six Heads", "Twin Coils of Teeth"],
  note="Two hydras means up to four heads later: finish the heads from the first kill before starting the second.")
T("twin_shades", "stealth", "gloam, gloam",
  names=["Twin Shades", "Two Shadows", "Eclipse"],
  note="Two Gloams fading on different beats: there's usually one solid, so always have a target.")
T("ghost_gun", "stealth", "strafer, gloam",
  names=["Ghost Gun", "Silent Sweep", "Phantom Battery"],
  note="Blind from the sigils makes Eli's shots miss right when the sweep gives him time to shoot.")
T("spill", "blast chain", "isotope, isotope", rules="adj 0 1",
  names=["Spill", "Twin Cores", "Breach"],
  note="Two touching haulers: one kill chains the other. The puzzle is waiting for them to stay together.")
T("hazard_cordon", "column ownership", "picket, isotope",
  names=["Hazard Cordon", "Fenced Fallout", "Barricade"],
  note="Cordon pushes Eli back into canister range: the pylon is the first target, every time.")
T("undying_guard", "kill order", "warden, hydraling",
  names=["Undying Guard", "Shielded Serpent", "Guardian Coil"],
  note="The Warden shields the hydra and then its heads: kill the Warden first or fight three shielded bodies.")
T("lone_escort", "kill order", "warden, isotope",
  names=["Lone Escort", "Last Delivery", "Cargo Guard"],
  note="Kill the hauler next to the Warden: the 30-damage blast chips it, but watch for the shield.")
T("shadow_hydra", "stealth", "gloam, hydraling",
  names=["Shadow Hydra", "Dusk Serpent", "Mirror Heads"],
  note="Stealth and split: the hydra is the safer first kill, while the Gloam's sigils keep Eli honest.")
T("lockdown", "column ownership", "picket, warden",
  names=["Lockdown", "Curfew", "Locked Gate"],
  note="Cordon and a shielded pylon-builder: stun the tether, break the pylon, then burn the Picket down.")
T("sweep_and_spit", "row crossfire", "strafer, hydraling",
  names=["Sweep and Spit", "Rowkeeper", "Double Barrage"],
  note="The sweep's green row and the hydra's dark row rarely match: find the row that is safe from both.")
T("heavy_ordnance", "blast chain", "strafer, isotope",
  names=["Heavy Ordnance", "Ammo Dump", "Powder Keg"],
  note="Canisters and sweeps: kill the hauler next to the Strafer for a free 30-damage chip.")
T("leyline_hydra", "neutral pressure", "leyleech:neutral, hydraling",
  names=["Leyline Hydra", "Spring Serpent", "Ley Coil"],
  note="The leech feeds in the middle while the hydra's globs hold three rows: Area Steal starves one, lobs hit both.")


# ---------------------------------------------------------------------------
# CURATED SCENES: hand-placed scenes that always go in, before the generator fills the rest.
# Use these when a generated scene reads poorly and you want an exact layout.
# ---------------------------------------------------------------------------
CURATED_SCENES = [
    # (difficulty, round, name, theme, enemies, note)
    ("easy", 1, "First Steps", "first lessons",
     "clunk_rivet@7,1; amal_bilehopper@5,2",
     "The gentlest opener: one turret on row 1, one hopper in front on another row. Every tell, nothing overlapping."),
    ("normal", 1, "Wake-Up Call", "first lessons",
     "clunk_rivet@6,0; clunk_rivet@7,3; amal_bilehopper@5,1",
     "Turrets on the outer rows leave the middle rows to the hopper's shadows: three tells from the first second."),
    ("hard", 1, "Cold Open", "row crossfire",
     "clunk_rivet@6,0; clunk_rivet@7,2; amal_bilehopper@5,1; amal_bilehopper@5,3",
     "Hard Rivets fire double shots: two bolt rows and two hoppers, so a late dodge always costs something."),
    ("easy", 6, "Rail and Ice", "rows vs columns",
     "clunk_gantry@7,0; clunk_chiller@6,2; amal_glintcrow@5,3",
     "Girder columns, row sprays and feather X's: the first scene where every dodge direction has a cost."),
    ("normal", 11, "First Sweep", "row crossfire",
     "clunk_strafer@7,1; clunk_chiller@5,2; clunk_picket@5,0",
     "The Strafer's debut, with a Chiller to ice the slides and a Picket to pin Eli back. Learn the green row here."),
    ("hard", 8, "Welcome to Hard", "row crossfire",
     "clunk_strafer@7,2; clunk_isotope@6,1; amal_cinder@5,3",
     "Strafer arrives early on Hard: lava blocks the green row and the hauler blast is the shortcut."),
    ("easy", 9, "Last Stand", "kill order",
     "clunk_warden@7,1; clunk_isotope@6,1; amal_hydraling@5,2",
     "The Easy run's last regular fight: a shielded hauler beside a hydra. Kill the hauler next to the heads."),
    ("normal", 14, "Final Approach", "kill order",
     "clunk_warden@7,2; clunk_strafer@6,0; amal_lullmoth@4,3",
     "Shielded sweeps with a Lullmoth drifting through the neutral zone: the last test before Facsimile."),
    ("hard", 19, "Point of No Return", "blast chain",
     "clunk_strafer@7,0; clunk_isotope@6,2; clunk_isotope@5,2; clunk_isotope@5,3",
     "The last regular Hard fight: a sweep over three touching haulers. One well-timed kill chains all three; a bad one irradiates Eli."),
]


# ---------------------------------------------------------------------------
# THE GENERATOR
# ---------------------------------------------------------------------------
def size_plan(difficulty, index, count):
    """How many 2-, 3- and 4-enemy scenes a round gets. `index` is 1 for the first regular round.
    Early rounds get a few small scenes; later rounds get more 4-enemy scenes; Hard is harsher.
    In the late part, the 2-enemy scene must be two strong (150+ HP) enemies."""
    early_count = len(early_rounds(difficulty))
    if difficulty == "hard" and 3 < index <= early_count:
        plan = (0, 8, 2)   # Hard drops the small scenes sooner than the rule requires
    elif index <= early_count:
        plan = {"easy": (3, 6, 1), "normal": (2, 7, 1), "hard": (1, 7, 2)}[difficulty]
    elif index <= round(count * 2 / 3):
        plan = {"easy": (0, 8, 2), "normal": (0, 7, 3), "hard": (0, 6, 4)}[difficulty]
    else:
        plan = {"easy": (1, 7, 2), "normal": (1, 6, 3), "hard": (1, 4, 5)}[difficulty]
    twos, threes, fours = plan
    return [4] * fours + [2] * twos + [3] * threes  # hardest-to-fill sizes first


def target_threat(difficulty, index, count):
    """The average THREAT per enemy we aim for, rising through the run. Hard starts higher."""
    progress = (index - 1) / max(1, count - 1)
    start, end = {"easy": (1.0, 3.0), "normal": (1.0, 3.5), "hard": (1.2, 3.9)}[difficulty]
    return start + (end - start) * progress


def resolve_theme(theme, enemies, difficulty, round_number, rng, fair_gap):
    """Pick concrete enemies for each slot of a theme, or return None if the round can't host it.
    Among the allowed options, prefer enemies that have been used less than their fair share."""
    def copies_allowed(e):
        # Debut rule: in the first round an enemy can appear (after round 1), only one copy per
        # scene, so new enemies are introduced alone before they show up in packs.
        first = enemies[e]["rounds"][difficulty][0]
        if first == round_number and round_number != regular_rounds(difficulty)[0]:
            return 1
        return MAX_COPIES.get(e, 4)

    def pick(options, taken):
        allowed = [e for e in options if is_available(enemies, e, difficulty, round_number)
                   and taken.count(e) < copies_allowed(e)]
        if not allowed:
            return None
        # fair_gap > 0 means "under-used so far"; add a little randomness to break ties.
        return max(allowed, key=lambda e: fair_gap[e] + rng.random() * 1.5)

    chosen_vars = {}
    if difficulty not in theme.only:
        return None
    picked = []
    for options, hint in theme.slots:
        if isinstance(options, str):                 # "$x": shared choice
            var = options[1:]
            if var not in chosen_vars:
                chosen_vars[var] = pick(theme.choices[var], picked)
            enemy_id = chosen_vars[var]
            if enemy_id is not None and picked.count(enemy_id) >= copies_allowed(enemy_id):
                enemy_id = None
        else:
            enemy_id = pick(options, picked)
        if enemy_id is None:
            return None
        columns = [c for c in HINT_COLUMNS[hint] if c in START_COLUMNS[enemy_id]]
        if not columns:
            return None
        picked.append(enemy_id)
    return picked, chosen_vars


def slot_columns(theme, picked):
    columns = []
    for (options, hint), enemy_id in zip(theme.slots, picked):
        columns.append([c for c in HINT_COLUMNS[hint] if c in START_COLUMNS[enemy_id]])
    return columns


def rules_hold(theme, panels):
    for rule in theme.rules:
        kind = rule[0]
        if kind == "rows":
            if len(set(r for _, r in panels)) != len(panels):
                return False
            continue
        a, b = panels[int(rule[1])], panels[int(rule[2])]
        if kind == "adj" and max(abs(a[0] - b[0]), abs(a[1] - b[1])) != 1:
            return False
        if kind == "row" and a[1] != b[1]:
            return False
        if kind == "diffrow" and a[1] == b[1]:
            return False
        if kind == "nextrow" and abs(a[1] - b[1]) != 1:
            return False
        if kind == "farrow" and abs(a[1] - b[1]) < 2:
            return False
    return True


# Enemies that patrol up and down one column (Gantry's rail, Rivet's loop, Picket's beat,
# Warden's guard post, Strafer's back columns). Another enemy in that column blocks the patrol.
# Gantry's rail is never shared (a hard rule for the generator, a warning in the checker);
# for the others, sharing is only discouraged.
RAIL_ONLY = ["clunk_gantry"]
COLUMN_PATROLLERS = ["clunk_gantry", "clunk_rivet", "clunk_picket", "clunk_warden", "clunk_strafer"]


def shares_rail(layout):
    """True if an enemy stands in Gantry's rail column (the Gantry's own column)."""
    for eid, col, _ in layout:
        if eid in RAIL_ONLY and sum(1 for _, c, _ in layout if c == col) > 1:
            return True
    return False


# Enemies whose main threat is a shot down their own row: it reads badly if an ally
# stands right in front of them in that row (does the ally block the shot? see open questions).
ROW_SHOOTERS = ["clunk_rivet", "clunk_gantry", "clunk_chiller", "clunk_picket", "clunk_warden", "amal_leyleech"]


def placement_score(layout, rng):
    """Small preferences that make a layout easier to read. Higher is better."""
    score = 0.0
    for eid, col, row in layout:
        if eid in ROW_SHOOTERS and any(o_row == row and o_col < col for o_id, o_col, o_row in layout
                                       if (o_id, o_col, o_row) != (eid, col, row)):
            score -= 1.0
    for eid, col, row in layout:
        if eid in COLUMN_PATROLLERS:
            score -= 1.5 * (sum(1 for _, c, _ in layout if c == col) - 1)
    same_type_same_row = Counter((eid, row) for eid, _, row in layout)
    score -= 0.8 * sum(n - 1 for n in same_type_same_row.values())
    score += 0.3 * len(set(row for _, _, row in layout))
    return score + rng.random() * 0.6


def place(theme, picked, rng, used_keys, round_layouts):
    """Try many random placements and keep the best legal one that isn't a duplicate."""
    columns = slot_columns(theme, picked)
    best, best_score = None, None
    for _ in range(600):
        panels = []
        for cols in columns:
            free = [(c, r) for c in cols for r in BOARD_ROWS if (c, r) not in panels]
            if not free:
                break
            panels.append(rng.choice(free))
        if len(panels) != len(picked) or not rules_hold(theme, panels):
            continue
        layout = [(eid, c, r) for eid, (c, r) in zip(picked, panels)]
        if shares_rail(layout) or layout_key(layout) in used_keys:
            continue
        if any(near_duplicate(layout, other) for other in round_layouts):
            continue
        score = placement_score(layout, rng)
        if best is None or score > best_score:
            best, best_score = layout, score
    return best


def format_note(theme, picked, chosen_vars, enemies):
    values = {var: enemies[eid]["name"] for var, eid in chosen_vars.items()}
    values.update({f"s{i}": enemies[eid]["name"] for i, eid in enumerate(picked)})
    # {xy} reads "Chiller and Picket", or "two Chillers" when both picks are the same enemy.
    if "x" in values and "y" in values:
        same = chosen_vars["x"] == chosen_vars["y"]
        values["xy"] = f"two {values['x']}s" if same else f"{values['x']} and {values['y']}"
    return theme.note.format(**values)


def generate(enemies):
    rng = random.Random(SEED)
    names_seen = set()
    for theme in THEMES:  # catch copy-paste mistakes in the theme list
        for name in theme.names:
            if name in names_seen:
                raise SystemExit(f"theme name '{name}' is used twice in THEMES")
            names_seen.add(name)

    rows = []
    for difficulty in DIFFICULTIES:
        rounds = regular_rounds(difficulty)
        used_keys = set()
        used_names = set()
        theme_uses = Counter()
        # fair_gap[e] = (fair share of placements so far) - (placements so far). Positive = under-used.
        fair_gap = defaultdict(float)
        for index, round_number in enumerate(rounds, start=1):
            plan = size_plan(difficulty, index, len(rounds))
            target = target_threat(difficulty, index, len(rounds))
            available = [e for e in enemies if is_available(enemies, e, difficulty, round_number)]
            round_scenes = []   # (size, name, theme tag, layout, note)
            round_layouts = []
            round_themes = set()

            # 1) Curated scenes for this round go in first.
            for c_diff, c_round, name, tag, text, note in CURATED_SCENES:
                if (c_diff, c_round) != (difficulty, round_number):
                    continue
                layout = parse_enemies_field(text)
                round_scenes.append((len(layout), name, tag, layout, note))
                round_layouts.append(layout)
                used_keys.add(layout_key(layout))
                used_names.add(name)
                if len(layout) in plan:
                    plan.remove(len(layout))
                else:
                    plan.pop()

            # 2) Fill the rest of the plan from themes.
            #    First try a theme not used yet this round in the planned size. If none fits (round 1
            #    only has two enemy types, so few themes), allow a second scene from the same theme
            #    (different name and layout). Only then change the size.
            for size in plan:
                placed = False
                attempts = [(size, False), (size, True)] + \
                           [(s, reuse) for s in (3, 4, 2) if s != size for reuse in (False, True)]
                for try_size, allow_reuse in attempts:
                    candidates = []
                    for theme in THEMES:
                        if theme.size != try_size or (theme.key in round_themes and not allow_reuse):
                            continue
                        free_names = [n for n in theme.names if n not in used_names]
                        if not free_names:
                            continue
                        resolved = resolve_theme(theme, enemies, difficulty, round_number, rng, fair_gap)
                        if resolved is None:
                            continue
                        picked, chosen_vars = resolved
                        if try_size == 2 and round_number not in early_rounds(difficulty) and \
                                not all(enemies[e]["hp"] >= STRONG_HP for e in picked):
                            continue
                        if try_size == 4 and len(set(picked)) > 2:
                            continue
                        avg = sum(THREAT[e] for e in picked) / len(picked)
                        score = -2.0 * abs(avg - target)
                        score -= 1.2 * theme_uses[theme.key]
                        # Spread enemies around: favour under-used enemies across the run...
                        score += 0.4 * sum(fair_gap[e] for e in picked) / len(picked)
                        # ...and avoid one enemy showing up in most scenes of the same round.
                        for e in set(picked):
                            score -= 0.5 * sum(1 for sc in round_scenes if any(x[0] == e for x in sc[3]))
                        same_mix = sum(1 for sc in round_scenes if Counter(x[0] for x in sc[3]) == Counter(picked))
                        score -= 1.5 * same_mix
                        score += rng.random() * 0.8
                        candidates.append((score, theme.key, theme, picked, chosen_vars))
                    candidates.sort(key=lambda c: (-c[0], c[1]))
                    for _, _, theme, picked, chosen_vars in candidates:
                        layout = place(theme, picked, rng, used_keys, round_layouts)
                        if layout is None:
                            continue
                        # Rotate the name list per difficulty so the same theme gets different names.
                        offset = DIFFICULTIES.index(difficulty)
                        ordered = theme.names[offset % len(theme.names):] + theme.names[:offset % len(theme.names)]
                        name = next(n for n in ordered if n not in used_names)
                        note = format_note(theme, picked, chosen_vars, enemies)
                        round_scenes.append((len(layout), name, theme.tag, layout, note))
                        round_layouts.append(layout)
                        round_themes.add(theme.key)
                        used_keys.add(layout_key(layout))
                        used_names.add(name)
                        theme_uses[theme.key] += 1
                        placed = True
                        break
                    if placed:
                        break
                if not placed:
                    print(f"WARNING: could not fill a {size}-enemy scene in {difficulty} round {round_number}")

            # 3) Update the fairness tracker: each available enemy "deserved" an equal share.
            slots = sum(s[0] for s in round_scenes)
            for e in available:
                fair_gap[e] += slots / len(available)
            for scene in round_scenes:
                for eid, _, _ in scene[3]:
                    fair_gap[eid] -= 1

            # 4) Write the round out: smaller scenes first, then by how tough they are.
            round_scenes.sort(key=lambda s: (s[0], sum(THREAT[e[0]] for e in s[3]), s[1]))
            for number, (size, name, tag, layout, note) in enumerate(round_scenes, start=1):
                rows.append({
                    "id": f"{ID_LETTER[difficulty]}{round_number:02d}_{number:02d}",
                    "difficulty": difficulty,
                    "round": round_number,
                    "name": name,
                    "enemies": format_enemies_field(layout),
                    "size": size,
                    "theme": tag,
                    "notes": note,
                    "status": "idea",
                })
    return rows


def write_scenes(rows, path):
    with open(path, "w", newline="", encoding="utf-8") as f:
        writer = csv.DictWriter(f, fieldnames=SCENE_COLUMNS, lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def main():
    parser = argparse.ArgumentParser(description="Generate or check design/content/scenes.csv")
    parser.add_argument("--check", action="store_true", help="only check the existing scenes.csv")
    parser.add_argument("--file", type=Path, default=SCENES_CSV,
                        help="which scenes file to write/check (default: design/content/scenes.csv)")
    args = parser.parse_args()
    path = args.file.resolve()

    enemies = load_enemies()
    missing = sorted(set(enemies) - set(START_COLUMNS))
    if missing:
        raise SystemExit(f"enemies.csv has regular enemies with no START_COLUMNS entry: {missing}")

    if not args.check:
        rows = generate(enemies)
        write_scenes(rows, path)
        print(f"Wrote {len(rows)} scenes to {path}\n")
    sys.exit(run_check(path, enemies))


if __name__ == "__main__":
    main()

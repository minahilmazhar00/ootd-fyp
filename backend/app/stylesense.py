"""StyleSense v0: rule-based, mood-driven outfit recommender.

Knowledge base: for each mood, how well each clothing category fits (0-1), which colours suit it,
and which colour tone (warm / cool / neutral) it prefers.

Scoring (all values 0-1):
    item score   = 0.55 * category fit + 0.30 * colour fit + 0.15 * tone fit
    harmony      = how well two colours go together (neutrals, same tone, analogous, complementary)
    outfit score = 0.60 * mean(main piece scores) + 0.25 * main harmony + 0.15 * mean(accessory scores)

Main pieces are either top + bottom or a one-piece. Shoes are then added, and a layer, jewellery
and bag only when they suit the mood; each is picked by 0.7 * item score + 0.3 * harmony with the
main piece. Main pieces whose mood fit is below MIN_MAIN_FIT are not offered as a look for that mood.
Every outfit comes with a score breakdown and a plain-language reason (explainability).

The weights below are hand-chosen starting values, not experimentally tuned. They are kept in one
place so they can be adjusted and evaluated (e.g. against user feedback) later.
"""
from dataclasses import dataclass, field
from itertools import product

from .colour import NEUTRALS, colour_hue
from .taxonomy import slot_of

MOODS: dict[str, dict] = {
    "desi": {
        "label": "Desi",
        "categories": {
            "kurta": 1.0, "kameez": 1.0, "shalwar": 1.0, "sharara": 1.0, "lehenga": 1.0,
            "dupatta": 1.0, "shawl": 0.7, "khussa": 1.0, "jhumka": 1.0, "bangles": 1.0,
            "trousers": 0.5, "sandals": 0.6, "heels": 0.6, "necklace": 0.6, "earrings": 0.6,
            "ring": 0.5, "handbag": 0.5,
        },
        "colours": {"maroon", "mustard", "gold", "red", "green", "peach", "pink", "off-white", "teal", "orange"},
        "tone": "warm",
    },
    "chic": {
        "label": "Chic",
        "categories": {
            "blouse": 1.0, "shirt": 0.8, "trousers": 1.0, "skirt": 0.8, "dress": 1.0, "jacket": 1.0,
            "heels": 1.0, "handbag": 1.0, "necklace": 0.8, "earrings": 0.8, "watch": 0.8, "boots": 0.6,
            "jeans": 0.5, "ring": 0.6,
        },
        "colours": {"black", "white", "beige", "navy", "grey", "off-white", "red"},
        "tone": "neutral",
    },
    "vintage": {
        "label": "Vintage",
        "categories": {
            "blouse": 1.0, "skirt": 1.0, "dress": 1.0, "sweater": 0.8, "trousers": 0.7, "boots": 0.8,
            "heels": 0.7, "necklace": 0.7, "earrings": 0.7, "watch": 0.6, "handbag": 0.7, "shirt": 0.6,
            "jacket": 0.6, "shawl": 0.6,
        },
        "colours": {"maroon", "mustard", "brown", "olive", "beige", "off-white", "navy", "peach"},
        "tone": "warm",
    },
    "modern": {
        "label": "Modern",
        "categories": {
            "t-shirt": 0.8, "shirt": 0.9, "jeans": 1.0, "trousers": 0.9, "jacket": 1.0, "jumpsuit": 1.0,
            "dress": 0.7, "sneakers": 1.0, "boots": 0.8, "watch": 0.8, "handbag": 0.7, "earrings": 0.6,
        },
        "colours": {"black", "white", "grey", "navy", "blue", "olive", "beige"},
        "tone": "neutral",
    },
    "clean_girl": {
        "label": "Clean Girl",
        "categories": {
            "blouse": 0.9, "t-shirt": 0.9, "shirt": 0.8, "trousers": 1.0, "jeans": 0.8, "skirt": 0.7,
            "dress": 0.8, "sandals": 0.8, "sneakers": 0.8, "heels": 0.6, "earrings": 1.0,
            "necklace": 0.8, "ring": 0.8, "bangles": 0.6, "handbag": 0.7,
        },
        "colours": {"white", "off-white", "beige", "grey", "mint", "sky blue", "peach", "gold"},
        "tone": "neutral",
    },
    "cutesy": {
        "label": "Cutesy",
        "categories": {
            "t-shirt": 0.8, "blouse": 1.0, "skirt": 1.0, "dress": 1.0, "shorts": 0.8, "sweater": 0.8,
            "sneakers": 0.9, "sandals": 0.8, "earrings": 0.8, "bangles": 0.6, "ring": 0.6, "handbag": 0.7,
        },
        "colours": {"pink", "peach", "lavender", "lilac", "mint", "sky blue", "white", "yellow"},
        "tone": None,  # mixes warm and cool pastels
    },
}

UNLISTED_CATEGORY_FIT = 0.2  # categories a mood doesn't mention still work as a last resort

# How one item's mood fit is made up: its category, its colour, and its colour tone.
ITEM_WEIGHTS = {"category": 0.55, "colour": 0.30, "tone": 0.15}
# How an outfit's score is made up: main pieces' mood fit, their colour harmony, and the extras.
OUTFIT_WEIGHTS = {"main": 0.60, "harmony": 0.25, "extras": 0.15}
# Choosing an extra (shoes, jewellery...): its own mood fit vs. how well it matches the main colour.
EXTRA_PICK_WEIGHTS = {"score": 0.7, "harmony": 0.3}
# Optional extras are only added when their mood fit reaches this.
OPTIONAL_SLOT_MIN_SCORE = 0.5
# Main pieces below this mood fit are not called a look for the mood (e.g. t-shirt + jeans for Desi).
MIN_MAIN_FIT = 0.4
# Extra slots in the order they are filled, and whether every outfit should have one.
EXTRA_SLOTS = (("layer", False), ("shoes", True), ("jewellery", False), ("bag", False))


@dataclass
class ItemView:
    id: int
    category: str | None
    colour: str | None
    tone: str | None
    image_url: str = ""

    @property
    def slot(self) -> str | None:
        return slot_of(self.category)


@dataclass
class Outfit:
    items: dict[str, ItemView]  # slot -> item
    score: float
    breakdown: dict[str, float]
    reason: str


@dataclass
class _Scored:
    item: ItemView
    score: float
    parts: dict[str, float] = field(default_factory=dict)


# ---------------- scoring ----------------
def item_score(item: ItemView, mood: dict) -> _Scored:
    cat_fit = mood["categories"].get(item.category, UNLISTED_CATEGORY_FIT)
    if item.colour in mood["colours"]:
        colour_fit = 1.0
    elif item.colour in NEUTRALS:
        colour_fit = 0.5
    else:
        colour_fit = 0.2
    if mood["tone"] is None:
        tone_fit = 0.7
    elif item.tone == mood["tone"]:
        tone_fit = 1.0
    elif item.tone == "neutral":
        tone_fit = 0.6
    else:
        tone_fit = 0.3
    score = (ITEM_WEIGHTS["category"] * cat_fit + ITEM_WEIGHTS["colour"] * colour_fit
             + ITEM_WEIGHTS["tone"] * tone_fit)
    return _Scored(item, score, {"category": cat_fit, "colour": colour_fit, "tone": tone_fit})


def harmony(a: str | None, b: str | None) -> float:
    """How well two named colours go together (0-1)."""
    if a is None or b is None:
        return 0.6
    if a in NEUTRALS or b in NEUTRALS:
        return 1.0
    if a == b:
        return 0.8  # monochrome
    ha, hb = colour_hue(a), colour_hue(b)
    if ha is None or hb is None:
        return 0.6
    diff = abs(ha - hb) % 360
    diff = min(diff, 360 - diff)
    if diff <= 40:
        return 0.9  # analogous
    if 150 <= diff <= 210:
        return 0.8  # complementary
    return 0.5  # likely to clash


def describe_harmony(a: ItemView, b: ItemView) -> str:
    h = harmony(a.colour, b.colour)
    if a.colour in NEUTRALS or b.colour in NEUTRALS:
        neutral = a if a.colour in NEUTRALS else b
        return f"neutral {neutral.colour} balances the look"
    if a.colour == b.colour:
        return f"a monochrome {a.colour} look"
    if h >= 0.9:
        return f"{a.colour} and {b.colour} are neighbouring colours, so they blend smoothly"
    if h >= 0.8:
        return f"{a.colour} and {b.colour} are complementary colours that make each other stand out"
    return f"{a.colour} and {b.colour} are a bold pairing"


# ---------------- outfit building ----------------
def _best_for_slot(candidates: list[_Scored], main_colour: str | None, required: bool,
                   forced: ItemView | None = None) -> _Scored | None:
    if forced is not None:
        return next((c for c in candidates if c.item.id == forced.id), None)
    best, best_value = None, -1.0
    for c in candidates:
        value = EXTRA_PICK_WEIGHTS["score"] * c.score + EXTRA_PICK_WEIGHTS["harmony"] * harmony(c.item.colour, main_colour)
        if value > best_value:
            best, best_value = c, value
    if best is None:
        return None
    if not required and best.score < OPTIONAL_SLOT_MIN_SCORE:
        return None  # optional slots are only filled when the item really suits the mood
    return best


def recommend(items: list[ItemView], mood_key: str, anchor_id: int | None = None,
              limit: int = 3) -> list[Outfit]:
    """Build up to `limit` outfits for the mood, best first.

    anchor_id: an item the user has already chosen ("build around this piece").
    """
    mood = MOODS[mood_key]
    scored = [item_score(i, mood) for i in items if i.slot is not None]
    by_slot: dict[str, list[_Scored]] = {}
    for s in scored:
        by_slot.setdefault(s.item.slot, []).append(s)

    anchor = next((s.item for s in scored if s.item.id == anchor_id), None) if anchor_id else None

    # Main options: (top, bottom) pairs and one-pieces.
    mains: list[list[_Scored]] = [[t, b] for t, b in product(by_slot.get("top", []), by_slot.get("bottom", []))]
    mains += [[o] for o in by_slot.get("one_piece", [])]
    if anchor is not None and anchor.slot in ("top", "bottom", "one_piece"):
        mains = [m for m in mains if any(s.item.id == anchor.id for s in m)]

    outfits: list[Outfit] = []
    for main in mains:
        main_score = sum(s.score for s in main) / len(main)
        if main_score < MIN_MAIN_FIT:
            continue  # real pieces, but not a meaningful look for this mood
        main_harmony = harmony(main[0].item.colour, main[1].item.colour) if len(main) == 2 else 1.0
        main_colour = main[0].item.colour

        chosen: dict[str, ItemView] = {s.item.slot: s.item for s in main}
        extras: list[_Scored] = []
        for slot, required in EXTRA_SLOTS:
            forced = anchor if anchor is not None and anchor.slot == slot else None
            pick = _best_for_slot(by_slot.get(slot, []), main_colour, required, forced)
            if pick is not None:
                chosen[slot] = pick.item
                extras.append(pick)

        extras_score = sum(e.score for e in extras) / len(extras) if extras else 0.5
        total = (OUTFIT_WEIGHTS["main"] * main_score + OUTFIT_WEIGHTS["harmony"] * main_harmony
                 + OUTFIT_WEIGHTS["extras"] * extras_score)
        breakdown = {
            "mood_fit": round(main_score, 2),
            "colour_harmony": round(main_harmony, 2),
            "accessories": round(extras_score, 2),
        }
        outfits.append(Outfit(chosen, round(total, 3), breakdown, _reason(mood, main, extras)))

    outfits.sort(key=lambda o: o.score, reverse=True)
    return outfits[:limit]


def can_build_outfit(items: list[ItemView]) -> bool:
    """True when the pieces could make a complete outfit at all (top + bottom, or a one-piece)."""
    slots = {i.slot for i in items}
    return "one_piece" in slots or {"top", "bottom"} <= slots


def _reason(mood: dict, main: list[_Scored], extras: list[_Scored]) -> str:
    def name(s: _Scored) -> str:
        return f"{s.item.colour + ' ' if s.item.colour else ''}{s.item.category}"

    label = mood["label"]
    if len(main) == 2:
        sentence = f"{label} look: {name(main[0])} with {name(main[1])}."
    else:
        sentence = f"{label} look: {name(main[0])}."
    parts = [sentence]

    strong = [s.item.category for s in main if s.parts["category"] >= 0.9]
    if strong:
        parts.append(f"{' and '.join(c.capitalize() for c in strong)} {'is a' if len(strong) == 1 else 'are'} "
                     f"{label} staple{'' if len(strong) == 1 else 's'}.")
    mood_colours = [s.item.colour for s in main if s.parts["colour"] == 1.0]
    if mood_colours:
        parts.append(f"{', '.join(dict.fromkeys(mood_colours)).capitalize()} suits the {label} mood.")
    if len(main) == 2:
        parts.append(describe_harmony(main[0].item, main[1].item).capitalize() + ".")
    if extras:
        parts.append("Finished with " + ", ".join(name(e) for e in extras) + ".")
    return " ".join(parts)


MOOD_TAG_THRESHOLD = 0.6


def suited_moods(category: str | None, colour: str | None, tone: str | None) -> list[str]:
    """Moods this item fits well on its own (item score >= 0.6), best first. Stored as mood_tags."""
    if category is None:
        return []
    view = ItemView(0, category, colour, tone)
    scored = [(key, item_score(view, mood).score) for key, mood in MOODS.items()]
    return [key for key, score in sorted(scored, key=lambda s: -s[1]) if score >= MOOD_TAG_THRESHOLD]

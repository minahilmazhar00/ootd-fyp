"""Unit tests for colour detection and StyleSense rules (no AI model needed).

Run from the backend folder:  venv\\Scripts\\python.exe -m pytest -q
"""
import numpy as np

from app.colour import NAMED_COLOURS, dominant_colour, nearest_colour_name, tone_of
from app.stylesense import (EXTRA_PICK_WEIGHTS, ITEM_WEIGHTS, MIN_MAIN_FIT, MOODS, OUTFIT_WEIGHTS, ItemView,
                            can_build_outfit, harmony, recommend)


# ---------- colour ----------
def test_nearest_colour_names():
    assert nearest_colour_name((112, 22, 36)) == "maroon"
    assert nearest_colour_name((30, 40, 85)) == "navy"
    assert nearest_colour_name((250, 250, 250)) == "white"


def test_tones():
    assert tone_of("maroon") == "warm"
    assert tone_of("teal") == "cool"
    assert tone_of("beige") == "neutral"


def test_dominant_colour_ignores_plain_background():
    img = np.full((200, 200, 3), 240, dtype=np.uint8)  # light background
    img[40:160, 60:140] = (110, 20, 35)  # maroon garment in the middle
    name, tone, _ = dominant_colour(img)
    assert name == "maroon"
    assert tone == "warm"


def test_every_named_colour_maps_to_itself():
    for name, rgb in NAMED_COLOURS.items():
        assert nearest_colour_name(rgb) == name


def test_pale_shaded_pastels_are_not_called_grey():
    # Cluster centres measured on real photos (lit and shaded fabric averaged together).
    assert nearest_colour_name((214, 195, 211)) == "lilac"  # pale lilac t-shirt
    assert nearest_colour_name((137, 169, 154)) == "mint"  # mint dress in soft light
    assert nearest_colour_name((198, 193, 179)) == "off-white"  # cream sneakers
    assert tone_of("lilac") == "cool"


def test_true_greys_stay_grey():
    assert nearest_colour_name((128, 128, 128)) == "grey"
    assert nearest_colour_name((140, 135, 128)) == "grey"  # grey under warm light
    assert nearest_colour_name((190, 190, 196)) == "silver"
    assert nearest_colour_name((50, 50, 55)) == "charcoal"


def test_dominant_colour_of_shaded_pastel_garment():
    img = np.full((200, 200, 3), 236, dtype=np.uint8)  # light background
    img[40:160, 60:140] = (222, 204, 222)  # lit lilac fabric
    img[100:160, 60:140] = (200, 180, 198)  # the same fabric in shadow
    name, tone, _ = dominant_colour(img)
    assert name == "lilac"
    assert tone == "cool"


# ---------- harmony ----------
def test_harmony_rules():
    assert harmony("maroon", "white") == 1.0  # neutral pairs with anything
    assert harmony("blue", "blue") == 0.8  # monochrome
    assert harmony("red", "orange") == 0.9  # analogous
    assert harmony("blue", "orange") == 0.8  # complementary


# ---------- StyleSense ----------
WARDROBE = [
    ItemView(1, "kurta", "maroon", "warm"),
    ItemView(2, "shalwar", "off-white", "neutral"),
    ItemView(3, "jeans", "blue", "cool"),
    ItemView(4, "t-shirt", "white", "neutral"),
    ItemView(5, "khussa", "gold", "warm"),
    ItemView(6, "sneakers", "white", "neutral"),
    ItemView(7, "jhumka", "gold", "warm"),
    ItemView(8, "watch", "silver", "neutral"),
    ItemView(9, "dupatta", "mustard", "warm"),
]


def test_desi_mood_picks_desi_outfit():
    best = recommend(WARDROBE, "desi")[0]
    assert best.items["top"].category == "kurta"
    assert best.items["bottom"].category == "shalwar"
    assert best.items["shoes"].category == "khussa"
    assert best.items["jewellery"].category == "jhumka"
    assert best.items["layer"].category == "dupatta"
    assert "Desi" in best.reason


def test_modern_mood_picks_western_outfit():
    best = recommend(WARDROBE, "modern")[0]
    assert best.items["bottom"].category == "jeans"
    assert best.items["shoes"].category == "sneakers"


def test_scores_are_between_0_and_1_and_sorted():
    outfits = recommend(WARDROBE, "chic", limit=5)
    scores = [o.score for o in outfits]
    assert all(0 <= s <= 1 for s in scores)
    assert scores == sorted(scores, reverse=True)


def test_anchor_item_is_always_included():
    for outfit in recommend(WARDROBE, "desi", anchor_id=3):  # build around the jeans
        assert outfit.items["bottom"].id == 3


def test_empty_wardrobe_gives_no_outfit():
    assert recommend([ItemView(5, "khussa", "gold", "warm")], "desi") == []


# ---------------- StyleSense: wardrobe edge cases ----------------
TOPS = [ItemView(21, "t-shirt", "white", "neutral"), ItemView(22, "blouse", "pink", "warm")]
BOTTOMS = [ItemView(23, "jeans", "blue", "cool"), ItemView(24, "skirt", "beige", "neutral")]
DESI = [ItemView(31, "kurta", "maroon", "warm"), ItemView(32, "shalwar", "off-white", "neutral"),
        ItemView(33, "khussa", "gold", "warm"), ItemView(34, "jhumka", "gold", "warm")]
WESTERN_CASUAL = [ItemView(41, "t-shirt", "white", "neutral"), ItemView(42, "jeans", "blue", "cool"),
                  ItemView(43, "sneakers", "white", "neutral")]


def test_only_tops_or_only_bottoms_or_only_extras_give_no_outfit():
    for closet in (TOPS, BOTTOMS, [ItemView(51, "heels", "black", "neutral"), ItemView(52, "earrings", "gold", "warm")]):
        for mood in MOODS:
            assert recommend(closet, mood) == []
    assert not can_build_outfit([v for v in TOPS]) and can_build_outfit(TOPS + BOTTOMS)


def test_a_dress_alone_is_a_complete_outfit():
    outfits = recommend([ItemView(61, "dress", "black", "neutral")], "chic")
    assert len(outfits) == 1 and list(outfits[0].items) == ["one_piece"]


def test_every_outfit_is_one_top_and_one_bottom_or_one_piece():
    closet = TOPS + BOTTOMS + DESI + [ItemView(61, "dress", "black", "neutral"), ItemView(62, "heels", "black", "neutral")]
    for mood in MOODS:
        for o in recommend(closet, mood, limit=50):
            slots = list(o.items)
            assert len(slots) == len(set(slots))  # never two tops, two pairs of shoes...
            assert ("one_piece" in slots) != ({"top", "bottom"} <= set(slots))
            assert len({i.id for i in o.items.values()}) == len(slots)


def test_no_duplicate_outfits_and_only_given_items():
    closet = TOPS + BOTTOMS + DESI + WESTERN_CASUAL
    given = {i.id for i in closet}
    for mood in MOODS:
        outfits = recommend(closet, mood, limit=50)
        keys = [frozenset(i.id for i in o.items.values()) for o in outfits]
        assert len(keys) == len(set(keys))
        assert all(k <= given for k in keys)


def test_tops_bottoms_and_shoes_make_full_looks():
    outfits = recommend(TOPS + BOTTOMS + [ItemView(71, "sneakers", "white", "neutral")], "vintage")
    assert outfits and all({"top", "bottom", "shoes"} <= set(o.items) for o in outfits)
    assert outfits[0].items["bottom"].category == "skirt"  # skirt is a Vintage staple, jeans are not


def test_looks_that_do_not_suit_the_mood_are_not_offered():
    # T-shirt + jeans is a real outfit, but not a Desi or Vintage one.
    assert recommend(WESTERN_CASUAL, "desi") == []
    assert recommend(WESTERN_CASUAL, "vintage") == []
    assert recommend(WESTERN_CASUAL, "modern")  # ...it is a Modern one
    assert can_build_outfit(WESTERN_CASUAL)
    for mood in MOODS:
        assert all(o.breakdown["mood_fit"] >= MIN_MAIN_FIT for o in recommend(TOPS + BOTTOMS + DESI, mood, limit=50))


def test_jewellery_is_only_added_when_it_suits_the_mood():
    desi_best = recommend(DESI + WESTERN_CASUAL, "desi")[0]
    assert desi_best.items["jewellery"].category == "jhumka"
    for mood in ("chic", "vintage", "modern"):
        assert all("jewellery" not in o.items for o in recommend(DESI + WESTERN_CASUAL, mood, limit=50))


def test_mood_changes_the_best_outfit():
    closet = DESI + WESTERN_CASUAL + [ItemView(81, "blouse", "beige", "neutral"), ItemView(82, "skirt", "brown", "warm")]
    best = {m: {i.category for i in recommend(closet, m)[0].items.values()} for m in ("desi", "chic", "vintage")}
    assert {"kurta", "shalwar"} <= best["desi"]
    assert "kurta" not in best["chic"] and "kurta" not in best["vintage"]
    assert {"blouse", "skirt"} <= best["vintage"]


def test_colour_harmony_changes_the_ranking():
    clash = [ItemView(91, "blouse", "red", "warm"), ItemView(92, "skirt", "green", "cool")]  # complementary
    calm = [ItemView(93, "blouse", "red", "warm"), ItemView(94, "skirt", "beige", "neutral")]  # neutral partner
    a, b = recommend(clash, "vintage")[0], recommend(calm, "vintage")[0]
    assert b.breakdown["colour_harmony"] > a.breakdown["colour_harmony"]


def test_weights_add_up_to_one():
    assert abs(sum(ITEM_WEIGHTS.values()) - 1) < 1e-9
    assert abs(sum(OUTFIT_WEIGHTS.values()) - 1) < 1e-9
    assert abs(sum(EXTRA_PICK_WEIGHTS.values()) - 1) < 1e-9

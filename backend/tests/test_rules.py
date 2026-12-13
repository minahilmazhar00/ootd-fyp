"""Unit tests for colour detection and StyleSense rules (no AI model needed).

Run from the backend folder:  venv\\Scripts\\python.exe -m pytest -q
"""
import numpy as np

from app.colour import NAMED_COLOURS, dominant_colour, nearest_colour_name, tone_of
from app.stylesense import ItemView, harmony, recommend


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

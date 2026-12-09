"""Unit tests for colour detection and StyleSense rules (no AI model needed).

Run from the backend folder:  venv\\Scripts\\python.exe -m pytest -q
"""
import numpy as np

from app.colour import dominant_colour, nearest_colour_name, tone_of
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

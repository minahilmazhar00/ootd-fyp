"""Dominant colour detection with OpenCV k-means.

Steps:
1. Shrink the image (speed).
2. Estimate the background from the border pixels and drop pixels close to it
   (photos are taken on a plain background such as a bed sheet or floor).
3. Run k-means (k=4) on the remaining pixels; the biggest cluster is the dominant colour.
4. Map that RGB value to the nearest named colour and to a warm / cool / neutral tone.
"""
import colorsys

import cv2
import numpy as np

# Named colours used across the app (RGB). Includes shades common in Desi clothing.
NAMED_COLOURS: dict[str, tuple[int, int, int]] = {
    "black": (20, 20, 20),
    "charcoal": (55, 55, 60),
    "white": (245, 245, 245),
    "off-white": (235, 228, 210),
    "grey": (128, 128, 128),
    "beige": (215, 195, 160),
    "brown": (110, 70, 40),
    "maroon": (110, 20, 35),
    "red": (200, 30, 40),
    "pink": (240, 150, 180),
    "peach": (250, 190, 150),
    "orange": (240, 130, 40),
    "mustard": (205, 160, 40),
    "yellow": (245, 220, 60),
    "gold": (200, 165, 80),
    "olive": (110, 115, 45),
    "lime": (160, 200, 70),  # parrot / light green, common in Desi wear
    "green": (40, 140, 60),
    "mint": (170, 225, 195),
    "teal": (20, 120, 120),
    "sky blue": (135, 195, 235),
    "blue": (40, 80, 180),
    "denim": (70, 95, 130),
    "navy": (25, 35, 80),
    "purple": (110, 50, 140),
    "lavender": (190, 170, 225),
    "silver": (190, 190, 195),
}

NEUTRALS = {"black", "charcoal", "white", "off-white", "grey", "beige", "silver", "navy", "denim"}
WARM = {"brown", "maroon", "red", "pink", "peach", "orange", "mustard", "yellow", "gold", "olive", "lime"}
COOL = {"green", "mint", "teal", "sky blue", "blue", "purple", "lavender"}


def tone_of(colour_name: str | None) -> str | None:
    if colour_name is None:
        return None
    if colour_name in NEUTRALS:
        return "neutral"
    if colour_name in WARM:
        return "warm"
    if colour_name in COOL:
        return "cool"
    return None


def nearest_colour_name(rgb: tuple[int, int, int]) -> str:
    """Nearest named colour, measured in Lab space (closer to human perception than RGB)."""
    sample = np.uint8([[rgb]])
    sample_lab = cv2.cvtColor(sample, cv2.COLOR_RGB2LAB)[0, 0].astype(float)
    best_name, best_dist = "grey", float("inf")
    for name, value in NAMED_COLOURS.items():
        lab = cv2.cvtColor(np.uint8([[value]]), cv2.COLOR_RGB2LAB)[0, 0].astype(float)
        dist = float(np.linalg.norm(sample_lab - lab))
        if dist < best_dist:
            best_name, best_dist = name, dist
    return best_name


def _foreground_pixels(rgb_image: np.ndarray) -> tuple[np.ndarray, np.ndarray]:
    """Pixels that differ from the background colour estimated from the image border."""
    h, w, _ = rgb_image.shape
    b = max(2, min(h, w) // 20)
    border = np.concatenate([
        rgb_image[:b].reshape(-1, 3), rgb_image[-b:].reshape(-1, 3),
        rgb_image[:, :b].reshape(-1, 3), rgb_image[:, -b:].reshape(-1, 3),
    ]).astype(float)
    background = np.median(border, axis=0)

    # Focus on the centre, where the garment usually is (drops edges, other clothes, feet).
    centre = rgb_image[int(h * 0.15):int(h * 0.85), int(w * 0.2):int(w * 0.8)]
    pixels = centre.reshape(-1, 3).astype(float)
    distance = np.linalg.norm(pixels - background, axis=1)
    foreground = pixels[distance > 40]
    # If almost everything looks like background (e.g. a close-up), use the whole centre.
    if len(foreground) < 0.05 * len(pixels):
        return pixels.astype(np.float32), background

    # Remove skin (arms, face, hands of a person wearing the clothes), unless most of the
    # foreground is skin-coloured, which means the garment itself is beige / peach / brown.
    ycrcb = cv2.cvtColor(foreground.astype(np.uint8).reshape(-1, 1, 3), cv2.COLOR_RGB2YCrCb).reshape(-1, 3)
    skin = (ycrcb[:, 1] >= 135) & (ycrcb[:, 1] <= 170) & (ycrcb[:, 2] >= 85) & (ycrcb[:, 2] <= 125) & (ycrcb[:, 0] > 60)
    if skin.mean() < 0.5:
        foreground = foreground[~skin]
    return foreground.astype(np.float32), background


def dominant_colour(rgb_image: np.ndarray) -> tuple[str, str, tuple[int, int, int]]:
    """Return (colour name, tone, rgb) for an RGB uint8 image array."""
    h, w, _ = rgb_image.shape
    scale = 200 / max(h, w)
    if scale < 1:
        rgb_image = cv2.resize(rgb_image, (int(w * scale), int(h * scale)), interpolation=cv2.INTER_AREA)
    pixels, background = _foreground_pixels(rgb_image)
    k = min(4, len(pixels))
    criteria = (cv2.TERM_CRITERIA_EPS + cv2.TERM_CRITERIA_MAX_ITER, 20, 1.0)
    cv2.setRNGSeed(42)
    _, labels, centers = cv2.kmeans(pixels, k, None, criteria, 3, cv2.KMEANS_PP_CENTERS)
    counts = np.bincount(labels.flatten(), minlength=k)
    # Pick the cluster that is both large and clearly different from the background, so soft
    # shadows next to the background don't win over the garment itself.
    contrast = np.linalg.norm(centers - background, axis=1)
    weight = counts * np.clip(contrast, 20, 120)
    rgb = tuple(int(c) for c in centers[int(np.argmax(weight))])
    name = nearest_colour_name(rgb)
    return name, tone_of(name), rgb


def colour_hue(colour_name: str) -> float | None:
    """Hue in degrees (0-360) of a named colour, or None for neutrals."""
    if colour_name in NEUTRALS or colour_name not in NAMED_COLOURS:
        return None
    r, g, b = (v / 255 for v in NAMED_COLOURS[colour_name])
    return colorsys.rgb_to_hsv(r, g, b)[0] * 360

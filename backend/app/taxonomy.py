"""OOTD clothing taxonomy: Western + South Asian (Desi) categories.

Each category belongs to an outfit *slot*. StyleSense fills slots to build a full look:
    top + bottom   or   one_piece      (the main outfit)
    layer          (dupatta, jacket, shawl)
    shoes
    jewellery
    bag
The prompts are the text descriptions FashionCLIP compares each photo against.
"""

CATEGORIES: dict[str, dict] = {
    # --- Tops ---
    "t-shirt":   {"slot": "top", "prompts": ["a t-shirt", "a casual tee"]},
    "shirt":     {"slot": "top", "prompts": ["a button-up shirt", "a collared shirt"]},
    "blouse":    {"slot": "top", "prompts": ["a women's blouse", "a feminine top"]},
    "sweater":   {"slot": "top", "prompts": ["a knitted sweater", "a jumper"]},
    "kurta":     {"slot": "top", "prompts": ["a kurta, long South Asian tunic", "an embroidered kurti"]},
    "kameez":    {"slot": "top", "prompts": ["a Pakistani kameez, long shirt with side slits", "a printed lawn kameez"]},
    # --- Bottoms ---
    "jeans":     {"slot": "bottom", "prompts": ["blue jeans", "denim jeans"]},
    "trousers":  {"slot": "bottom", "prompts": ["formal trousers", "straight pants"]},
    "skirt":     {"slot": "bottom", "prompts": ["a skirt"]},
    "shorts":    {"slot": "bottom", "prompts": ["shorts"]},
    "shalwar":   {"slot": "bottom", "prompts": ["a shalwar, loose baggy South Asian trousers", "a white shalwar"]},
    "sharara":   {"slot": "bottom", "prompts": ["a sharara, wide flared South Asian pants", "a gharara"]},
    "lehenga":   {"slot": "bottom", "prompts": ["a lehenga, long embroidered South Asian bridal skirt"]},
    # --- One-piece ---
    "dress":     {"slot": "one_piece", "prompts": ["a dress", "a western dress"]},
    "jumpsuit":  {"slot": "one_piece", "prompts": ["a jumpsuit"]},
    # --- Layers ---
    "jacket":    {"slot": "layer", "prompts": ["a jacket", "a blazer", "a coat"]},
    "dupatta":   {"slot": "layer", "prompts": ["a dupatta, long South Asian scarf or stole", "a chiffon dupatta"]},
    "shawl":     {"slot": "layer", "prompts": ["a woollen shawl", "a pashmina shawl"]},
    # --- Shoes ---
    "sneakers":  {"slot": "shoes", "prompts": ["sneakers", "trainers, sports shoes"]},
    "heels":     {"slot": "shoes", "prompts": ["high heels", "heeled sandals"]},
    "sandals":   {"slot": "shoes", "prompts": ["flat sandals", "slippers"]},
    "boots":     {"slot": "shoes", "prompts": ["boots", "ankle boots"]},
    "khussa":    {"slot": "shoes", "prompts": ["a khussa, embroidered South Asian flat shoes", "mojari juttis"]},
    # --- Jewellery ---
    "jhumka":    {"slot": "jewellery", "prompts": ["jhumka earrings, bell-shaped South Asian earrings"]},
    "earrings":  {"slot": "jewellery", "prompts": ["earrings", "stud earrings", "hoop earrings"]},
    "necklace":  {"slot": "jewellery", "prompts": ["a necklace", "a pendant necklace"]},
    "bangles":   {"slot": "jewellery", "prompts": ["bangles", "glass or gold bangles", "a bracelet"]},
    "ring":      {"slot": "jewellery", "prompts": ["a ring"]},
    "watch":     {"slot": "jewellery", "prompts": ["a wrist watch"]},
    # --- Bags ---
    "handbag":   {"slot": "bag", "prompts": ["a handbag", "a purse", "a clutch bag"]},
}

DESI_CATEGORIES = {"kurta", "kameez", "shalwar", "sharara", "lehenga", "dupatta", "shawl", "khussa", "jhumka", "bangles"}

SLOTS = ["top", "bottom", "one_piece", "layer", "shoes", "jewellery", "bag"]


def slot_of(category: str | None) -> str | None:
    if category is None:
        return None
    info = CATEGORIES.get(category)
    return info["slot"] if info else None


# Materials the tagger can detect. Each material lists the slots it makes sense for, so a ring is
# never called "denim" and a kurta is never called "metal".
_GARMENT = {"top", "bottom", "one_piece", "layer"}
MATERIALS: dict[str, dict] = {
    "cotton":    {"slots": _GARMENT, "prompts": ["a garment made of plain cotton fabric"]},
    "lawn":      {"slots": _GARMENT, "prompts": ["a garment made of light printed lawn fabric"]},
    "chiffon":   {"slots": _GARMENT, "prompts": ["a garment made of sheer chiffon fabric"]},
    "silk":      {"slots": _GARMENT, "prompts": ["a garment made of shiny silk or satin fabric"]},
    "denim":     {"slots": _GARMENT, "prompts": ["a garment made of denim fabric"]},
    "wool":      {"slots": _GARMENT, "prompts": ["a garment made of knitted wool"]},
    "linen":     {"slots": _GARMENT, "prompts": ["a garment made of linen fabric"]},
    "velvet":    {"slots": _GARMENT, "prompts": ["a garment made of velvet fabric"]},
    "khaddar":   {"slots": _GARMENT, "prompts": ["a garment made of thick handwoven khaddar fabric"]},
    "polyester": {"slots": _GARMENT, "prompts": ["a garment made of synthetic polyester fabric"]},
    "leather":   {"slots": {"layer", "shoes", "bag"}, "prompts": ["an item made of leather"]},
    "canvas":    {"slots": {"shoes", "bag"}, "prompts": ["an item made of canvas fabric"]},
    "rubber":    {"slots": {"shoes"}, "prompts": ["shoes made of rubber or plastic"]},
    "embroidered fabric": {"slots": {"shoes", "bag"}, "prompts": ["an item made of embroidered fabric"]},
    "metal":     {"slots": {"jewellery"}, "prompts": ["jewellery made of metal"]},
    "glass":     {"slots": {"jewellery"}, "prompts": ["jewellery made of glass"]},
    "beads":     {"slots": {"jewellery"}, "prompts": ["jewellery made of beads or pearls"]},
    "stone":     {"slots": {"jewellery"}, "prompts": ["jewellery with gemstones"]},
}


def materials_for(slot: str | None) -> list[str]:
    return [name for name, info in MATERIALS.items() if slot in info["slots"]]

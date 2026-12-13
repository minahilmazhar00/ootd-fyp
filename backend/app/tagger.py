"""Automatic tagging of clothing photos.

Category: zero-shot classification with Marqo-FashionSigLIP, a CLIP-style model fine-tuned on
fashion images (https://huggingface.co/Marqo/marqo-fashionSigLIP). Each category is described by
one or more text prompts (see taxonomy.py). The photo and the prompts are embedded in the same
vector space and the category whose prompts are most similar to the photo wins. No training needed.

Material: the same model, zero-shot, choosing only among materials that fit the item's slot
(e.g. metal/glass/beads for jewellery, cotton/lawn/chiffon/... for clothes).

Colour: OpenCV k-means (see colour.py).

The model (~813 MB) must first be downloaded into backend/models/ with:
    venv\\Scripts\\python.exe -m scripts.download_model
It loads in a background thread when the server starts, so the API is usable immediately.
Until it is available, uploads are still saved (with colour, without category).
"""
import io
import logging
import threading
import time
from dataclasses import dataclass
from pathlib import Path

import numpy as np
from PIL import Image, ImageOps

from .colour import dominant_colour
from .taxonomy import CATEGORIES, MATERIALS, materials_for, slot_of

log = logging.getLogger("ootd.tagger")

MODEL_DIR = Path(__file__).resolve().parent.parent / "models" / "marqo-fashionSigLIP"
WEIGHTS_FILE = MODEL_DIR / "open_clip_pytorch_model.bin"
MODEL_NAME = f"local-dir:{MODEL_DIR}"
RETRY_AFTER_SECONDS = 60


@dataclass
class Tags:
    category: str | None
    confidence: float | None  # 0-1, how sure the model is about the category
    colour: str | None
    tone: str | None
    top3: list[tuple[str, float]]  # best three categories with probabilities
    material: str | None = None


class Tagger:
    def __init__(self) -> None:
        self._lock = threading.Lock()
        self._ready = threading.Event()
        self._model = None
        self._preprocess = None
        self._category_names: list[str] = []
        self._text_features = None
        self._material_names: list[str] = []
        self._material_features = None
        self._loading = False
        self._failed_at = 0.0
        self.error: str | None = None

    # ---------- model loading ----------
    def start_loading(self) -> None:
        with self._lock:
            if self._loading or self.ready:
                return
            self._loading = True
            self._ready.clear()
            self.error = None
        threading.Thread(target=self._load, name="tagger-load", daemon=True).start()

    def retry_if_failed(self) -> None:
        """Start loading again if the last attempt failed (e.g. the internet was down)."""
        if self.error is not None and time.monotonic() - self._failed_at > RETRY_AFTER_SECONDS:
            self.start_loading()

    def _load(self) -> None:
        try:
            import open_clip
            import torch

            # Check the weights exist first: if they are missing, open_clip silently builds a
            # model with RANDOM weights, which would tag nonsense.
            if not WEIGHTS_FILE.exists():
                raise FileNotFoundError(
                    f"Model not downloaded yet. Run: venv\\Scripts\\python.exe -m scripts.download_model "
                    f"(expected {WEIGHTS_FILE})"
                )
            log.info("Loading Marqo-FashionSigLIP from %s ...", MODEL_DIR)
            # local-dir loads open_clip_pytorch_model.bin from MODEL_DIR automatically.
            model, _, preprocess = open_clip.create_model_and_transforms(MODEL_NAME)
            tokenizer = open_clip.get_tokenizer(MODEL_NAME)
            model.eval()

            def encode(groups: dict[str, dict]):
                """One averaged, normalised text vector per name (from its prompts)."""
                names, vectors = [], []
                with torch.no_grad():
                    for name, info in groups.items():
                        emb = model.encode_text(tokenizer(info["prompts"]), normalize=True)
                        mean = emb.mean(dim=0)
                        vectors.append(mean / mean.norm())
                        names.append(name)
                return names, torch.stack(vectors)

            names, features = encode(CATEGORIES)
            material_names, material_features = encode(MATERIALS)
            self._model = model
            self._preprocess = preprocess
            self._category_names = names
            self._text_features = features
            self._material_names = material_names
            self._material_features = material_features
            log.info("Tagger ready (%d categories, %d materials).", len(names), len(material_names))
        except Exception as exc:  # keep the API working even if the model cannot load
            self.error = f"{type(exc).__name__}: {exc}"
            self._failed_at = time.monotonic()
            log.exception("Tagger failed to load; uploads will be saved without a category. "
                          "Will retry on a later upload.")
        finally:
            self._loading = False
            self._ready.set()

    @property
    def ready(self) -> bool:
        return self._ready.is_set() and self._model is not None

    def wait_until_loaded(self, timeout: float | None = None) -> bool:
        self._ready.wait(timeout)
        return self.ready

    # ---------- tagging ----------
    def _embed(self, image: Image.Image):
        import torch

        with self._lock, torch.no_grad():
            return self._model.encode_image(self._preprocess(image).unsqueeze(0), normalize=True)

    @staticmethod
    def _rank(img_features, names, text_features) -> list[tuple[str, float]]:
        probs = (100.0 * img_features @ text_features.T).softmax(dim=-1)[0].tolist()
        return sorted(zip(names, probs), key=lambda p: p[1], reverse=True)

    def classify(self, image: Image.Image) -> list[tuple[str, float]]:
        """All categories sorted by probability (needs the model)."""
        return self._rank(self._embed(image), self._category_names, self._text_features)

    def material_of(self, img_features, category: str | None) -> str | None:
        """Most likely material among those that fit the category's slot."""
        allowed = set(materials_for(slot_of(category)))
        if not allowed:
            return None
        idx = [i for i, n in enumerate(self._material_names) if n in allowed]
        ranked = self._rank(img_features, [self._material_names[i] for i in idx], self._material_features[idx])
        return ranked[0][0]

    def tag(self, image_bytes: bytes, wait_seconds: float = 120) -> Tags:
        image = Image.open(io.BytesIO(image_bytes))
        image = ImageOps.exif_transpose(image).convert("RGB")  # fix phone photo rotation

        colour, tone, _ = dominant_colour(np.array(image))

        category, confidence, top3, material = None, None, [], None
        self.retry_if_failed()
        if self.wait_until_loaded(wait_seconds):
            features = self._embed(image)
            ranked = self._rank(features, self._category_names, self._text_features)
            category, confidence = ranked[0]
            top3 = [(n, round(p, 3)) for n, p in ranked[:3]]
            material = self.material_of(features, category)
        return Tags(category, round(confidence, 3) if confidence else None, colour, tone, top3, material)


tagger = Tagger()

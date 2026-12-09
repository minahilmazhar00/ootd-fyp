"""OOTD backend: Digital Vault API + AI tagging + StyleSense v0.

Run from the backend folder:  .\\run.bat
Then open http://localhost:8000/docs
"""
import io
import logging
import uuid
from contextlib import asynccontextmanager
from datetime import datetime
from pathlib import Path

from fastapi import Depends, FastAPI, File, HTTPException, Query, UploadFile
from fastapi.concurrency import run_in_threadpool
from fastapi.staticfiles import StaticFiles
from PIL import Image, UnidentifiedImageError
from pydantic import BaseModel
from sqlalchemy import select, text
from sqlalchemy.orm import Session

from . import stylesense
from .colour import NAMED_COLOURS, tone_of
from .database import Base, engine, ensure_database, get_db
from .models import Item
from .tagger import tagger
from .taxonomy import CATEGORIES, DESI_CATEGORIES

logging.basicConfig(level=logging.INFO)

UPLOAD_DIR = Path(__file__).resolve().parent.parent / "uploads"
UPLOAD_DIR.mkdir(exist_ok=True)
MAX_UPLOAD_BYTES = 15 * 1024 * 1024
IMAGE_EXTENSIONS = {"JPEG": ".jpg", "PNG": ".png", "WEBP": ".webp"}


def _add_new_columns() -> None:
    """create_all() does not add columns to an existing table, so add new ones here."""
    if engine.dialect.name == "postgresql":
        with engine.begin() as conn:
            conn.execute(text("ALTER TABLE items ADD COLUMN IF NOT EXISTS confidence DOUBLE PRECISION"))


@asynccontextmanager
async def lifespan(app: FastAPI):
    ensure_database()
    Base.metadata.create_all(engine)
    _add_new_columns()
    tagger.start_loading()
    yield


app = FastAPI(title="OOTD API", lifespan=lifespan)
app.mount("/uploads", StaticFiles(directory=UPLOAD_DIR), name="uploads")


# ---------------- schemas ----------------
class ItemOut(BaseModel):
    id: int
    image_url: str
    category: str | None
    slot: str | None
    confidence: float | None
    colour: str | None
    tone: str | None
    material: str | None
    mood_tags: list[str]
    created_at: datetime


class ItemUpdate(BaseModel):
    """Fields the user may correct by hand (all optional)."""

    category: str | None = None
    colour: str | None = None
    tone: str | None = None
    material: str | None = None
    mood_tags: list[str] | None = None


class OutfitOut(BaseModel):
    score: float
    breakdown: dict[str, float]
    reason: str
    items: dict[str, ItemOut]  # slot -> item


class OutfitResponse(BaseModel):
    mood: str
    mood_label: str
    outfits: list[OutfitOut]
    message: str | None = None


def to_out(item: Item) -> ItemOut:
    return ItemOut(
        id=item.id,
        image_url=f"/uploads/{item.image_path}",
        category=item.category,
        slot=stylesense.slot_of(item.category),
        confidence=item.confidence,
        colour=item.colour,
        tone=item.tone,
        material=item.material,
        mood_tags=item.mood_tags or [],
        created_at=item.created_at,
    )


def get_item_or_404(db: Session, item_id: int) -> Item:
    item = db.get(Item, item_id)
    if item is None:
        raise HTTPException(status_code=404, detail="Item not found")
    return item


# ---------------- general ----------------
@app.get("/")
def home():
    return {"message": "OOTD running"}


@app.get("/status")
def status():
    """Whether the AI tagging model has finished loading."""
    return {"tagger_ready": tagger.ready, "tagger_error": tagger.error}


@app.get("/categories")
def categories():
    """Category list for the app's tag editor."""
    return [
        {"name": name, "slot": info["slot"], "desi": name in DESI_CATEGORIES}
        for name, info in CATEGORIES.items()
    ]


@app.get("/colours")
def colours():
    return [{"name": name, "rgb": rgb, "tone": tone_of(name)} for name, rgb in NAMED_COLOURS.items()]


@app.get("/moods")
def moods():
    return [{"key": key, "label": mood["label"]} for key, mood in stylesense.MOODS.items()]


# ---------------- Digital Vault ----------------
@app.post("/items", response_model=ItemOut, status_code=201)
async def add_item(file: UploadFile = File(...), db: Session = Depends(get_db)):
    """Upload a clothing photo; it is tagged automatically and saved in the Digital Vault."""
    data = await file.read()
    if len(data) > MAX_UPLOAD_BYTES:
        raise HTTPException(status_code=413, detail="Image is larger than 15 MB")
    try:
        with Image.open(io.BytesIO(data)) as img:
            image_format = img.format
            img.verify()
    except (UnidentifiedImageError, OSError):
        raise HTTPException(status_code=400, detail="File is not a valid image")
    extension = IMAGE_EXTENSIONS.get(image_format)
    if extension is None:
        raise HTTPException(status_code=400, detail="Use a JPG, PNG or WEBP image")

    file_name = f"{uuid.uuid4().hex}{extension}"
    (UPLOAD_DIR / file_name).write_bytes(data)

    tags = await run_in_threadpool(tagger.tag, data)  # AI runs off the event loop
    item = Item(
        image_path=file_name,
        category=tags.category,
        confidence=tags.confidence,
        colour=tags.colour,
        tone=tags.tone,
        mood_tags=[],
    )
    db.add(item)
    db.commit()
    db.refresh(item)
    return to_out(item)


@app.get("/items", response_model=list[ItemOut])
def list_items(category: str | None = None, db: Session = Depends(get_db)):
    """List all items, newest first. Optional ?category=kurta filter."""
    query = select(Item).order_by(Item.created_at.desc())
    if category:
        query = query.where(Item.category == category)
    return [to_out(item) for item in db.scalars(query)]


@app.get("/items/{item_id}", response_model=ItemOut)
def get_item(item_id: int, db: Session = Depends(get_db)):
    return to_out(get_item_or_404(db, item_id))


@app.patch("/items/{item_id}", response_model=ItemOut)
def update_item(item_id: int, changes: ItemUpdate, db: Session = Depends(get_db)):
    """Let the user correct tags the AI got wrong."""
    item = get_item_or_404(db, item_id)
    updates = changes.model_dump(exclude_unset=True)
    if "category" in updates and updates["category"] not in CATEGORIES:
        raise HTTPException(status_code=400, detail="Unknown category")
    if "colour" in updates and updates["colour"] not in NAMED_COLOURS:
        raise HTTPException(status_code=400, detail="Unknown colour")
    for field, value in updates.items():
        setattr(item, field, value)
    if "category" in updates:
        item.confidence = 1.0  # confirmed by the user
    if "colour" in updates and "tone" not in updates:
        item.tone = tone_of(item.colour)
    db.commit()
    db.refresh(item)
    return to_out(item)


@app.delete("/items/{item_id}", status_code=204)
def delete_item(item_id: int, db: Session = Depends(get_db)):
    item = get_item_or_404(db, item_id)
    (UPLOAD_DIR / item.image_path).unlink(missing_ok=True)
    db.delete(item)
    db.commit()


# ---------------- StyleSense v0 ----------------
@app.get("/outfit", response_model=OutfitResponse)
def outfit(
    mood: str = Query(..., description="Mood key, see GET /moods"),
    anchor_id: int | None = Query(None, description="Build the outfit around this item"),
    limit: int = Query(3, ge=1, le=10),
    db: Session = Depends(get_db),
):
    """Recommend complete outfits from the user's own wardrobe for a mood."""
    if mood not in stylesense.MOODS:
        raise HTTPException(status_code=400, detail="Unknown mood")
    db_items = {i.id: i for i in db.scalars(select(Item))}
    if anchor_id is not None and anchor_id not in db_items:
        raise HTTPException(status_code=404, detail="Anchor item not found")

    views = [
        stylesense.ItemView(i.id, i.category, i.colour, i.tone) for i in db_items.values()
    ]
    results = stylesense.recommend(views, mood, anchor_id=anchor_id, limit=limit)

    message = None
    if not results:
        message = "Add at least one top and one bottom, or a dress, to get an outfit."
    return OutfitResponse(
        mood=mood,
        mood_label=stylesense.MOODS[mood]["label"],
        outfits=[
            OutfitOut(
                score=o.score,
                breakdown=o.breakdown,
                reason=o.reason,
                items={slot: to_out(db_items[v.id]) for slot, v in o.items.items()},
            )
            for o in results
        ],
        message=message,
    )

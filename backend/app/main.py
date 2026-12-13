"""OOTD backend: Digital Vault API + AI tagging + StyleSense v0.

Run from the backend folder:  .\\run.bat
Then open http://localhost:8000/docs
"""
import io
import logging
import os
import re
import uuid
from collections import Counter
from contextlib import asynccontextmanager
from datetime import date, datetime, timedelta, timezone
from pathlib import Path

from fastapi import Depends, FastAPI, File, HTTPException, Query, Request, UploadFile
from fastapi.concurrency import run_in_threadpool
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse, JSONResponse
from PIL import Image, UnidentifiedImageError
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import func, select, text
from sqlalchemy.orm import Session

from . import security, stylesense
from .auth import router as auth_router
from .colour import NAMED_COLOURS, tone_of
from .database import Base, engine, ensure_database, get_db
from .models import Item, OutfitFeedback, PlannedOutfit, Recommendation, SavedOutfit, User, WearEvent
from .security import current_user
from .tagger import tagger
from .taxonomy import CATEGORIES, DESI_CATEGORIES, MATERIALS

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
            conn.execute(text("ALTER TABLE items ADD COLUMN IF NOT EXISTS alternatives JSONB"))
            conn.execute(text("ALTER TABLE items ADD COLUMN IF NOT EXISTS name VARCHAR(80)"))
            conn.execute(text("ALTER TABLE saved_outfits ADD COLUMN IF NOT EXISTS name VARCHAR(80)"))
            for table in ("items", "saved_outfits"):
                # Rows from before accounts existed keep user_id NULL and are visible to nobody.
                conn.execute(text(f"ALTER TABLE {table} ADD COLUMN IF NOT EXISTS "
                                  f"user_id INTEGER REFERENCES users(id) ON DELETE CASCADE"))
                conn.execute(text(f"CREATE INDEX IF NOT EXISTS ix_{table}_user_id ON {table} (user_id)"))


@asynccontextmanager
async def lifespan(app: FastAPI):
    ensure_database()
    Base.metadata.create_all(engine)
    _add_new_columns()
    tagger.start_loading()
    yield


app = FastAPI(title="OOTD API", lifespan=lifespan)

# Browsers (the web build of the app) may call the API only from these origins.
_origins = [o.strip() for o in os.getenv(
    "CORS_ORIGINS", "http://localhost:8090,http://127.0.0.1:8090").split(",") if o.strip()]
app.add_middleware(
    CORSMiddleware,
    allow_origins=_origins,
    # Local development builds (e.g. `flutter run -d chrome`) use a random localhost port.
    allow_origin_regex=os.getenv("CORS_ORIGIN_REGEX", r"http://(localhost|127\.0\.0\.1):\d+"),
    allow_methods=["GET", "POST", "PATCH", "PUT", "DELETE"],
    allow_headers=["Authorization", "Content-Type"],
)
app.include_router(auth_router)


@app.exception_handler(Exception)
async def unexpected_error(request: Request, exc: Exception):
    """Never leak stack traces or internals to clients; details go to the server log only."""
    logging.getLogger("ootd").exception("Unhandled error on %s %s", request.method, request.url.path)
    return JSONResponse(status_code=500, content={"detail": "Something went wrong on our side. Please try again."})


# ---------------- schemas ----------------
def _clean_label(value: str | None) -> str | None:
    """Optional names for items and looks: trimmed, single-spaced, max 80, no markup."""
    if value is None:
        return None
    value = " ".join(value.split())
    if len(value) > 80:
        raise ValueError("Name must be at most 80 characters")
    if re.search(r"[<>{}\\]", value):
        raise ValueError("Name contains characters that aren't allowed")
    return value or None


class ItemOut(BaseModel):
    id: int
    name: str | None
    image_url: str
    category: str | None
    slot: str | None
    confidence: float | None
    colour: str | None
    tone: str | None
    material: str | None
    mood_tags: list[str]
    alternatives: list[dict] = []  # the AI's top-3 guesses, so the app can offer quick fixes
    last_worn: date | None = None
    created_at: datetime


class ItemUpdate(BaseModel):
    """Fields the user may correct by hand (all optional)."""

    name: str | None = None
    category: str | None = None
    colour: str | None = None
    tone: str | None = None
    material: str | None = None
    mood_tags: list[str] | None = None

    _name = field_validator("name")(classmethod(lambda cls, v: _clean_label(v)))


class OutfitOut(BaseModel):
    recommendation_id: int  # send likes / passes to POST /recommendations/{id}/feedback
    score: float
    breakdown: dict[str, float]
    reason: str
    items: dict[str, ItemOut]  # slot -> item


class SaveOutfitIn(BaseModel):
    name: str | None = None
    mood: str = Field(max_length=30)
    item_ids: list[int] = Field(max_length=12)
    score: float | None = Field(None, ge=0, le=1)
    reason: str | None = Field(None, max_length=1000)

    _name = field_validator("name")(classmethod(lambda cls, v: _clean_label(v)))


class RenameIn(BaseModel):
    name: str

    _name = field_validator("name")(classmethod(lambda cls, v: _clean_label(v)))


class WearIn(BaseModel):
    item_ids: list[int] = Field(min_length=1, max_length=20)
    day: date | None = None  # defaults to today


class PlanIn(BaseModel):
    saved_outfit_id: int


class SavedOutfitOut(BaseModel):
    id: int
    name: str | None
    mood: str
    mood_label: str
    score: float | None
    reason: str | None
    items: list[ItemOut]  # items deleted from the wardrobe since saving are left out
    created_at: datetime


class PlanOut(BaseModel):
    day: date
    outfit: SavedOutfitOut


class FeedbackIn(BaseModel):
    liked: bool


class FeedbackOut(BaseModel):
    recommendation_id: int
    liked: bool
    created_at: datetime
    updated_at: datetime


class RecommendationOut(BaseModel):
    id: int
    mood: str
    mood_label: str
    anchor_item_id: int | None
    rank: int
    score: float
    reason: str
    items: dict[str, ItemOut]  # items deleted from the wardrobe since are left out
    liked: bool | None  # None = no feedback given
    created_at: datetime


class OutfitResponse(BaseModel):
    mood: str
    mood_label: str
    outfits: list[OutfitOut]
    message: str | None = None


def to_out(item: Item, last_worn: date | None = None) -> ItemOut:
    return ItemOut(
        id=item.id,
        name=item.name,
        image_url=f"/uploads/{item.image_path}?sig={security.sign_image(item.image_path)}",
        category=item.category,
        slot=stylesense.slot_of(item.category),
        confidence=item.confidence,
        colour=item.colour,
        tone=item.tone,
        material=item.material,
        mood_tags=item.mood_tags or [],
        alternatives=item.alternatives or [],
        last_worn=last_worn,
        created_at=item.created_at,
    )


def last_worn_map(db: Session, user: User) -> dict[int, date]:
    rows = db.execute(select(WearEvent.item_id, func.max(WearEvent.worn_on))
                      .where(WearEvent.user_id == user.id).group_by(WearEvent.item_id))
    return {item_id: day for item_id, day in rows}


def item_out(db: Session, user: User, item: Item) -> ItemOut:
    return to_out(item, last_worn_map(db, user).get(item.id))


def apply_tags(item: Item, tags) -> None:
    """Copy AI results onto an item and derive its mood tags."""
    item.category = tags.category
    item.confidence = tags.confidence
    item.colour = tags.colour
    item.tone = tags.tone
    item.material = tags.material
    item.alternatives = [{"category": n, "probability": p} for n, p in tags.top3]
    item.mood_tags = stylesense.suited_moods(item.category, item.colour, item.tone)


def get_item_or_404(db: Session, item_id: int, user: User) -> Item:
    """Another user's item is reported as missing, so ids can't be probed."""
    item = db.get(Item, item_id)
    if item is None or item.user_id != user.id:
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


@app.get("/materials")
def materials():
    return [{"name": name, "slots": sorted(info["slots"])} for name, info in MATERIALS.items()]


@app.get("/moods")
def moods():
    return [{"key": key, "label": mood["label"]} for key, mood in stylesense.MOODS.items()]


# ---------------- photos ----------------
@app.get("/uploads/{file_name}", include_in_schema=False)
def photo(file_name: str, sig: str = Query("", max_length=64)):
    """Photos are served only with the signature the API puts in each item's image_url."""
    if not re.fullmatch(r"[0-9a-f]{32}\.(jpg|png|webp)", file_name) or not security.image_signature_ok(file_name, sig):
        raise HTTPException(status_code=404, detail="Not found")
    path = UPLOAD_DIR / file_name
    if not path.exists():
        raise HTTPException(status_code=404, detail="Not found")
    return FileResponse(path, headers={"Cache-Control": "private, max-age=86400"})


# ---------------- Digital Vault ----------------
@app.post("/items", response_model=ItemOut, status_code=201)
async def add_item(file: UploadFile = File(...), user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Upload a clothing photo; it is tagged automatically and saved in the user's Digital Vault."""
    data = await file.read(MAX_UPLOAD_BYTES + 1)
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
    item = Item(image_path=file_name, user_id=user.id)
    apply_tags(item, tags)
    db.add(item)
    db.commit()
    db.refresh(item)
    return to_out(item)


def _user_items(db: Session, user: User):
    return db.scalars(select(Item).where(Item.user_id == user.id).order_by(Item.created_at.desc(), Item.id.desc()))


@app.get("/items", response_model=list[ItemOut])
def list_items(
    category: str | None = None,
    slot: str | None = None,
    colour: str | None = None,
    mood: str | None = None,
    q: str | None = Query(None, max_length=60, description="Search name, category, colour or material"),
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """The user's items, newest first. Filters: ?category=kurta ?slot=shoes ?colour=black ?mood=desi ?q=blue"""
    worn = last_worn_map(db, user)
    items = [to_out(i, worn.get(i.id)) for i in _user_items(db, user)]
    if category:
        items = [i for i in items if i.category == category]
    if colour:
        items = [i for i in items if i.colour == colour]
    if slot:
        items = [i for i in items if i.slot == slot]
    if mood:
        items = [i for i in items if mood in i.mood_tags]
    if q:
        needle = q.lower().strip()
        items = [i for i in items if any(needle in (v or "").lower() for v in (i.name, i.category, i.colour, i.material))]
    return items


@app.get("/stats")
def stats(user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Wardrobe summary: counts per slot, category, colour, tone and mood."""
    items = [to_out(i) for i in _user_items(db, user)]
    confidences = [i.confidence for i in items if i.confidence is not None]
    return {
        "total_items": len(items),
        "untagged": sum(i.category is None for i in items),
        "average_confidence": round(sum(confidences) / len(confidences), 3) if confidences else None,
        "by_slot": Counter(i.slot for i in items if i.slot),
        "by_category": Counter(i.category for i in items if i.category),
        "by_colour": Counter(i.colour for i in items if i.colour),
        "by_tone": Counter(i.tone for i in items if i.tone),
        "by_mood": Counter(m for i in items for m in i.mood_tags),
        "saved_outfits": db.scalar(select(func.count()).select_from(SavedOutfit).where(SavedOutfit.user_id == user.id)),
    }


@app.get("/items/{item_id}", response_model=ItemOut)
def get_item(item_id: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    return item_out(db, user, get_item_or_404(db, item_id, user))


@app.patch("/items/{item_id}", response_model=ItemOut)
def update_item(item_id: int, changes: ItemUpdate, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Rename a piece, or correct tags the AI got wrong."""
    item = get_item_or_404(db, item_id, user)
    updates = changes.model_dump(exclude_unset=True)
    if "category" in updates and updates["category"] not in CATEGORIES:
        raise HTTPException(status_code=400, detail="Unknown category")
    if "material" in updates and updates["material"] is not None and updates["material"] not in MATERIALS:
        raise HTTPException(status_code=400, detail="Unknown material")
    if "mood_tags" in updates and any(m not in stylesense.MOODS for m in updates["mood_tags"] or []):
        raise HTTPException(status_code=400, detail="Unknown mood")
    if "colour" in updates and updates["colour"] not in NAMED_COLOURS:
        raise HTTPException(status_code=400, detail="Unknown colour")
    if "tone" in updates and updates["tone"] not in {"warm", "cool", "neutral"}:
        raise HTTPException(status_code=400, detail="Unknown tone")
    for field, value in updates.items():
        setattr(item, field, value)
    if "category" in updates:
        item.confidence = 1.0  # confirmed by the user
    if "colour" in updates and "tone" not in updates:
        item.tone = tone_of(item.colour)
    if "mood_tags" not in updates and updates.keys() & {"category", "colour", "tone"}:
        item.mood_tags = stylesense.suited_moods(item.category, item.colour, item.tone)
    db.commit()
    db.refresh(item)
    return item_out(db, user, item)


@app.post("/items/{item_id}/retag", response_model=ItemOut)
async def retag_item(item_id: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Run the AI again on a saved photo (e.g. items added before the model was ready).
    This replaces the item's tags, including any manual corrections."""
    item = get_item_or_404(db, item_id, user)
    path = UPLOAD_DIR / item.image_path
    if not path.exists():
        raise HTTPException(status_code=410, detail="The photo file is missing")
    tags = await run_in_threadpool(tagger.tag, path.read_bytes())
    if tags.category is None:
        raise HTTPException(status_code=503, detail="AI model is not ready yet, try again shortly")
    apply_tags(item, tags)
    db.commit()
    db.refresh(item)
    return item_out(db, user, item)


@app.delete("/items/{item_id}", status_code=204)
def delete_item(item_id: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    item = get_item_or_404(db, item_id, user)
    (UPLOAD_DIR / item.image_path).unlink(missing_ok=True)
    db.query(WearEvent).filter(WearEvent.item_id == item.id).delete()  # SQLite has no cascade by default
    db.query(Recommendation).filter(Recommendation.anchor_item_id == item.id).update({"anchor_item_id": None})
    db.delete(item)
    db.commit()


# ---------------- wear log ----------------
@app.post("/items/wear", response_model=list[ItemOut])
def wore_items(body: WearIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """'I wore these today' (or on body.day). Logging the same piece twice for a day is harmless."""
    day = body.day or date.today()
    if day > date.today() + timedelta(days=1):
        raise HTTPException(status_code=400, detail="You can't log wearing something in the future")
    items = [get_item_or_404(db, i, user) for i in dict.fromkeys(body.item_ids)]
    for item in items:
        exists = db.scalar(select(WearEvent).where(WearEvent.item_id == item.id, WearEvent.worn_on == day))
        if exists is None:
            db.add(WearEvent(user_id=user.id, item_id=item.id, worn_on=day))
    db.commit()
    worn = last_worn_map(db, user)
    return [to_out(i, worn.get(i.id)) for i in items]


@app.delete("/wear-log", status_code=204)
def clear_wear_log(user: User = Depends(current_user), db: Session = Depends(get_db)):
    db.query(WearEvent).filter(WearEvent.user_id == user.id).delete()
    db.commit()


# ---------------- StyleSense v0 ----------------
@app.get("/outfit", response_model=OutfitResponse)
def outfit(
    mood: str = Query(..., description="Mood key, see GET /moods"),
    anchor_id: int | None = Query(None, description="Build the outfit around this item"),
    limit: int = Query(3, ge=1, le=10),
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Recommend complete outfits from the user's own wardrobe for a mood."""
    if mood not in stylesense.MOODS:
        raise HTTPException(status_code=400, detail="Unknown mood")
    db_items = {i.id: i for i in _user_items(db, user)}
    if anchor_id is not None and anchor_id not in db_items:
        raise HTTPException(status_code=404, detail="Anchor item not found")

    views = [stylesense.ItemView(i.id, i.category, i.colour, i.tone) for i in db_items.values()]
    results = stylesense.recommend(views, mood, anchor_id=anchor_id, limit=limit)
    worn = last_worn_map(db, user)

    # Keep every suggestion so feedback can point at the exact look that was shown.
    stored = [
        Recommendation(user_id=user.id, mood=mood, anchor_item_id=anchor_id, rank=rank, score=o.score,
                       breakdown=o.breakdown, reason=o.reason, items={slot: v.id for slot, v in o.items.items()})
        for rank, o in enumerate(results, start=1)
    ]
    db.add_all(stored)
    db.commit()

    message = None
    if not results:
        label = stylesense.MOODS[mood]["label"]
        if not stylesense.can_build_outfit(views):
            message = "Add at least one top and one bottom, or a dress, to get an outfit."
        elif anchor_id is not None:
            message = f"This piece doesn't make a good {label} look with your closet. Try another mood."
        else:
            message = f"None of your outfits suit the {label} mood yet. Add some {label} pieces, or try another mood."
    return OutfitResponse(
        mood=mood,
        mood_label=stylesense.MOODS[mood]["label"],
        outfits=[
            OutfitOut(
                recommendation_id=rec.id,
                score=o.score,
                breakdown=o.breakdown,
                reason=o.reason,
                items={slot: to_out(db_items[v.id], worn.get(v.id)) for slot, v in o.items.items()},
            )
            for rec, o in zip(stored, results)
        ],
        message=message,
    )


# ---------------- recommendation history + feedback ----------------
def get_recommendation_or_404(db: Session, rec_id: int, user: User) -> Recommendation:
    rec = db.get(Recommendation, rec_id)
    if rec is None or rec.user_id != user.id:
        raise HTTPException(status_code=404, detail="Recommendation not found")
    return rec


@app.get("/recommendations", response_model=list[RecommendationOut])
def recommendation_history(
    mood: str | None = Query(None),
    feedback: str | None = Query(None, pattern="^(liked|passed|none)$", description="liked, passed or none"),
    limit: int = Query(30, ge=1, le=200),
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Looks StyleSense suggested to this user, newest first, with the user's like / pass if given."""
    query = (select(Recommendation, OutfitFeedback.liked)
             .outerjoin(OutfitFeedback, (OutfitFeedback.recommendation_id == Recommendation.id)
                        & (OutfitFeedback.user_id == user.id))
             .where(Recommendation.user_id == user.id))
    if mood:
        query = query.where(Recommendation.mood == mood)
    if feedback == "liked":
        query = query.where(OutfitFeedback.liked.is_(True))
    elif feedback == "passed":
        query = query.where(OutfitFeedback.liked.is_(False))
    elif feedback == "none":
        query = query.where(OutfitFeedback.id.is_(None))
    rows = db.execute(query.order_by(Recommendation.created_at.desc(), Recommendation.id.desc()).limit(limit)).all()
    owned = {i.id: i for i in _user_items(db, user)}
    worn = last_worn_map(db, user)
    return [
        RecommendationOut(
            id=rec.id, mood=rec.mood, mood_label=stylesense.MOODS.get(rec.mood, {}).get("label", rec.mood),
            anchor_item_id=rec.anchor_item_id, rank=rec.rank, score=rec.score, reason=rec.reason,
            items={slot: to_out(owned[i], worn.get(i)) for slot, i in rec.items.items() if i in owned},
            liked=liked, created_at=rec.created_at,
        )
        for rec, liked in rows
    ]


@app.post("/recommendations/{rec_id}/feedback", response_model=FeedbackOut)
def give_feedback(rec_id: int, body: FeedbackIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Like or pass on a suggested look. Sending it again replaces the earlier answer."""
    rec = get_recommendation_or_404(db, rec_id, user)
    row = db.scalar(select(OutfitFeedback).where(OutfitFeedback.user_id == user.id,
                                                 OutfitFeedback.recommendation_id == rec.id))
    if row is None:
        row = OutfitFeedback(user_id=user.id, recommendation_id=rec.id, liked=body.liked)
        db.add(row)
    else:
        row.liked = body.liked
    db.commit()
    db.refresh(row)
    return FeedbackOut(recommendation_id=rec.id, liked=row.liked, created_at=row.created_at, updated_at=row.updated_at)


@app.delete("/recommendations/{rec_id}/feedback", status_code=204)
def clear_feedback(rec_id: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Take back a like or pass."""
    rec = get_recommendation_or_404(db, rec_id, user)
    db.query(OutfitFeedback).filter(OutfitFeedback.user_id == user.id, OutfitFeedback.recommendation_id == rec.id).delete()
    db.commit()


# ---------------- saved outfits ----------------
def saved_to_out(saved: SavedOutfit, db: Session, user: User, worn: dict | None = None) -> SavedOutfitOut:
    worn = last_worn_map(db, user) if worn is None else worn
    items = [db.get(Item, i) for i in saved.item_ids]
    return SavedOutfitOut(
        id=saved.id,
        name=saved.name,
        mood=saved.mood,
        mood_label=stylesense.MOODS.get(saved.mood, {}).get("label", saved.mood),
        score=saved.score,
        reason=saved.reason,
        items=[to_out(i, worn.get(i.id)) for i in items if i is not None and i.user_id == user.id],
        created_at=saved.created_at,
    )


def get_saved_or_404(db: Session, outfit_id: int, user: User) -> SavedOutfit:
    saved = db.get(SavedOutfit, outfit_id)
    if saved is None or saved.user_id != user.id:
        raise HTTPException(status_code=404, detail="Saved outfit not found")
    return saved


@app.post("/saved-outfits", response_model=SavedOutfitOut, status_code=201)
def save_outfit(body: SaveOutfitIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Save an outfit the user liked (from GET /outfit or the mannequin)."""
    if body.mood not in stylesense.MOODS:
        raise HTTPException(status_code=400, detail="Unknown mood")
    if not body.item_ids:
        raise HTTPException(status_code=400, detail="An outfit needs at least one item")
    missing = [i for i in body.item_ids if (it := db.get(Item, i)) is None or it.user_id != user.id]
    if missing:
        raise HTTPException(status_code=404, detail=f"Items not found: {missing}")
    saved = SavedOutfit(user_id=user.id, name=body.name, mood=body.mood,
                        item_ids=list(dict.fromkeys(body.item_ids)), score=body.score, reason=body.reason)
    db.add(saved)
    db.commit()
    db.refresh(saved)
    return saved_to_out(saved, db, user)


@app.get("/saved-outfits", response_model=list[SavedOutfitOut])
def list_saved_outfits(mood: str | None = None, user: User = Depends(current_user), db: Session = Depends(get_db)):
    query = (select(SavedOutfit).where(SavedOutfit.user_id == user.id)
             .order_by(SavedOutfit.created_at.desc(), SavedOutfit.id.desc()))
    if mood:
        query = query.where(SavedOutfit.mood == mood)
    worn = last_worn_map(db, user)
    return [saved_to_out(s, db, user, worn) for s in db.scalars(query)]


@app.patch("/saved-outfits/{outfit_id}", response_model=SavedOutfitOut)
def rename_saved_outfit(outfit_id: int, body: RenameIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    saved = get_saved_or_404(db, outfit_id, user)
    saved.name = body.name
    db.commit()
    db.refresh(saved)
    return saved_to_out(saved, db, user)


@app.delete("/saved-outfits/{outfit_id}", status_code=204)
def delete_saved_outfit(outfit_id: int, user: User = Depends(current_user), db: Session = Depends(get_db)):
    saved = get_saved_or_404(db, outfit_id, user)
    db.query(PlannedOutfit).filter(PlannedOutfit.saved_outfit_id == saved.id).delete()
    db.delete(saved)
    db.commit()


# ---------------- planner ----------------
@app.get("/planner", response_model=list[PlanOut])
def get_plans(
    start: date | None = None,
    end: date | None = None,
    user: User = Depends(current_user),
    db: Session = Depends(get_db),
):
    """Planned looks between start and end (inclusive). Defaults to the current Monday-Sunday week."""
    today = date.today()
    start = start or today - timedelta(days=today.weekday())
    end = end or start + timedelta(days=6)
    if end < start or (end - start).days > 92:
        raise HTTPException(status_code=400, detail="Choose a date range of up to 3 months")
    plans = db.scalars(select(PlannedOutfit).where(
        PlannedOutfit.user_id == user.id, PlannedOutfit.day >= start, PlannedOutfit.day <= end)
        .order_by(PlannedOutfit.day))
    worn = last_worn_map(db, user)
    return [PlanOut(day=p.day, outfit=saved_to_out(db.get(SavedOutfit, p.saved_outfit_id), db, user, worn)) for p in plans]


@app.put("/planner/{day}", response_model=PlanOut)
def plan_day(day: date, body: PlanIn, user: User = Depends(current_user), db: Session = Depends(get_db)):
    """Plan (or replace) the look for a day."""
    if not date(2000, 1, 1) <= day <= date.today() + timedelta(days=366):
        raise HTTPException(status_code=400, detail="Pick a day within the next year")
    saved = get_saved_or_404(db, body.saved_outfit_id, user)
    plan = db.scalar(select(PlannedOutfit).where(PlannedOutfit.user_id == user.id, PlannedOutfit.day == day))
    if plan is None:
        plan = PlannedOutfit(user_id=user.id, day=day, saved_outfit_id=saved.id)
        db.add(plan)
    else:
        plan.saved_outfit_id = saved.id
    db.commit()
    return PlanOut(day=day, outfit=saved_to_out(saved, db, user))


@app.delete("/planner/{day}", status_code=204)
def clear_day(day: date, user: User = Depends(current_user), db: Session = Depends(get_db)):
    plan = db.scalar(select(PlannedOutfit).where(PlannedOutfit.user_id == user.id, PlannedOutfit.day == day))
    if plan is None:
        raise HTTPException(status_code=404, detail="Nothing planned for that day")
    db.delete(plan)
    db.commit()

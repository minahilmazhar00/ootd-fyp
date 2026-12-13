from datetime import date, datetime, timezone

from sqlalchemy import JSON, Boolean, Date, DateTime, Float, ForeignKey, Integer, String, UniqueConstraint
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column

from .database import Base

JSONType = JSON().with_variant(JSONB, "postgresql")


def _now() -> datetime:
    return datetime.now(timezone.utc)


class User(Base):
    """An OOTD account. Passwords are stored only as Argon2 hashes."""

    __tablename__ = "users"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    name: Mapped[str] = mapped_column(String(60))
    email: Mapped[str] = mapped_column(String(254), unique=True, index=True)  # stored lower-case
    password_hash: Mapped[str] = mapped_column(String(255))
    # Bumped on logout and password reset: every token issued before then stops working.
    token_version: Mapped[int] = mapped_column(Integer, default=0)
    preferences: Mapped[dict] = mapped_column(JSONType, default=dict)  # favourite moods, colours, notifications
    taste: Mapped[dict] = mapped_column(JSONType, default=dict)  # learnt from likes / passes / saves
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class PasswordResetToken(Base):
    """A single-use, time-limited reset link. Only a SHA-256 hash of the token is stored."""

    __tablename__ = "password_reset_tokens"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    token_hash: Mapped[str] = mapped_column(String(64), unique=True, index=True)
    expires_at: Mapped[datetime] = mapped_column(DateTime(timezone=True))
    used_at: Mapped[datetime | None] = mapped_column(DateTime(timezone=True))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class Item(Base):
    """One clothing item, shoe or piece of jewellery in a user's Digital Vault."""

    __tablename__ = "items"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    user_id: Mapped[int | None] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    name: Mapped[str | None] = mapped_column(String(80))  # optional, e.g. "favourite blue jeans"
    image_path: Mapped[str] = mapped_column(String(255))  # file name inside uploads/
    category: Mapped[str | None] = mapped_column(String(50))  # e.g. kurta, jeans, khussa
    confidence: Mapped[float | None] = mapped_column(Float)  # model's certainty about the category, 0-1
    colour: Mapped[str | None] = mapped_column(String(30))  # e.g. maroon
    tone: Mapped[str | None] = mapped_column(String(10))  # warm / cool / neutral
    material: Mapped[str | None] = mapped_column(String(30))  # e.g. lawn, denim
    mood_tags: Mapped[list] = mapped_column(JSONType, default=list)
    alternatives: Mapped[list | None] = mapped_column(JSONType)  # AI top-3
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class SavedOutfit(Base):
    """An outfit the user liked and saved (their lookbook)."""

    __tablename__ = "saved_outfits"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    user_id: Mapped[int | None] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    name: Mapped[str | None] = mapped_column(String(80))
    mood: Mapped[str] = mapped_column(String(30))
    item_ids: Mapped[list] = mapped_column(JSONType)  # wardrobe item ids
    score: Mapped[float | None] = mapped_column(Float)
    reason: Mapped[str | None] = mapped_column(String(1000))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)


class PlannedOutfit(Base):
    """A saved outfit planned for a specific day (one per user per day)."""

    __tablename__ = "planned_outfits"
    __table_args__ = (UniqueConstraint("user_id", "day", name="uq_plan_user_day"),)

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    day: Mapped[date] = mapped_column(Date)
    saved_outfit_id: Mapped[int] = mapped_column(ForeignKey("saved_outfits.id", ondelete="CASCADE"))


class WearEvent(Base):
    """'I wore this today': drives last-worn dates and Rediscover suggestions."""

    __tablename__ = "wear_events"
    __table_args__ = (UniqueConstraint("item_id", "worn_on", name="uq_wear_item_day"),)

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    item_id: Mapped[int] = mapped_column(ForeignKey("items.id", ondelete="CASCADE"), index=True)
    worn_on: Mapped[date] = mapped_column(Date)


class Recommendation(Base):
    """One look StyleSense suggested to a user (every GET /outfit result is kept as history)."""

    __tablename__ = "recommendations"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    mood: Mapped[str] = mapped_column(String(30))
    anchor_item_id: Mapped[int | None] = mapped_column(ForeignKey("items.id", ondelete="SET NULL"))
    items: Mapped[dict] = mapped_column(JSONType)  # slot -> wardrobe item id
    rank: Mapped[int] = mapped_column(Integer)  # 1 = best of that request
    score: Mapped[float] = mapped_column(Float)
    breakdown: Mapped[dict] = mapped_column(JSONType, default=dict)
    reason: Mapped[str] = mapped_column(String(1000))
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now, index=True)


class OutfitFeedback(Base):
    """A like or pass on one recommended look. Changing your mind updates the same row."""

    __tablename__ = "outfit_feedback"
    __table_args__ = (UniqueConstraint("user_id", "recommendation_id", name="uq_feedback_user_rec"),)

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    user_id: Mapped[int] = mapped_column(ForeignKey("users.id", ondelete="CASCADE"), index=True)
    recommendation_id: Mapped[int] = mapped_column(ForeignKey("recommendations.id", ondelete="CASCADE"), index=True)
    liked: Mapped[bool] = mapped_column(Boolean)
    created_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now)
    updated_at: Mapped[datetime] = mapped_column(DateTime(timezone=True), default=_now, onupdate=_now)

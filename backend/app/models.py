from datetime import datetime, timezone

from sqlalchemy import JSON, DateTime, Float, Integer, String
from sqlalchemy.dialects.postgresql import JSONB
from sqlalchemy.orm import Mapped, mapped_column

from .database import Base


class Item(Base):
    """One clothing item, shoe or piece of jewellery in the user's Digital Vault."""

    __tablename__ = "items"

    id: Mapped[int] = mapped_column(Integer, primary_key=True)
    image_path: Mapped[str] = mapped_column(String(255))  # file name inside uploads/
    category: Mapped[str | None] = mapped_column(String(50))  # e.g. kurta, jeans, khussa
    confidence: Mapped[float | None] = mapped_column(Float)  # model's certainty about the category, 0-1
    colour: Mapped[str | None] = mapped_column(String(30))  # e.g. maroon
    tone: Mapped[str | None] = mapped_column(String(10))  # warm / cool / neutral
    material: Mapped[str | None] = mapped_column(String(30))  # e.g. lawn, denim
    mood_tags: Mapped[list] = mapped_column(
        JSON().with_variant(JSONB, "postgresql"), default=list
    )
    created_at: Mapped[datetime] = mapped_column(
        DateTime(timezone=True), default=lambda: datetime.now(timezone.utc)
    )

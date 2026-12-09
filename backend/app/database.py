"""Database connection for OOTD.

Settings come from backend/.env (copy .env.example and fill in your password).
On startup the app creates the `ootd` database if it does not exist yet.
"""
import os

from dotenv import load_dotenv
from sqlalchemy import create_engine, text
from sqlalchemy.engine import URL
from sqlalchemy.orm import DeclarativeBase, sessionmaker

load_dotenv()

DB_NAME = os.getenv("DB_NAME", "ootd")
# Optional: a full SQLAlchemy URL overrides the DB_* settings (used for quick tests).
DATABASE_URL = os.getenv("DATABASE_URL")


def _postgres_url(database: str) -> URL:
    # URL.create escapes special characters in the password for us.
    return URL.create(
        "postgresql+psycopg2",
        username=os.getenv("DB_USER", "postgres"),
        password=os.getenv("DB_PASSWORD", ""),
        host=os.getenv("DB_HOST", "localhost"),
        port=int(os.getenv("DB_PORT", "5432")),
        database=database,
    )


def ensure_database() -> None:
    """Create the OOTD database on the PostgreSQL server if it is missing."""
    if DATABASE_URL:
        return
    admin_engine = create_engine(_postgres_url("postgres"), isolation_level="AUTOCOMMIT")
    try:
        with admin_engine.connect() as conn:
            exists = conn.execute(
                text("SELECT 1 FROM pg_database WHERE datname = :name"), {"name": DB_NAME}
            ).scalar()
            if not exists:
                conn.execute(text(f'CREATE DATABASE "{DB_NAME}"'))
    finally:
        admin_engine.dispose()


engine = create_engine(DATABASE_URL or _postgres_url(DB_NAME))
SessionLocal = sessionmaker(bind=engine)


class Base(DeclarativeBase):
    pass


def get_db():
    db = SessionLocal()
    try:
        yield db
    finally:
        db.close()

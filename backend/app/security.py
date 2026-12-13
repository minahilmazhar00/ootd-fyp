"""Passwords, login tokens, the current-user dependency, rate limiting and signed photo links.

Secrets come from backend/.env:
    JWT_SECRET            long random string used to sign login tokens and photo links
    ACCESS_TOKEN_DAYS     how long a login lasts (default 7)
"""
import hashlib
import hmac
import logging
import os
import re
import secrets
import time
from collections import defaultdict, deque
from datetime import datetime, timedelta, timezone

import jwt
from argon2 import PasswordHasher
from argon2.exceptions import InvalidHashError, VerificationError
from dotenv import load_dotenv
from fastapi import Depends, HTTPException, status
from fastapi.security import HTTPAuthorizationCredentials, HTTPBearer
from sqlalchemy.orm import Session

from .database import get_db
from .models import User

load_dotenv()
log = logging.getLogger("ootd.security")

JWT_SECRET = os.getenv("JWT_SECRET")
if not JWT_SECRET:
    # Still works, but every restart signs everyone out. Set JWT_SECRET in .env.
    JWT_SECRET = secrets.token_urlsafe(48)
    log.warning("JWT_SECRET is not set in .env; using a temporary key for this run")
JWT_ALGORITHM = "HS256"
ACCESS_TOKEN_DAYS = int(os.getenv("ACCESS_TOKEN_DAYS", "7"))

# ---------------- passwords ----------------
PASSWORD_MIN, PASSWORD_MAX = 8, 128
_hasher = PasswordHasher()  # Argon2id with the library's recommended parameters


def password_problem(password: str) -> str | None:
    """Why a new password is not acceptable, or None if it is fine."""
    if len(password) < PASSWORD_MIN:
        return f"Password must be at least {PASSWORD_MIN} characters"
    if len(password) > PASSWORD_MAX:
        return f"Password must be at most {PASSWORD_MAX} characters"
    if not re.search(r"[A-Za-z]", password) or not re.search(r"\d", password):
        return "Password must include at least one letter and one number"
    if password.strip() != password:
        return "Password can't start or end with a space"
    return None


def hash_password(password: str) -> str:
    return _hasher.hash(password)


def verify_password(password_hash: str, password: str) -> bool:
    try:
        return _hasher.verify(password_hash, password)
    except (VerificationError, InvalidHashError):
        return False


# Used so a login for an unknown email takes as long as a real one.
_DUMMY_HASH = _hasher.hash(secrets.token_urlsafe(16))


def burn_time(password: str) -> None:
    verify_password(_DUMMY_HASH, password)


# ---------------- login tokens ----------------
def create_access_token(user: User) -> str:
    now = datetime.now(timezone.utc)
    payload = {
        "sub": str(user.id),
        "ver": user.token_version,
        "iat": now,
        "exp": now + timedelta(days=ACCESS_TOKEN_DAYS),
    }
    return jwt.encode(payload, JWT_SECRET, algorithm=JWT_ALGORITHM)


_bearer = HTTPBearer(auto_error=False)
_UNAUTHORISED = HTTPException(
    status_code=status.HTTP_401_UNAUTHORIZED,
    detail="Please sign in again",
    headers={"WWW-Authenticate": "Bearer"},
)


def current_user(
    credentials: HTTPAuthorizationCredentials | None = Depends(_bearer),
    db: Session = Depends(get_db),
) -> User:
    """Dependency for every protected route: a valid, unexpired, not-logged-out token."""
    if credentials is None or credentials.scheme.lower() != "bearer":
        raise _UNAUTHORISED
    try:
        payload = jwt.decode(credentials.credentials, JWT_SECRET, algorithms=[JWT_ALGORITHM],
                             options={"require": ["sub", "exp", "ver"]})
        user_id = int(payload["sub"])
    except (jwt.PyJWTError, ValueError):
        raise _UNAUTHORISED
    user = db.get(User, user_id)
    if user is None or payload["ver"] != user.token_version:
        raise _UNAUTHORISED
    return user


# ---------------- rate limiting ----------------
class RateLimiter:
    """Small in-memory sliding-window limiter (enough for one server process)."""

    def __init__(self, limit: int, window_seconds: int):
        self.limit = limit
        self.window = window_seconds
        self._hits: dict[str, deque] = defaultdict(deque)

    def _trim(self, key: str) -> deque:
        hits = self._hits[key]
        cutoff = time.monotonic() - self.window
        while hits and hits[0] < cutoff:
            hits.popleft()
        return hits

    def blocked(self, key: str) -> bool:
        return len(self._trim(key)) >= self.limit

    def hit(self, key: str) -> None:
        self._trim(key).append(time.monotonic())

    def reset(self, key: str) -> None:
        self._hits.pop(key, None)

    def clear(self) -> None:
        self._hits.clear()


login_failures = RateLimiter(limit=5, window_seconds=15 * 60)  # per email
reset_requests = RateLimiter(limit=3, window_seconds=15 * 60)  # per email


# ---------------- password reset tokens ----------------
def new_reset_token() -> tuple[str, str]:
    """(token to email, SHA-256 hash to store)."""
    token = secrets.token_urlsafe(32)
    return token, hash_reset_token(token)


def hash_reset_token(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


# ---------------- signed photo links ----------------
def sign_image(file_name: str) -> str:
    return hmac.new(JWT_SECRET.encode(), f"img:{file_name}".encode(), hashlib.sha256).hexdigest()[:32]


def image_signature_ok(file_name: str, signature: str) -> bool:
    return hmac.compare_digest(sign_image(file_name), signature)

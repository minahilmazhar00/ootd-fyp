"""Accounts: sign up, sign in, sign out, profile, forgot / reset password."""
import html
import json
import os
from datetime import datetime, timedelta, timezone

from fastapi import APIRouter, Depends, HTTPException, Query, status
from fastapi.concurrency import run_in_threadpool
from fastapi.responses import HTMLResponse
from pydantic import BaseModel, EmailStr, Field, field_validator
from sqlalchemy import select, update
from sqlalchemy.orm import Session

from . import security
from .database import get_db
from .mailer import EmailError, send_email
from .models import PasswordResetToken, User

router = APIRouter(prefix="/auth", tags=["auth"])

RESET_TOKEN_MINUTES = int(os.getenv("RESET_TOKEN_MINUTES", "30"))
MAX_JSON_BYTES = 16_000  # preferences / taste blobs


def public_base_url() -> str:
    return os.getenv("PUBLIC_BASE_URL", "http://localhost:8000").rstrip("/")


# ---------------- schemas ----------------
def _clean_name(value: str) -> str:
    value = " ".join(value.split())
    if not value:
        raise ValueError("Please enter your name")
    if len(value) > 60:
        raise ValueError("Name must be at most 60 characters")
    if any(c in value for c in "<>{}\\"):
        raise ValueError("Name contains characters that aren't allowed")
    return value


class RegisterIn(BaseModel):
    name: str
    email: EmailStr = Field(max_length=254)
    password: str = Field(max_length=security.PASSWORD_MAX + 1)
    confirm_password: str

    @field_validator("name")
    @classmethod
    def _name(cls, v):
        return _clean_name(v)


class LoginIn(BaseModel):
    email: EmailStr = Field(max_length=254)
    password: str = Field(min_length=1, max_length=security.PASSWORD_MAX + 1)


class ForgotIn(BaseModel):
    email: EmailStr = Field(max_length=254)


class ResetIn(BaseModel):
    token: str = Field(min_length=20, max_length=200)
    new_password: str = Field(max_length=security.PASSWORD_MAX + 1)
    confirm_password: str


class UserOut(BaseModel):
    id: int
    name: str
    email: str
    preferences: dict
    taste: dict
    created_at: datetime


class AuthOut(BaseModel):
    access_token: str
    token_type: str = "bearer"
    user: UserOut


class ProfileUpdate(BaseModel):
    name: str | None = None
    preferences: dict | None = None
    taste: dict | None = None

    @field_validator("name")
    @classmethod
    def _name(cls, v):
        return None if v is None else _clean_name(v)

    @field_validator("preferences", "taste")
    @classmethod
    def _size(cls, v):
        if v is not None and len(json.dumps(v)) > MAX_JSON_BYTES:
            raise ValueError("Too much data")
        return v


def user_out(user: User) -> UserOut:
    return UserOut(id=user.id, name=user.name, email=user.email, preferences=user.preferences or {},
                   taste=user.taste or {}, created_at=user.created_at)


def _check_new_password(password: str, confirm: str) -> None:
    problem = security.password_problem(password)
    if problem:
        raise HTTPException(status_code=422, detail=problem)
    if password != confirm:
        raise HTTPException(status_code=422, detail="Passwords don't match")


# ---------------- sign up / in / out ----------------
@router.post("/register", response_model=AuthOut, status_code=201)
def register(body: RegisterIn, db: Session = Depends(get_db)):
    _check_new_password(body.password, body.confirm_password)
    email = body.email.lower()
    if db.scalar(select(User).where(User.email == email)):
        raise HTTPException(status_code=409, detail="An account with this email already exists")
    user = User(name=body.name, email=email, password_hash=security.hash_password(body.password),
                preferences={}, taste={}, token_version=0)
    db.add(user)
    db.commit()
    db.refresh(user)
    return AuthOut(access_token=security.create_access_token(user), user=user_out(user))


@router.post("/login", response_model=AuthOut)
def login(body: LoginIn, db: Session = Depends(get_db)):
    email = body.email.lower()
    if security.login_failures.blocked(email):
        raise HTTPException(status_code=429, detail="Too many attempts. Please wait 15 minutes and try again.")
    user = db.scalar(select(User).where(User.email == email))
    if user is None:
        security.burn_time(body.password)
        raise HTTPException(status_code=404, detail="No account found with this email")
    if not security.verify_password(user.password_hash, body.password):
        security.login_failures.hit(email)
        raise HTTPException(status_code=401, detail="Incorrect password")
    security.login_failures.reset(email)
    return AuthOut(access_token=security.create_access_token(user), user=user_out(user))


@router.post("/logout", status_code=204)
def logout(user: User = Depends(security.current_user), db: Session = Depends(get_db)):
    """Ends every session of this account (all issued tokens stop working)."""
    user.token_version += 1
    db.commit()


@router.get("/me", response_model=UserOut)
def me(user: User = Depends(security.current_user)):
    return user_out(user)


@router.patch("/me", response_model=UserOut)
def update_me(body: ProfileUpdate, user: User = Depends(security.current_user), db: Session = Depends(get_db)):
    for field, value in body.model_dump(exclude_unset=True).items():
        if value is not None:
            setattr(user, field, value)
    db.commit()
    db.refresh(user)
    return user_out(user)


# ---------------- forgot / reset password ----------------
GENERIC_FORGOT = "If an account exists for that email, a reset link is on its way."


@router.post("/forgot-password")
async def forgot_password(body: ForgotIn, db: Session = Depends(get_db)):
    email = body.email.lower()
    if security.reset_requests.blocked(email):
        raise HTTPException(status_code=429, detail="Too many requests. Please wait 15 minutes and try again.")
    security.reset_requests.hit(email)
    user = db.scalar(select(User).where(User.email == email))
    if user is None:
        return {"message": GENERIC_FORGOT}  # don't reveal which emails have accounts

    now = datetime.now(timezone.utc)
    # Only the newest link works: retire any earlier unused ones.
    db.execute(update(PasswordResetToken)
               .where(PasswordResetToken.user_id == user.id, PasswordResetToken.used_at.is_(None))
               .values(used_at=now))
    token, token_hash = security.new_reset_token()
    db.add(PasswordResetToken(user_id=user.id, token_hash=token_hash,
                              expires_at=now + timedelta(minutes=RESET_TOKEN_MINUTES)))
    db.commit()

    link = f"{public_base_url()}/auth/reset-password?token={token}"
    text = (f"Hi {user.name},\n\nSomeone asked to reset the password for your OOTD account.\n"
            f"Open this link to choose a new password (it works once, for {RESET_TOKEN_MINUTES} minutes):\n\n"
            f"{link}\n\nIf this wasn't you, you can ignore this email. Your password won't change.\n\nOOTD")
    page = (f"<p>Hi {html.escape(user.name)},</p><p>Someone asked to reset the password for your OOTD account.</p>"
            f'<p><a href="{html.escape(link)}" style="background:#634F4B;color:#fff;padding:12px 22px;'
            f'border-radius:24px;text-decoration:none">Choose a new password</a></p>'
            f"<p>This link works once, for {RESET_TOKEN_MINUTES} minutes. If this wasn't you, ignore this email.</p>")
    try:
        await run_in_threadpool(send_email, user.email, "Reset your OOTD password", text, page)
    except EmailError:
        raise HTTPException(status_code=503, detail="We couldn't send the email right now. Please try again later.")
    return {"message": GENERIC_FORGOT}


def _valid_token(db: Session, token: str) -> PasswordResetToken | None:
    record = db.scalar(select(PasswordResetToken)
                       .where(PasswordResetToken.token_hash == security.hash_reset_token(token)))
    if record is None or record.used_at is not None:
        return None
    expires = record.expires_at if record.expires_at.tzinfo else record.expires_at.replace(tzinfo=timezone.utc)
    if expires < datetime.now(timezone.utc):
        return None
    return record


@router.post("/reset-password")
def reset_password(body: ResetIn, db: Session = Depends(get_db)):
    record = _valid_token(db, body.token)
    if record is None:
        raise HTTPException(status_code=400, detail="This reset link is invalid or has expired. Please request a new one.")
    _check_new_password(body.new_password, body.confirm_password)
    user = db.get(User, record.user_id)
    user.password_hash = security.hash_password(body.new_password)
    user.token_version += 1  # sign out everywhere
    record.used_at = datetime.now(timezone.utc)
    db.commit()
    security.login_failures.reset(user.email)
    return {"message": "Your password has been changed. You can sign in now."}


@router.get("/reset-password", response_class=HTMLResponse, include_in_schema=False)
def reset_password_page(token: str = Query("", max_length=200), db: Session = Depends(get_db)):
    """The page the emailed link opens: a small form that calls POST /auth/reset-password."""
    valid = bool(token) and _valid_token(db, token) is not None
    safe_token = json.dumps(token).replace("<", r"\u003c").replace(">", r"\u003e").replace("&", r"\u0026")
    return HTMLResponse(_RESET_PAGE.replace("__TOKEN__", safe_token).replace(
        "__VALID__", "true" if valid else "false"))


_RESET_PAGE = """<!doctype html><html lang="en"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1"><title>Reset your OOTD password</title>
<style>
 body{margin:0;background:#FBF9FF;font-family:Nunito,Segoe UI,Arial,sans-serif;color:#382E38}
 main{max-width:420px;margin:0 auto;padding:48px 24px}
 h1{font-family:Caveat,cursive;font-size:44px;color:#634F4B;margin:0 0 4px}
 p{color:#826E80;line-height:1.5} label{display:block;font-weight:600;font-size:14px;margin:18px 0 6px}
 input{width:100%;box-sizing:border-box;border:1.5px solid transparent;border-radius:16px;padding:14px 16px;
   font-size:16px;background:#fff} input:focus{outline:none;border-color:#634F4B}
 button{margin-top:24px;width:100%;height:54px;border:0;border-radius:27px;background:#634F4B;color:#fff;
   font-size:16px;font-weight:700;cursor:pointer} button:disabled{opacity:.5}
 .err{color:#B3261E;font-size:14px;min-height:20px;margin-top:10px} .ok{background:#DFF2E8;padding:16px;border-radius:16px;color:#382E38}
</style></head><body><main>
<h1>ootd.</h1><div id="box"></div></main>
<script>
const token = __TOKEN__, valid = __VALID__, box = document.getElementById('box');
if (!valid) {
  box.innerHTML = '<h2>Link expired</h2><p>This reset link is invalid, already used, or older than allowed. Request a new one from the OOTD app.</p>';
} else {
  box.innerHTML = `<h2>Choose a new password</h2><p>At least 8 characters, with a letter and a number.</p>
   <form id="f"><label for="p1">New password</label><input id="p1" type="password" autocomplete="new-password" required>
   <label for="p2">Confirm new password</label><input id="p2" type="password" autocomplete="new-password" required>
   <div class="err" id="e"></div><button id="b">Update password</button></form>`;
  document.getElementById('f').addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const p1 = document.getElementById('p1').value, p2 = document.getElementById('p2').value, e = document.getElementById('e'), b = document.getElementById('b');
    e.textContent = '';
    if (p1.length < 8 || !/[A-Za-z]/.test(p1) || !/[0-9]/.test(p1)) { e.textContent = 'Use at least 8 characters, with a letter and a number.'; return; }
    if (p1 !== p2) { e.textContent = "Passwords don't match."; return; }
    b.disabled = true; b.textContent = 'Updating…';
    try {
      const r = await fetch('/auth/reset-password', {method:'POST', headers:{'Content-Type':'application/json'},
        body: JSON.stringify({token, new_password: p1, confirm_password: p2})});
      const j = await r.json().catch(() => ({}));
      if (r.ok) { box.innerHTML = '<div class="ok"><b>Password updated.</b><br>Go back to the OOTD app and sign in with your new password.</div>'; return; }
      e.textContent = typeof j.detail === 'string' ? j.detail : 'Something went wrong. Please try again.';
    } catch (_) { e.textContent = 'Could not reach the server. Please try again.'; }
    b.disabled = false; b.textContent = 'Update password';
  });
}
</script></body></html>"""

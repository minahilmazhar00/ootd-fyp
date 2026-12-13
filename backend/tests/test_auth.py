"""Accounts, sessions, authorization, password reset, email, planner, wear log and persistence.

Each test's docstring starts with its test-case id (used in the report's test table).
"""
import smtplib
from datetime import date, datetime, timedelta, timezone

import pytest
from fastapi.testclient import TestClient
from sqlalchemy import select

from app import auth, mailer, main, security
from app.database import Base, SessionLocal, engine
from app.models import PasswordResetToken, User
from tests.test_api import NEXT_TAGS, fake_tag, jpeg, signed_in, upload

GOOD = "Wardrobe123"


@pytest.fixture()
def api(tmp_path, monkeypatch):
    Base.metadata.drop_all(engine)
    Base.metadata.create_all(engine)
    monkeypatch.setattr(main, "UPLOAD_DIR", tmp_path)
    monkeypatch.setattr(main.tagger, "tag", fake_tag)
    security.login_failures.clear()
    security.reset_requests.clear()
    NEXT_TAGS.clear()
    return TestClient(main.app)


@pytest.fixture()
def outbox(monkeypatch):
    """Capture reset emails instead of sending them."""
    sent = []

    def fake_send(to, subject, text, html=None):
        sent.append({"to": to, "subject": subject, "text": text, "html": html})
        return "smtp"

    monkeypatch.setattr(auth, "send_email", fake_send)
    return sent


def register(api, name="Ayesha", email="ayesha@example.com", password=GOOD, confirm=None):
    return api.post("/auth/register", json={"name": name, "email": email, "password": password,
                                            "confirm_password": password if confirm is None else confirm})


def login(api, email="ayesha@example.com", password=GOOD):
    return api.post("/auth/login", json={"email": email, "password": password})


def bearer(token):
    return {"Authorization": f"Bearer {token}"}


def link_token(email_text: str) -> str:
    return email_text.split("token=")[1].split()[0]


# ---------------- sign up ----------------
def test_register_success(api):
    """TC-AUTH-01 Sign up with valid details creates the account and signs in."""
    r = register(api, name="  Ayesha   Khan ", email="Ayesha@Example.COM")
    assert r.status_code == 201
    body = r.json()
    assert body["user"]["name"] == "Ayesha Khan" and body["user"]["email"] == "ayesha@example.com"
    assert body["access_token"] and body["token_type"] == "bearer"
    assert api.get("/auth/me", headers=bearer(body["access_token"])).json()["email"] == "ayesha@example.com"


def test_password_is_hashed(api):
    """TC-SEC-01 The database stores an Argon2 hash, never the password."""
    register(api)
    with SessionLocal() as db:
        user = db.scalar(select(User))
        assert GOOD not in user.password_hash and user.password_hash.startswith("$argon2id$")


def test_register_duplicate_email(api):
    """TC-AUTH-02 A second account with the same email (any case) is refused."""
    register(api)
    r = register(api, name="Other", email="AYESHA@example.com")
    assert r.status_code == 409 and "already exists" in r.json()["detail"]


@pytest.mark.parametrize("payload, status", [
    ({"name": "", "email": "a@example.com", "password": GOOD, "confirm_password": GOOD}, 422),
    ({"name": "   ", "email": "a@example.com", "password": GOOD, "confirm_password": GOOD}, 422),
    ({"name": "A", "email": "not-an-email", "password": GOOD, "confirm_password": GOOD}, 422),
    ({"name": "A", "email": "a@", "password": GOOD, "confirm_password": GOOD}, 422),
    ({"name": "A", "email": "a@example.com", "password": "", "confirm_password": ""}, 422),
    ({"name": "<script>", "email": "a@example.com", "password": GOOD, "confirm_password": GOOD}, 422),
    ({"email": "a@example.com", "password": GOOD, "confirm_password": GOOD}, 422),
    ({"name": "A", "email": "a@example.com", "password": GOOD}, 422),
])
def test_register_invalid_fields(api, payload, status):
    """TC-AUTH-03 Missing / empty / malformed sign-up fields are rejected."""
    assert api.post("/auth/register", json=payload).status_code == status


@pytest.mark.parametrize("password, ok", [
    ("Abcdef1", False),          # 7 chars: one below the minimum
    ("Abcdefg1", True),          # exactly 8: minimum
    ("abcdefgh", False),         # no number
    ("12345678", False),         # no letter
    (" Abcdefg1", False),        # leading space
    ("A1" + "x" * 126, True),    # exactly 128: maximum
    ("A1" + "x" * 127, False),   # 129: one above the maximum
])
def test_password_rules_boundaries(api, password, ok):
    """TC-AUTH-04 Password length and content rules, including both boundaries."""
    r = register(api, password=password)
    assert (r.status_code == 201) == ok, r.text


def test_password_confirmation_must_match(api):
    """TC-AUTH-05 Password and confirmation must match."""
    r = register(api, confirm="Wardrobe124")
    assert r.status_code == 422 and "match" in r.json()["detail"]


def test_name_length_boundary(api):
    """TC-AUTH-06 Names up to 60 characters are accepted, 61 are not."""
    assert register(api, name="N" * 60, email="n60@example.com").status_code == 201
    assert register(api, name="N" * 61, email="n61@example.com").status_code == 422


# ---------------- sign in / out ----------------
def test_login_success(api):
    """TC-AUTH-07 Correct email and password sign in (email is case-insensitive)."""
    register(api)
    r = login(api, email="AYESHA@example.com")
    assert r.status_code == 200 and r.json()["user"]["name"] == "Ayesha"


def test_login_wrong_password(api):
    """TC-AUTH-08 A wrong password is rejected."""
    register(api)
    r = login(api, password="Wardrobe124")
    assert r.status_code == 401 and r.json()["detail"] == "Incorrect password"


def test_login_unregistered(api):
    """TC-AUTH-09 An email with no account is rejected."""
    r = login(api, email="nobody@example.com")
    assert r.status_code == 404 and "No account" in r.json()["detail"]


@pytest.mark.parametrize("payload", [
    {}, {"email": "", "password": GOOD}, {"email": "ayesha@example.com", "password": ""},
    {"email": "not-an-email", "password": GOOD},
])
def test_login_empty_or_invalid(api, payload):
    """TC-AUTH-10 Empty and malformed sign-in input is rejected."""
    assert api.post("/auth/login", json=payload).status_code == 422


def test_login_rate_limited(api):
    """TC-SEC-02 Five wrong passwords lock that email out for 15 minutes, even with the right one."""
    register(api)
    for _ in range(5):
        assert login(api, password="Wrong1234").status_code == 401
    assert login(api).status_code == 429


def test_logout_revokes_token(api):
    """TC-AUTH-11 After sign out the old token no longer works."""
    token = register(api).json()["access_token"]
    assert api.post("/auth/logout", headers=bearer(token)).status_code == 204
    assert api.get("/auth/me", headers=bearer(token)).status_code == 401
    assert login(api).status_code == 200  # can sign in again


@pytest.mark.parametrize("headers", [
    {}, {"Authorization": "Bearer"}, {"Authorization": "Bearer not.a.token"},
    {"Authorization": "Basic YWJjOmRlZg=="},
])
def test_protected_routes_need_a_valid_token(api, headers):
    """TC-AUTHZ-01 Every protected route refuses missing or bad tokens."""
    for method, path in [("get", "/items"), ("get", "/auth/me"), ("get", "/saved-outfits"),
                         ("get", "/outfit?mood=desi"), ("get", "/stats"), ("get", "/planner"),
                         ("post", "/auth/logout"), ("delete", "/items/1")]:
        assert getattr(api, method)(path, headers=headers).status_code == 401, path


def test_tampered_and_expired_tokens(api):
    """TC-AUTHZ-02 Forged, tampered or expired tokens are refused."""
    import jwt
    register(api)
    user_payload = {"sub": "1", "ver": 0, "exp": datetime.now(timezone.utc) + timedelta(days=1)}
    forged = jwt.encode(user_payload, "a-different-secret-that-is-long-enough", algorithm="HS256")
    assert api.get("/auth/me", headers=bearer(forged)).status_code == 401
    expired = jwt.encode({**user_payload, "exp": datetime.now(timezone.utc) - timedelta(seconds=1)},
                         security.JWT_SECRET, algorithm="HS256")
    assert api.get("/auth/me", headers=bearer(expired)).status_code == 401
    unsigned = jwt.encode(user_payload, None, algorithm="none")
    assert api.get("/auth/me", headers=bearer(unsigned)).status_code == 401


def test_public_routes_stay_open(api):
    """TC-AUTHZ-03 Status and reference lists don't need a login."""
    for path in ["/", "/status", "/categories", "/colours", "/materials", "/moods"]:
        assert api.get(path).status_code == 200, path


# ---------------- authorization: users only see their own data ----------------
def test_users_cannot_touch_each_others_data(api):
    """TC-AUTHZ-04 One user's items, looks, plans and photos are invisible to another."""
    a = signed_in("Ayesha", "ayesha@example.com")
    b = signed_in("Bilal", "bilal@example.com")
    item = upload(a, "kurta")
    bottom = upload(a, "shalwar", "off-white", "neutral", "cotton")
    look = a.post("/saved-outfits", json={"mood": "desi", "item_ids": [item["id"], bottom["id"]]}).json()

    assert b.get("/items").json() == []
    assert b.get(f"/items/{item['id']}").status_code == 404
    assert b.patch(f"/items/{item['id']}", json={"name": "mine now"}).status_code == 404
    assert b.delete(f"/items/{item['id']}").status_code == 404
    assert b.post(f"/items/{item['id']}/retag").status_code == 404
    assert b.post("/items/wear", json={"item_ids": [item["id"]]}).status_code == 404
    assert b.get("/saved-outfits").json() == []
    assert b.delete(f"/saved-outfits/{look['id']}").status_code == 404
    assert b.post("/saved-outfits", json={"mood": "desi", "item_ids": [item["id"]]}).status_code == 404
    assert b.put(f"/planner/{date.today()}", json={"saved_outfit_id": look["id"]}).status_code == 404
    assert b.get(f"/outfit?mood=desi&anchor_id={item['id']}").status_code == 404
    assert b.get("/outfit?mood=desi").json()["outfits"] == []
    assert b.get("/stats").json()["total_items"] == 0
    # Owner still has everything.
    assert len(a.get("/items").json()) == 2 and len(a.get("/saved-outfits").json()) == 1


def test_photos_need_a_valid_signature(api):
    """TC-AUTHZ-05 Photos load only through the signed link in image_url."""
    a = signed_in()
    url = upload(a, "kurta")["image_url"]
    assert api.get(url).status_code == 200  # the signed link itself works (no login header needed)
    path = url.split("?")[0]
    assert api.get(path).status_code == 404
    assert api.get(path + "?sig=" + "0" * 32).status_code == 404
    assert api.get("/uploads/..%2F.env?sig=x").status_code == 404


# ---------------- forgot / reset password ----------------
def test_forgot_password_sends_a_working_link(api, outbox):
    """TC-RESET-01 A registered email gets a reset link; it sets a new password and signs out old sessions."""
    old_token = register(api).json()["access_token"]
    r = api.post("/auth/forgot-password", json={"email": "Ayesha@example.com"})
    assert r.status_code == 200 and len(outbox) == 1
    mail = outbox[0]
    assert mail["to"] == "ayesha@example.com" and "/auth/reset-password?token=" in mail["text"]
    token = link_token(mail["text"])

    page = api.get(f"/auth/reset-password?token={token}")
    assert page.status_code == 200 and "Choose a new password" in page.text

    r = api.post("/auth/reset-password", json={"token": token, "new_password": "NewLook2026",
                                                "confirm_password": "NewLook2026"})
    assert r.status_code == 200
    assert login(api, password=GOOD).status_code == 401
    assert login(api, password="NewLook2026").status_code == 200
    assert api.get("/auth/me", headers=bearer(old_token)).status_code == 401


def test_forgot_password_unknown_email(api, outbox):
    """TC-RESET-02 An unknown email gets the same answer and no email is sent."""
    register(api)
    r = api.post("/auth/forgot-password", json={"email": "nobody@example.com"})
    assert r.status_code == 200 and r.json()["message"] == auth.GENERIC_FORGOT and outbox == []


def test_reset_token_single_use(api, outbox):
    """TC-RESET-03 A reset link works only once."""
    register(api)
    api.post("/auth/forgot-password", json={"email": "ayesha@example.com"})
    token = link_token(outbox[0]["text"])
    body = {"token": token, "new_password": "NewLook2026", "confirm_password": "NewLook2026"}
    assert api.post("/auth/reset-password", json=body).status_code == 200
    assert api.post("/auth/reset-password", json={**body, "new_password": "Again2026x",
                                                  "confirm_password": "Again2026x"}).status_code == 400
    assert "Link expired" in api.get(f"/auth/reset-password?token={token}").text


def test_reset_token_expires(api, outbox):
    """TC-RESET-04 An expired reset link is refused."""
    register(api)
    api.post("/auth/forgot-password", json={"email": "ayesha@example.com"})
    token = link_token(outbox[0]["text"])
    with SessionLocal() as db:
        record = db.scalar(select(PasswordResetToken))
        record.expires_at = datetime.now(timezone.utc) - timedelta(seconds=1)
        db.commit()
    r = api.post("/auth/reset-password", json={"token": token, "new_password": "NewLook2026",
                                                "confirm_password": "NewLook2026"})
    assert r.status_code == 400 and "expired" in r.json()["detail"]


def test_new_reset_link_retires_the_old_one(api, outbox):
    """TC-RESET-05 Requesting a second link invalidates the first."""
    register(api)
    api.post("/auth/forgot-password", json={"email": "ayesha@example.com"})
    api.post("/auth/forgot-password", json={"email": "ayesha@example.com"})
    first, second = link_token(outbox[0]["text"]), link_token(outbox[1]["text"])
    body = {"new_password": "NewLook2026", "confirm_password": "NewLook2026"}
    assert api.post("/auth/reset-password", json={"token": first, **body}).status_code == 400
    assert api.post("/auth/reset-password", json={"token": second, **body}).status_code == 200


def test_reset_validates_new_password(api, outbox):
    """TC-RESET-06 The new password must follow the rules and match its confirmation."""
    register(api)
    api.post("/auth/forgot-password", json={"email": "ayesha@example.com"})
    token = link_token(outbox[0]["text"])
    weak = api.post("/auth/reset-password", json={"token": token, "new_password": "short1", "confirm_password": "short1"})
    mismatch = api.post("/auth/reset-password", json={"token": token, "new_password": "NewLook2026",
                                                       "confirm_password": "NewLook2027"})
    assert weak.status_code == 422 and mismatch.status_code == 422
    assert login(api).status_code == 200  # unchanged


def test_reset_with_made_up_token(api):
    """TC-RESET-07 A random token is refused, and the page escapes whatever is in the link."""
    body = {"token": "x" * 43, "new_password": "NewLook2026", "confirm_password": "NewLook2026"}
    assert api.post("/auth/reset-password", json=body).status_code == 400
    page = api.get("/auth/reset-password?token=</script><script>alert(1)</script>").text
    assert "<script>alert(1)" not in page and "Link expired" in page


def test_forgot_password_rate_limited(api, outbox):
    """TC-SEC-03 At most three reset emails per address per 15 minutes."""
    register(api)
    for _ in range(3):
        assert api.post("/auth/forgot-password", json={"email": "ayesha@example.com"}).status_code == 200
    assert api.post("/auth/forgot-password", json={"email": "ayesha@example.com"}).status_code == 429
    assert len(outbox) == 3


def test_email_failure_is_reported_without_details(api, monkeypatch):
    """TC-MAIL-01 If the mail server fails, the user gets a clear message and no internals."""
    def broken(*args, **kwargs):
        raise mailer.EmailError("SMTP 535 bad credentials for secret-user")
    monkeypatch.setattr(auth, "send_email", broken)
    register(api)
    r = api.post("/auth/forgot-password", json={"email": "ayesha@example.com"})
    assert r.status_code == 503 and "secret" not in r.text and "535" not in r.text


def test_mailer_uses_smtp_when_configured(monkeypatch):
    """TC-MAIL-02 With SMTP settings, the mailer logs in over TLS and sends the message."""
    calls = {}

    class FakeSMTP:
        def __init__(self, host, port, timeout):
            calls["server"] = (host, port)
        def __enter__(self): return self
        def __exit__(self, *a): return False
        def starttls(self, context): calls["tls"] = True
        def login(self, user, password): calls["login"] = user
        def send_message(self, message): calls["to"] = message["To"]

    monkeypatch.setenv("SMTP_HOST", "smtp.example.com")
    monkeypatch.setenv("SMTP_PORT", "587")
    monkeypatch.setenv("SMTP_USERNAME", "sender@example.com")
    monkeypatch.setenv("SMTP_PASSWORD", "app-password")
    monkeypatch.setattr(smtplib, "SMTP", FakeSMTP)
    assert mailer.send_email("ayesha@example.com", "Hi", "Body") == "smtp"
    assert calls == {"server": ("smtp.example.com", 587), "tls": True,
                     "login": "sender@example.com", "to": "ayesha@example.com"}


def test_mailer_outbox_when_not_configured(monkeypatch, tmp_path):
    """TC-MAIL-03 Without SMTP settings the email is saved to the outbox (not delivered)."""
    monkeypatch.delenv("SMTP_HOST", raising=False)
    monkeypatch.setattr(mailer, "OUTBOX", tmp_path)
    assert mailer.send_email("ayesha@example.com", "Hi", "Body text") == "outbox"
    saved = list(tmp_path.iterdir())
    assert len(saved) == 1 and b"Body text" in saved[0].read_bytes()


# ---------------- profile, names, wear log, planner ----------------
def test_profile_preferences_persist(api):
    """TC-DATA-01 Preferences and learnt taste are saved on the account and come back after signing in again."""
    c = signed_in()
    prefs = {"favouriteMoods": ["desi"], "lovedColours": ["maroon"], "notifyPlanner": True}
    r = c.patch("/auth/me", json={"name": "Ayesha K", "preferences": prefs, "taste": {"moods": {"desi": 1.5}}})
    assert r.status_code == 200
    token = login(api).json()["access_token"]
    me = api.get("/auth/me", headers=bearer(token)).json()
    assert me["name"] == "Ayesha K" and me["preferences"] == prefs and me["taste"]["moods"]["desi"] == 1.5
    assert c.patch("/auth/me", json={"preferences": {"x": "y" * 20_000}}).status_code == 422


def test_item_and_look_names(api):
    """TC-DATA-02 Items and saved looks can be named and renamed; bad names are refused."""
    c = signed_in()
    item = upload(c, "jeans", "navy", "neutral", "denim")
    r = c.patch(f"/items/{item['id']}", json={"name": "  favourite   blue jeans "})
    assert r.json()["name"] == "favourite blue jeans"
    assert c.patch(f"/items/{item['id']}", json={"name": "x" * 81}).status_code == 422
    assert c.patch(f"/items/{item['id']}", json={"name": "<b>hi</b>"}).status_code == 422
    look = c.post("/saved-outfits", json={"name": "Campus day", "mood": "modern", "item_ids": [item["id"]]}).json()
    assert look["name"] == "Campus day"
    assert c.patch(f"/saved-outfits/{look['id']}", json={"name": "Friday fit"}).json()["name"] == "Friday fit"
    assert c.get("/items?q=favourite").json()[0]["id"] == item["id"]
    assert c.get("/items?q=nothing-like-this").json() == []


def test_wear_log(api):
    """TC-DATA-03 'Wore it today' records the date; future dates are refused."""
    c = signed_in()
    item = upload(c, "kurta")
    r = c.post("/items/wear", json={"item_ids": [item["id"], item["id"]]})
    assert r.status_code == 200 and r.json()[0]["last_worn"] == date.today().isoformat()
    assert c.get(f"/items/{item['id']}").json()["last_worn"] == date.today().isoformat()
    assert c.post("/items/wear", json={"item_ids": [item["id"]],
                                       "day": (date.today() + timedelta(days=5)).isoformat()}).status_code == 400
    assert c.post("/items/wear", json={"item_ids": []}).status_code == 422
    assert c.delete("/wear-log").status_code == 204
    assert c.get(f"/items/{item['id']}").json()["last_worn"] is None


def test_planner(api):
    """TC-DATA-04 Plan, replace and clear a day's look; deleting the look clears its plans."""
    c = signed_in()
    top, bottom = upload(c, "kurta"), upload(c, "shalwar", "off-white", "neutral", "cotton")
    look1 = c.post("/saved-outfits", json={"name": "One", "mood": "desi", "item_ids": [top["id"], bottom["id"]]}).json()
    look2 = c.post("/saved-outfits", json={"name": "Two", "mood": "desi", "item_ids": [top["id"]]}).json()
    today = date.today()
    assert c.put(f"/planner/{today}", json={"saved_outfit_id": look1["id"]}).status_code == 200
    assert c.put(f"/planner/{today}", json={"saved_outfit_id": look2["id"]}).json()["outfit"]["name"] == "Two"
    plans = c.get(f"/planner?start={today}&end={today}").json()
    assert len(plans) == 1 and plans[0]["outfit"]["id"] == look2["id"]
    assert c.get(f"/planner?start={today}&end={today - timedelta(days=1)}").status_code == 400
    assert c.put(f"/planner/{today}", json={"saved_outfit_id": 9999}).status_code == 404
    assert c.put("/planner/not-a-date", json={"saved_outfit_id": look1["id"]}).status_code == 422
    c.delete(f"/saved-outfits/{look2['id']}")
    assert c.get(f"/planner?start={today}&end={today}").json() == []
    c.put(f"/planner/{today}", json={"saved_outfit_id": look1["id"]})
    assert c.delete(f"/planner/{today}").status_code == 204
    assert c.delete(f"/planner/{today}").status_code == 404


def test_data_persists_across_restarts(api):
    """TC-DATA-05 Data is in the database, so a brand-new app instance still sees it after signing in."""
    c = signed_in()
    item = upload(c, "kurta")
    c.patch(f"/items/{item['id']}", json={"name": "Eid kurta"})
    c.post("/auth/logout")
    engine.dispose()  # drop every pooled connection, as a server restart would
    fresh = TestClient(main.app)
    token = fresh.post("/auth/login", json={"email": "ayesha@example.com", "password": GOOD}).json()["access_token"]
    items = fresh.get("/items", headers=bearer(token)).json()
    assert [i["name"] for i in items] == ["Eid kurta"]


def test_upload_requires_login_and_valid_image(api):
    """TC-API-01 Uploads need a login, and only real JPG/PNG/WEBP images are accepted."""
    files = {"file": ("photo.jpg", jpeg(), "image/jpeg")}
    assert api.post("/items", files=files).status_code == 401
    c = signed_in()
    assert c.post("/items", files={"file": ("x.jpg", b"\xff\xd8 not really", "image/jpeg")}).status_code == 400


def test_errors_hide_internals(api, monkeypatch):
    """TC-SEC-04 Unexpected server errors return a plain message, never a stack trace."""
    c = signed_in()
    def boom(*a, **k):
        raise RuntimeError("database password is hunter2")
    monkeypatch.setattr(main, "_user_items", boom)
    r = TestClient(main.app, raise_server_exceptions=False).get("/items", headers=c.headers)
    assert r.status_code == 500 and "hunter2" not in r.text and "Traceback" not in r.text


def test_cors_allows_only_configured_origins(api):
    """TC-SEC-05 The web app's origin may call the API; other sites may not."""
    ok = api.options("/items", headers={"Origin": "http://localhost:8090", "Access-Control-Request-Method": "GET"})
    bad = api.options("/items", headers={"Origin": "https://evil.example", "Access-Control-Request-Method": "GET"})
    assert ok.headers.get("access-control-allow-origin") == "http://localhost:8090"
    assert "access-control-allow-origin" not in bad.headers

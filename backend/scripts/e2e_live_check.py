"""End-to-end check against the RUNNING backend + real PostgreSQL + real AI model.

    venv\\Scripts\\python.exe -m scripts.e2e_live_check [http://localhost:8000]

Creates two throwaway accounts (e2e.a / e2e.b @example.com), exercises every feature,
prints PASS/FAIL per check, then deletes those two accounts and their data.
The password-reset email is read from backend/outbox/ when SMTP is not configured.
"""
import sys
import time
from pathlib import Path

import httpx

BASE = (sys.argv[1] if len(sys.argv) > 1 else "http://localhost:8000").rstrip("/")
PHOTOS = Path(__file__).resolve().parents[2] / "mobile" / "assets" / "images" / "demo"
OUTBOX = Path(__file__).resolve().parents[1] / "outbox"
PW, NEW_PW = "Wardrobe123", "NewLook2026"
results: list[tuple[str, bool, str]] = []


def check(name: str, ok: bool, detail: str = "") -> None:
    results.append((name, ok, detail))
    print(f"{'PASS' if ok else 'FAIL'}  {name}{'  - ' + detail if detail and not ok else ''}")


def account(c: httpx.Client, email: str, name: str) -> dict:
    r = c.post("/auth/register", json={"name": name, "email": email, "password": PW, "confirm_password": PW})
    if r.status_code == 409:  # left over from an interrupted run
        r = c.post("/auth/login", json={"email": email, "password": PW})
    r.raise_for_status()
    return {"Authorization": f"Bearer {r.json()['access_token']}"}


def main() -> int:
    c = httpx.Client(base_url=BASE, timeout=180)
    for _ in range(90):  # the model takes a while to load after a server (re)start
        if c.get("/status").json().get("tagger_ready"):
            break
        time.sleep(2)
    check("server reachable, AI model ready", c.get("/status").json().get("tagger_ready") is True)

    a = account(c, "e2e.a@example.com", "E2E Alpha")
    b = account(c, "e2e.b@example.com", "E2E Beta")
    check("duplicate sign-up refused", c.post("/auth/register", json={
        "name": "X", "email": "E2E.A@example.com", "password": PW, "confirm_password": PW}).status_code == 409)
    check("wrong password refused", c.post("/auth/login", json={"email": "e2e.a@example.com", "password": "Nope12345"}).status_code == 401)
    check("unknown account refused", c.post("/auth/login", json={"email": "e2e.nobody@example.com", "password": PW}).status_code == 404)
    check("no token -> 401", c.get("/items").status_code == 401)

    # Real uploads through the real AI tagger.
    uploaded = {}
    for photo in sorted(PHOTOS.glob("*.jpg")):
        r = c.post("/items", headers=a, files={"file": (photo.name, photo.read_bytes(), "image/jpeg")})
        ok = r.status_code == 201 and r.json()["category"] is not None
        uploaded[photo.stem] = r.json() if ok else None
        check(f"upload + AI tag {photo.name}", ok,
              r.text[:120] if not ok else "")
        if ok:
            j = r.json()
            print(f"      -> {j['category']} ({j['confidence']:.0%}), {j['colour']}, {j['material']}, moods {j['mood_tags']}")
    items = [v for v in uploaded.values() if v]
    check("photo served via signed link", bool(items) and c.get(items[0]["image_url"]).status_code == 200)
    check("photo refused without signature", bool(items) and c.get(items[0]["image_url"].split("?")[0]).status_code == 404)

    first = items[0]
    check("rename item", c.patch(f"/items/{first['id']}", headers=a, json={"name": "E2E favourite"}).json()["name"] == "E2E favourite")
    check("search by name", [i["id"] for i in c.get("/items?q=favourite", headers=a).json()] == [first["id"]])

    r = c.get("/outfit?mood=cutesy", headers=a).json()
    check("StyleSense returns outfits from own closet", len(r["outfits"]) > 0, r.get("message") or "")
    look_ids = [i["id"] for i in r["outfits"][0]["items"].values()] if r["outfits"] else [first["id"]]
    saved = c.post("/saved-outfits", headers=a, json={"name": "E2E look", "mood": "cutesy", "item_ids": look_ids}).json()
    check("save named look", saved.get("name") == "E2E look")
    check("plan look for today", c.put(f"/planner/{time.strftime('%Y-%m-%d')}", headers=a,
                                       json={"saved_outfit_id": saved["id"]}).status_code == 200)
    check("wore it today", c.post("/items/wear", headers=a, json={"item_ids": look_ids}).json()[0]["last_worn"] is not None)
    c.patch("/auth/me", headers=a, json={"preferences": {"favouriteMoods": ["cutesy"]}, "taste": {"moods": {"cutesy": 0.5}}})

    # Isolation between users.
    check("other user sees no items", c.get("/items", headers=b).json() == [])
    check("other user can't open the item", c.get(f"/items/{first['id']}", headers=b).status_code == 404)
    check("other user can't delete the look", c.delete(f"/saved-outfits/{saved['id']}", headers=b).status_code == 404)
    check("other user sees no plans", c.get("/planner", headers=b).json() == [])

    # Persistence: sign out (token revoked), sign back in, everything is still there.
    c.post("/auth/logout", headers=a)
    check("token revoked after sign out", c.get("/items", headers=a).status_code == 401)
    a = account(c, "e2e.a@example.com", "E2E Alpha")
    me = c.get("/auth/me", headers=a).json()
    check("data persists after sign out / in",
          len(c.get("/items", headers=a).json()) == len(items)
          and c.get("/saved-outfits", headers=a).json()[0]["name"] == "E2E look"
          and len(c.get("/planner", headers=a).json()) == 1
          and me["preferences"] == {"favouriteMoods": ["cutesy"]} and me["taste"] == {"moods": {"cutesy": 0.5}})

    # Password reset through the real endpoint and the emailed link.
    before = set(OUTBOX.glob("*.eml")) if OUTBOX.exists() else set()
    r = c.post("/auth/forgot-password", json={"email": "e2e.a@example.com"})
    check("forgot-password accepted", r.status_code == 200, r.text[:120])
    new_mail = sorted(set(OUTBOX.glob("*.eml")) - before) if OUTBOX.exists() else []
    if new_mail:
        raw = new_mail[-1].read_text(errors="ignore").replace("=\n", "").replace("=3D", "=")
        token = raw.split("token=")[1].split()[0].split('"')[0].split("<")[0]
        check("reset page opens from link", "Choose a new password" in c.get(f"/auth/reset-password?token={token}").text)
        r = c.post("/auth/reset-password", json={"token": token, "new_password": NEW_PW, "confirm_password": NEW_PW})
        check("reset password", r.status_code == 200, r.text[:120])
        check("old password refused after reset", c.post("/auth/login", json={"email": "e2e.a@example.com", "password": PW}).status_code == 401)
        check("new password works", c.post("/auth/login", json={"email": "e2e.a@example.com", "password": NEW_PW}).status_code == 200)
        check("reset link can't be reused", c.post("/auth/reset-password", json={
            "token": token, "new_password": "Third2026x", "confirm_password": "Third2026x"}).status_code == 400)
        new_mail[-1].unlink()
    else:
        print("INFO  SMTP is configured: check the inbox of e2e.a@example.com instead (example.com can't receive mail)")

    # Clean up the two throwaway accounts (cascade removes their items, looks, plans, wear log).
    from sqlalchemy import delete, select
    from app.database import SessionLocal
    from app.main import UPLOAD_DIR
    from app.models import Item, User
    with SessionLocal() as db:
        ids = list(db.scalars(select(User.id).where(User.email.in_(["e2e.a@example.com", "e2e.b@example.com"]))))
        for item in db.scalars(select(Item).where(Item.user_id.in_(ids))):
            (UPLOAD_DIR / item.image_path).unlink(missing_ok=True)
        db.execute(delete(User).where(User.id.in_(ids)))
        db.commit()

    passed = sum(ok for _, ok, _ in results)
    print(f"\n{passed}/{len(results)} checks passed")
    return 0 if passed == len(results) else 1


if __name__ == "__main__":
    sys.exit(main())

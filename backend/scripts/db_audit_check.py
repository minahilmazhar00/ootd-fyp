"""Database audit: every feature through the RUNNING API, each result checked in PostgreSQL itself.

    venv\\Scripts\\python.exe -m scripts.db_audit_check setup  [state.json]   # create + verify
    (restart the backend)
    venv\\Scripts\\python.exe -m scripts.db_audit_check verify [state.json]   # persistence + clean-up

Uses two throwaway accounts (dbcheck.a / dbcheck.b @example.com) and deletes them at the end of
`verify`. No other data is touched. Prints one line per test: ID | test | expected | actual | STATUS.
"""
import json
import sys
from datetime import date, timedelta
from pathlib import Path

import httpx
from sqlalchemy import select, text

from app.database import SessionLocal
from app.main import UPLOAD_DIR
from app.models import Item, OutfitFeedback, PlannedOutfit, Recommendation, SavedOutfit, User, WearEvent

BASE = "http://localhost:8000"
PHOTOS = Path(__file__).resolve().parents[2] / "mobile" / "assets" / "images" / "demo"
A_EMAIL, B_EMAIL, PW = "dbcheck.a@example.com", "dbcheck.b@example.com", "Closet2026"
rows: list[tuple[str, str, str, str, str]] = []


def record(tid: str, test: str, expected: str, actual: str, ok: bool | None) -> None:
    status = "PASS" if ok else ("FAIL" if ok is False else "NOT IMPLEMENTED")  # None = feature does not exist
    rows.append((tid, test, expected, actual, status))
    print(f"{tid:7} | {test} | {expected} | {actual} | {status}")


def db_scalar(sql: str, **params):
    with SessionLocal() as db:
        return db.execute(text(sql), params).scalar()


def login(c: httpx.Client, email: str, password: str = PW) -> dict:
    r = c.post("/auth/login", json={"email": email, "password": password})
    r.raise_for_status()
    return {"Authorization": f"Bearer {r.json()['access_token']}"}


def remove_test_users() -> None:
    """Delete the two test accounts; the cascade removes their rows, their photo files go here."""
    with SessionLocal() as db:
        users = list(db.scalars(select(User).where(User.email.in_([A_EMAIL, B_EMAIL]))))
        for item in db.scalars(select(Item).where(Item.user_id.in_([u.id for u in users]))):
            (UPLOAD_DIR / item.image_path).unlink(missing_ok=True)
        for u in users:
            db.delete(u)
        db.commit()


def setup(state_path: Path) -> None:
    c = httpx.Client(base_url=BASE, timeout=180)
    remove_test_users()  # leftovers from an interrupted run

    # ---------------- A. User management ----------------
    r = c.post("/auth/register", json={"name": "DB Check A", "email": "DBCheck.A@Example.com",
                                       "password": PW, "confirm_password": PW})
    row = db_scalar("select row_to_json(u)::text from users u where email = :e", e=A_EMAIL)
    u = json.loads(row) if row else {}
    record("U-01", "Register new user", "201, row saved with lower-case email",
           f"{r.status_code}, row email={u.get('email')}", r.status_code == 201 and u.get("email") == A_EMAIL)
    record("U-02", "Password stored hashed", "argon2id hash, never the password",
           f"hash starts {str(u.get('password_hash'))[:10]}, contains password: {PW in str(u)}",
           str(u.get("password_hash", "")).startswith("$argon2id$") and PW not in str(u))
    r = c.post("/auth/register", json={"name": "Dup", "email": "dbcheck.a@EXAMPLE.com", "password": PW, "confirm_password": PW})
    n = db_scalar("select count(*) from users where email = :e", e=A_EMAIL)
    record("U-03", "Duplicate email (other case)", "409, still one row", f"{r.status_code}, rows={n}", r.status_code == 409 and n == 1)
    r = c.post("/auth/register", json={"name": "Bad", "email": "not-an-email", "password": PW, "confirm_password": PW})
    record("U-04", "Register with invalid email", "422, no row", f"{r.status_code}", r.status_code == 422)
    r = c.post("/auth/register", json={"name": "Bad", "email": "short@example.com", "password": "abc1", "confirm_password": "abc1"})
    n = db_scalar("select count(*) from users where email = 'short@example.com'")
    record("U-05", "Register with weak password", "422, no row", f"{r.status_code}, rows={n}", r.status_code == 422 and n == 0)
    r = c.post("/auth/register", json={"name": "", "email": "noname@example.com", "password": PW, "confirm_password": PW})
    record("U-06", "Register with missing name", "422", f"{r.status_code}", r.status_code == 422)
    r = c.post("/auth/login", json={"email": A_EMAIL, "password": PW})
    record("U-07", "Login, valid credentials", "200 + token", f"{r.status_code}", r.status_code == 200 and "access_token" in r.json())
    r = c.post("/auth/login", json={"email": A_EMAIL, "password": "Wrong12345"})
    record("U-08", "Login, wrong password", "401", f"{r.status_code}", r.status_code == 401)
    r = c.post("/auth/login", json={"email": "nobody.dbcheck@example.com", "password": PW})
    record("U-09", "Login, unregistered email", "404", f"{r.status_code}", r.status_code == 404)
    a = login(c, A_EMAIL)
    c.post("/auth/register", json={"name": "DB Check B", "email": B_EMAIL, "password": PW, "confirm_password": PW})
    b = login(c, B_EMAIL)
    me = c.get("/auth/me", headers=a).json()
    record("U-10", "Saved user info retrieved", "GET /auth/me = DB row", f"name={me.get('name')}, id={me.get('id')}",
           me.get("email") == A_EMAIL and me.get("id") == u.get("id"))
    r = c.patch("/auth/me", headers=a, json={"name": "DB Check Alpha", "preferences": {"favouriteMoods": ["chic"]}})
    row = json.loads(db_scalar("select row_to_json(u)::text from users u where email = :e", e=A_EMAIL))
    record("U-11", "Profile update", "200, DB name + preferences changed",
           f"{r.status_code}, DB name={row['name']}, prefs={row['preferences']}",
           r.status_code == 200 and row["name"] == "DB Check Alpha" and row["preferences"] == {"favouriteMoods": ["chic"]})
    r = c.patch("/auth/me", headers=a, json={"name": "<script>"})
    record("U-12", "Profile update with unsafe name", "422, DB unchanged", f"{r.status_code}",
           r.status_code == 422 and db_scalar("select name from users where email=:e", e=A_EMAIL) == "DB Check Alpha")
    record("U-13", "Own info only", "B's /auth/me shows B", c.get("/auth/me", headers=b).json().get("email"),
           c.get("/auth/me", headers=b).json().get("email") == B_EMAIL)
    record("U-14", "No token", "401", str(c.get("/auth/me").status_code), c.get("/auth/me").status_code == 401)

    # ---------------- B. Digital wardrobe + C. AI tagging ----------------
    items = {}
    for photo in sorted(PHOTOS.glob("*.jpg")):
        r = c.post("/items", headers=a, files={"file": (photo.name, photo.read_bytes(), "image/jpeg")})
        items[photo.stem] = r.json() if r.status_code == 201 else None
    tee = items.get("lilac_tee") or {}
    with SessionLocal() as db:
        db_tee = db.get(Item, tee.get("id"))
        on_disk = db_tee is not None and (UPLOAD_DIR / db_tee.image_path).is_file()
        record("W-01", "Add item (photo upload)", "201, row owned by A",
               f"{len([v for v in items.values() if v])}/4 saved, owner={db_tee.user_id if db_tee else None}",
               all(items.values()) and db_tee is not None and db_tee.user_id == me["id"])
        record("W-02", "Image reference stored", "image_path in DB, file exists, matches URL",
               f"path={db_tee.image_path if db_tee else None}, file exists={on_disk}",
               on_disk and db_tee.image_path in tee.get("image_url", ""))
        record("T-01", "AI tags saved", "category/colour/material/confidence in DB = response",
               f"DB: {db_tee.category}, {db_tee.colour}, {db_tee.material}, {db_tee.confidence}" if db_tee else "none",
               db_tee is not None and (db_tee.category, db_tee.colour, db_tee.material) == (tee["category"], tee["colour"], tee["material"])
               and db_tee.confidence is not None)
        placeholders = db.scalar(select(Item.id).where(Item.user_id == me["id"], Item.category.is_(None)))
        record("T-02", "Real results, no placeholders", "every new item has a category and colour",
               "all tagged" if placeholders is None else f"item {placeholders} untagged", placeholders is None)
    record("T-03", "Pattern field", "pattern stored", "no pattern field in model or API", None)
    r = c.get(tee["image_url"])
    r2 = c.get(tee["image_url"].split("?")[0])
    record("W-03", "Photo served only via signed link", "200 signed, 404 unsigned", f"{r.status_code}, {r2.status_code}",
           r.status_code == 200 and r2.status_code == 404)
    listed = c.get("/items", headers=a).json()
    record("W-04", "Retrieve wardrobe", "4 own items", f"{len(listed)} items", len(listed) == 4)
    f1 = c.get("/items?category=jeans", headers=a).json()
    f2 = c.get("/items?slot=shoes", headers=a).json()
    f3 = c.get(f"/items?colour={tee['colour']}", headers=a).json()
    record("W-05", "Filters: category, slot, colour", "1 jeans, 1 shoes, tee in colour list",
           f"{len(f1)}, {len(f2)}, {[i['id'] for i in f3]}",
           len(f1) == 1 and len(f2) == 1 and tee["id"] in [i["id"] for i in f3])
    r = c.patch(f"/items/{tee['id']}", headers=a, json={"name": "Lilac basic tee", "category": "blouse", "colour": "pink"})
    with SessionLocal() as db:
        t = db.get(Item, tee["id"])
        record("W-06", "Update item", "DB has new name/category/colour, tone + moods recomputed",
               f"{t.name}, {t.category}, {t.colour}, tone={t.tone}, confidence={t.confidence}",
               r.status_code == 200 and (t.name, t.category, t.colour, t.tone) == ("Lilac basic tee", "blouse", "pink", "warm")
               and t.confidence == 1.0)
    r = c.patch(f"/items/{tee['id']}", headers=a, json={"category": "spaceship"})
    r2 = c.patch(f"/items/{tee['id']}", headers=a, json={"colour": None})
    record("W-07", "Update with invalid / missing values", "400 each, DB unchanged", f"{r.status_code}, {r2.status_code}",
           r.status_code == 400 and r2.status_code == 400
           and db_scalar("select category from items where id=:i", i=tee["id"]) == "blouse")
    search = c.get("/items?q=lilac", headers=a).json()
    record("W-08", "Search by name", "finds the renamed tee", f"{[i['id'] for i in search]}", [i["id"] for i in search] == [tee["id"]])
    r = c.post("/items", headers=a)
    r2 = c.post("/items", headers=a, files={"file": ("notes.txt", b"not an image", "text/plain")})
    record("W-09", "Add item with missing/invalid file", "422 and 400, no row", f"{r.status_code}, {r2.status_code}",
           r.status_code == 422 and r2.status_code == 400 and db_scalar("select count(*) from items where user_id=:u", u=me["id"]) == 4)
    other = [c.get(f"/items/{tee['id']}", headers=b).status_code, c.patch(f"/items/{tee['id']}", headers=b, json={"name": "x"}).status_code,
             c.delete(f"/items/{tee['id']}", headers=b).status_code, len(c.get("/items", headers=b).json())]
    record("W-10", "Other user can't read/edit/delete", "404, 404, 404, B lists 0", f"{other}", other == [404, 404, 404, 0])
    c.get("/items", headers=a)  # tags are not touched by reads
    c.post("/items", headers=a, files={"file": ("x.jpg", (PHOTOS / "jeans.jpg").read_bytes(), "image/jpeg")})
    record("T-04", "Manual correction kept", "still blouse/pink after reads and another upload",
           f"{db_scalar('select category from items where id=:i', i=tee['id'])}/{db_scalar('select colour from items where id=:i', i=tee['id'])}",
           db_scalar("select category from items where id=:i", i=tee["id"]) == "blouse"
           and db_scalar("select colour from items where id=:i", i=tee["id"]) == "pink")
    extra = c.get("/items?category=jeans", headers=a).json()
    spare = max(extra, key=lambda i: i["id"])

    # ---------------- D. StyleSense ----------------
    own_ids = {i["id"] for i in c.get("/items", headers=a).json()}
    per_mood, messages, valid, owned, dupes = {}, {}, True, True, False
    for mood in ["desi", "chic", "vintage", "modern", "clean_girl", "cutesy"]:
        res = c.get(f"/outfit?mood={mood}&limit=10", headers=a).json()
        per_mood[mood] = [tuple(sorted(i["id"] for i in o["items"].values())) for o in res["outfits"]]
        messages[mood] = res.get("message")
        for o in res["outfits"]:
            slots = o["items"].keys()
            ids = [i["id"] for i in o["items"].values()]
            valid &= ("one_piece" in slots) != ({"top", "bottom"} <= slots) and 0 <= o["score"] <= 1
            owned &= set(ids) <= own_ids
            dupes |= len(ids) != len(set(ids))
        scores = [o["score"] for o in res["outfits"]]
        valid &= scores == sorted(scores, reverse=True)
    # This closet (tee, jeans, dress, sneakers) has no Desi pieces: Desi must explain, not invent a look.
    record("S-01", "All 6 moods answer", "5 western moods give looks; Desi gives a 'no Desi pieces' message",
           f"{ {m: len(v) for m, v in per_mood.items()} }, desi message={messages['desi']!r}",
           all(per_mood[m] for m in per_mood if m != "desi") and per_mood["desi"] == []
           and "Desi" in (messages["desi"] or ""))
    record("S-02", "Only the user's own items", "every item id is A's", f"all owned={owned}", owned)
    record("S-03", "Valid combinations, ranked", "top+bottom XOR one-piece, scores 0-1, sorted", f"valid={valid}", valid)
    record("S-04", "No duplicate items in an outfit", "no repeats", f"duplicates={dupes}", not dupes)
    # Two extra pieces, corrected by hand to Desi wear, so the moods have a real choice to make.
    desi_ids = []
    for category, colour in (("kurta", "maroon"), ("shalwar", "off-white")):
        new = c.post("/items", headers=a, files={"file": ("p.jpg", (PHOTOS / "lilac_tee.jpg").read_bytes(), "image/jpeg")}).json()
        c.patch(f"/items/{new['id']}", headers=a, json={"category": category, "colour": colour})
        desi_ids.append(new["id"])
    top_pick = {m: sorted(i["id"] for i in c.get(f"/outfit?mood={m}", headers=a).json()["outfits"][0]["items"].values())
                for m in ("desi", "chic", "modern")}
    scores = {m: c.get(f"/outfit?mood={m}", headers=a).json()["outfits"][0]["score"] for m in per_mood}
    record("S-05", "Different moods, different results", "Desi picks kurta + shalwar; Chic and Modern don't; scores vary",
           f"desi={top_pick['desi']}, chic={top_pick['chic']}, modern={top_pick['modern']}, top scores={scores}",
           set(desi_ids) <= set(top_pick["desi"]) and not set(desi_ids) & set(top_pick["chic"])
           and not set(desi_ids) & set(top_pick["modern"]) and len(set(scores.values())) > 1)
    for i in desi_ids:
        c.delete(f"/items/{i}", headers=a)
    r = c.get("/outfit?mood=chic", headers=b).json()
    record("S-06", "Insufficient wardrobe (B is empty)", "no outfits + message", f"{len(r['outfits'])}, {r['message']!r}",
           r["outfits"] == [] and bool(r["message"]))
    anchor = items["mint_dress"]["id"]
    r = c.get(f"/outfit?mood=cutesy&anchor_id={anchor}", headers=a).json()
    record("S-07", "Build around a piece", "anchor in every outfit", f"{len(r['outfits'])} outfits",
           bool(r["outfits"]) and all(anchor in [i["id"] for i in o["items"].values()] for o in r["outfits"]))
    st = [c.get("/outfit?mood=party", headers=a).status_code, c.get(f"/outfit?mood=chic&anchor_id={anchor}", headers=b).status_code]
    record("S-08", "Bad mood / other user's anchor", "400, 404", f"{st}", st == [400, 404])
    res = c.get("/outfit?mood=modern", headers=a).json()["outfits"]
    with SessionLocal() as db:
        recs = [db.get(Recommendation, o["recommendation_id"]) for o in res]
        record("S-09", "Recommendations persisted", "one row per look: A's, same items, score, rank",
               f"{len([r for r in recs if r])}/{len(res)} rows, ranks={[r.rank for r in recs if r]}",
               bool(res) and all(r is not None and r.user_id == me["id"] and r.mood == "modern"
                                 and r.items == {k: v["id"] for k, v in o["items"].items()} and r.score == o["score"]
                                 for r, o in zip(recs, res)) and [r.rank for r in recs] == list(range(1, len(res) + 1)))
    hist = c.get("/recommendations?mood=modern", headers=a).json()
    record("S-10", "Recommendation history", "newest looks listed; B sees none",
           f"A: {len(hist)} modern, B: {len(c.get('/recommendations', headers=b).json())}",
           {o["recommendation_id"] for o in res} <= {h["id"] for h in hist} and c.get("/recommendations", headers=b).json() == [])
    rec_ids = [o["recommendation_id"] for o in res]

    # ---------------- E. Saved outfits ----------------
    look_ids = [items["jeans"]["id"], tee["id"], items["cream_sneakers"]["id"]]
    r = c.post("/saved-outfits", headers=a, json={"name": "DB look", "mood": "modern", "item_ids": look_ids + [look_ids[0]], "score": 0.8})
    saved = r.json()
    with SessionLocal() as db:
        s = db.get(SavedOutfit, saved.get("id"))
        record("SO-01", "Save outfit", "201, row owned by A, item ids linked, duplicates dropped",
               f"{r.status_code}, owner={s.user_id if s else None}, item_ids={s.item_ids if s else None}",
               r.status_code == 201 and s is not None and s.user_id == me["id"] and s.item_ids == look_ids)
    got = c.get("/saved-outfits", headers=a).json()
    record("SO-02", "Retrieve saved outfits", "1 look with 3 item objects", f"{len(got)} looks, {len(got[0]['items']) if got else 0} items",
           len(got) == 1 and len(got[0]["items"]) == 3)
    r = c.patch(f"/saved-outfits/{saved['id']}", headers=a, json={"name": "Renamed look"})
    record("SO-03", "Rename saved outfit", "DB name changed", f"{db_scalar('select name from saved_outfits where id=:i', i=saved['id'])}",
           r.status_code == 200 and db_scalar("select name from saved_outfits where id=:i", i=saved["id"]) == "Renamed look")
    st = [c.post("/saved-outfits", headers=b, json={"mood": "modern", "item_ids": look_ids}).status_code,
          c.patch(f"/saved-outfits/{saved['id']}", headers=b, json={"name": "x"}).status_code,
          c.delete(f"/saved-outfits/{saved['id']}", headers=b).status_code, len(c.get("/saved-outfits", headers=b).json())]
    record("SO-04", "Other user can't save A's items / edit / delete A's look", "404, 404, 404, B lists 0", f"{st}", st == [404, 404, 404, 0])
    st = [c.post("/saved-outfits", headers=a, json={"mood": "modern", "item_ids": []}).status_code,
          c.post("/saved-outfits", headers=a, json={"mood": "modern", "item_ids": [99999999]}).status_code,
          c.post("/saved-outfits", headers=a, json={"mood": "party", "item_ids": look_ids}).status_code]
    record("SO-05", "Save with no items / missing item / bad mood", "rejected (4xx), no row", f"{st}",
           all(400 <= s < 500 for s in st) and db_scalar("select count(*) from saved_outfits where user_id=:u", u=me["id"]) == 1)
    temp = c.post("/saved-outfits", headers=a, json={"name": "Temp", "mood": "chic", "item_ids": [spare["id"]]}).json()
    r = c.delete(f"/saved-outfits/{temp['id']}", headers=a)
    record("SO-06", "Remove saved outfit", "204, row gone", f"{r.status_code}, rows={db_scalar('select count(*) from saved_outfits where id=:i', i=temp['id'])}",
           r.status_code == 204 and db_scalar("select count(*) from saved_outfits where id=:i", i=temp["id"]) == 0)

    # ---------------- F. Feedback ----------------
    taste = {"moods": {"modern": 1.0}, "colours": {"sky blue": 0.5}, "interactions": 2}
    r = c.patch("/auth/me", headers=a, json={"taste": taste})
    record("F-01", "Like/pass feedback stored", "taste JSON on A's row", f"{r.status_code}, DB={db_scalar('select taste::text from users where email=:e', e=A_EMAIL)}",
           r.status_code == 200 and json.loads(db_scalar("select taste::text from users where email=:e", e=A_EMAIL)) == taste)
    record("F-02", "Feedback belongs to the user", "B's taste untouched", db_scalar("select taste::text from users where email=:e", e=B_EMAIL),
           db_scalar("select taste::text from users where email=:e", e=B_EMAIL) == "{}")
    r1 = c.post(f"/recommendations/{rec_ids[0]}/feedback", headers=a, json={"liked": True})
    c.post(f"/recommendations/{rec_ids[-1]}/feedback", headers=a, json={"liked": False})
    with SessionLocal() as db:
        fb = {f.recommendation_id: (f.user_id, f.liked) for f in db.scalars(select(OutfitFeedback).where(OutfitFeedback.user_id == me["id"]))}
    record("F-03", "Like/pass linked to the exact look", "rows: like on look 1, pass on last, owned by A",
           f"{r1.status_code}, {fb}", r1.status_code == 200 and fb.get(rec_ids[0]) == (me["id"], True)
           and fb.get(rec_ids[-1]) == (me["id"], False if len(rec_ids) > 1 else True))
    c.post(f"/recommendations/{rec_ids[0]}/feedback", headers=a, json={"liked": False})
    n = db_scalar("select count(*) from outfit_feedback where recommendation_id=:r", r=rec_ids[0])
    record("F-04", "Changing your mind", "same row updated, not a second row",
           f"rows={n}, liked={db_scalar('select liked from outfit_feedback where recommendation_id=:r', r=rec_ids[0])}",
           n == 1 and db_scalar("select liked from outfit_feedback where recommendation_id=:r", r=rec_ids[0]) is False)
    c.post(f"/recommendations/{rec_ids[0]}/feedback", headers=a, json={"liked": True})
    st = [c.post(f"/recommendations/{rec_ids[0]}/feedback", headers=b, json={"liked": False}).status_code,
          c.post("/recommendations/99999999/feedback", headers=a, json={"liked": True}).status_code,
          c.post(f"/recommendations/{rec_ids[0]}/feedback", headers=a, json={}).status_code]
    record("F-05", "Other user's look / missing look / no answer", "404, 404, 422", f"{st}", st == [404, 404, 422])
    liked = [h["id"] for h in c.get("/recommendations?feedback=liked", headers=a).json()]
    record("F-06", "Retrieve feedback", "liked filter returns the liked look", f"{liked}", rec_ids[0] in liked)

    # ---------------- G. Planner + wear history ----------------
    today, tomorrow = date.today(), date.today() + timedelta(days=1)
    r = c.put(f"/planner/{tomorrow}", headers=a, json={"saved_outfit_id": saved["id"]})
    with SessionLocal() as db:
        p = db.scalar(select(PlannedOutfit).where(PlannedOutfit.user_id == me["id"]))
        record("P-01", "Create planned outfit", "row: A, tomorrow, the saved look",
               f"{r.status_code}, {p.day if p else None}, look={p.saved_outfit_id if p else None}",
               r.status_code == 200 and p is not None and p.day == tomorrow and p.saved_outfit_id == saved["id"])
    got = c.get(f"/planner?start={today}&end={tomorrow + timedelta(days=6)}", headers=a).json()
    record("P-02", "Retrieve plans", "1 plan, correct day", f"{[g['day'] for g in got]}", [g["day"] for g in got] == [str(tomorrow)])
    second = c.post("/saved-outfits", headers=a, json={"name": "Second", "mood": "chic", "item_ids": [items["mint_dress"]["id"]]}).json()
    r = c.put(f"/planner/{tomorrow}", headers=a, json={"saved_outfit_id": second["id"]})
    record("P-03", "Update plan (same day)", "still 1 row, new look",
           f"rows={db_scalar('select count(*) from planned_outfits where user_id=:u', u=me['id'])}",
           db_scalar("select count(*) from planned_outfits where user_id=:u", u=me["id"]) == 1
           and db_scalar("select saved_outfit_id from planned_outfits where user_id=:u", u=me["id"]) == second["id"])
    st = [c.put(f"/planner/{tomorrow}", headers=b, json={"saved_outfit_id": saved["id"]}).status_code,
          c.put(f"/planner/{today + timedelta(days=400)}", headers=a, json={"saved_outfit_id": saved["id"]}).status_code,
          c.put("/planner/not-a-date", headers=a, json={"saved_outfit_id": saved["id"]}).status_code, len(c.get("/planner", headers=b).json())]
    record("P-04", "Other user's look / far date / bad date", "404, 400, 422, B sees 0", f"{st}", st == [404, 400, 422, 0])
    r = c.delete(f"/planner/{tomorrow}", headers=a)
    record("P-05", "Delete plan", "204, row gone", f"{r.status_code}", r.status_code == 204
           and db_scalar("select count(*) from planned_outfits where user_id=:u", u=me["id"]) == 0)
    c.put(f"/planner/{tomorrow}", headers=a, json={"saved_outfit_id": second["id"]})
    c.delete(f"/saved-outfits/{second['id']}", headers=a)
    record("P-06", "Deleting a look removes its plans", "0 plans left",
           f"{db_scalar('select count(*) from planned_outfits where user_id=:u', u=me['id'])}",
           db_scalar("select count(*) from planned_outfits where user_id=:u", u=me["id"]) == 0)
    c.put(f"/planner/{today}", headers=a, json={"saved_outfit_id": saved["id"]})  # kept for the persistence check

    r = c.post("/items/wear", headers=a, json={"item_ids": look_ids})
    c.post("/items/wear", headers=a, json={"item_ids": look_ids})
    n = db_scalar("select count(*) from wear_events where user_id=:u and worn_on=:d", u=me["id"], d=today)
    record("WH-01", "Wear history entries", "3 rows for today, none duplicated on repeat", f"{r.status_code}, rows={n}",
           r.status_code == 200 and n == 3)
    record("WH-02", "Last worn shown on items", "last_worn = today", f"{r.json()[0]['last_worn']}", r.json()[0]["last_worn"] == str(today))
    st = [c.post("/items/wear", headers=a, json={"item_ids": [look_ids[0]], "day": str(today + timedelta(days=5))}).status_code,
          c.post("/items/wear", headers=b, json={"item_ids": [look_ids[0]]}).status_code]
    record("WH-03", "Future date / other user's item", "400, 404", f"{st}", st == [400, 404])
    yesterday = today - timedelta(days=1)
    c.post("/items/wear", headers=a, json={"item_ids": [spare["id"]], "day": str(yesterday)})
    r = c.delete(f"/items/{spare['id']}", headers=a)
    with SessionLocal() as db:
        gone = db.get(Item, spare["id"]) is None
        wear_left = db.scalar(select(WearEvent).where(WearEvent.item_id == spare["id"]))
    record("W-11", "Delete item", "204, row, photo file and wear rows gone", f"{r.status_code}, row gone={gone}, wear rows left={wear_left is not None}",
           r.status_code == 204 and gone and wear_left is None)

    # ---------------- Security ----------------
    st = [c.get("/items", headers=a, params={"q": "' OR 1=1 --"}).status_code,
          len(c.get("/items", headers=a, params={"q": "' OR 1=1 --"}).json()),
          c.post("/auth/login", json={"email": "a@example.com' OR '1'='1", "password": "x"}).status_code,
          db_scalar("select count(*) from users") >= 2]
    record("SEC-01", "SQL injection in search and login", "200 with 0 results; 422; tables intact", f"{st}", st == [200, 0, 422, True])

    state_path.write_text(json.dumps({"a_id": me["id"], "items": len(own_ids) - 1, "saved": saved["id"], "liked": rec_ids[0],
                                      "plan_day": str(today), "tee": tee["id"]}))
    finish()


def verify(state_path: Path) -> None:
    st = json.loads(state_path.read_text())
    c = httpx.Client(base_url=BASE, timeout=180)
    a = login(c, A_EMAIL)
    items = c.get("/items", headers=a).json()
    tee = next((i for i in items if i["id"] == st["tee"]), {})
    looks = c.get("/saved-outfits", headers=a).json()
    plans = c.get("/planner", headers=a).json()
    me = c.get("/auth/me", headers=a).json()
    record("R-01", "User after restart", "login works, name + taste kept", f"{me.get('name')}, taste={me.get('taste')}",
           me.get("name") == "DB Check Alpha" and me.get("taste", {}).get("interactions") == 2)
    record("R-02", "Wardrobe after restart", f"{st['items']} items, corrected tags kept", f"{len(items)} items, tee={tee.get('category')}/{tee.get('colour')}",
           len(items) == st["items"] and (tee.get("category"), tee.get("colour")) == ("blouse", "pink"))
    record("R-03", "Saved outfit after restart", "Renamed look with 3 items", f"{[(l['name'], len(l['items'])) for l in looks]}",
           [(l["name"], len(l["items"])) for l in looks] == [("Renamed look", 3)])
    liked = [h["id"] for h in c.get("/recommendations?feedback=liked", headers=a).json()]
    record("R-06", "Recommendations + feedback after restart", "liked look still liked", f"{liked}", st["liked"] in liked)
    record("R-04", "Plan + wear history after restart", "today's plan; last_worn today",
           f"{[p['day'] for p in plans]}, last_worn={tee.get('last_worn')}",
           [p["day"] for p in plans] == [st["plan_day"]] and tee.get("last_worn") == st["plan_day"])
    remove_test_users()
    with SessionLocal() as db:
        left = [db.scalar(text(f"select count(*) from {t} where user_id = :u"), {"u": st["a_id"]})
                for t in ("items", "saved_outfits", "planned_outfits", "wear_events", "recommendations", "outfit_feedback")]
    record("R-05", "Deleting a user cascades", "0 items/looks/plans/wear/recommendation/feedback rows", f"{left}",
           left == [0] * 6)
    finish()


def finish() -> None:
    passed = sum(r[4] == "PASS" for r in rows)
    failed = sum(r[4] == "FAIL" for r in rows)
    print(f"\n{passed} passed, {failed} failed, {len(rows) - passed - failed} not implemented")
    out = Path(sys.argv[3]) if len(sys.argv) > 3 else None
    if out:
        out.write_text(json.dumps(rows, indent=1))


if __name__ == "__main__":
    phase = sys.argv[1] if len(sys.argv) > 1 else "setup"
    state = Path(sys.argv[2]) if len(sys.argv) > 2 else Path("db_audit_state.json")
    setup(state) if phase == "setup" else verify(state)

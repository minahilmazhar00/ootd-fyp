"""API tests: every endpoint, with a fake AI tagger and a temporary SQLite database.

The real model is never loaded, so these tests run in about a second:
    venv\\Scripts\\python.exe -m pytest -q
"""
import io

import pytest
from fastapi.testclient import TestClient
from PIL import Image

from app import main
from app.database import Base, engine
from app.tagger import Tags

# What the fake tagger returns for the next upload / retag: (category, colour, tone, material).
NEXT_TAGS: list[tuple[str, str, str, str]] = []


def fake_tag(image_bytes: bytes, wait_seconds: float = 0) -> Tags:
    category, colour, tone, material = NEXT_TAGS.pop(0)
    return Tags(category, 0.9, colour, tone, [(category, 0.9), ("dress", 0.05), ("skirt", 0.02)], material)


def signed_in(name="Ayesha", email="ayesha@example.com") -> TestClient:
    """A test client carrying a fresh account's login token."""
    c = TestClient(main.app)  # not used as a context manager, so the real model never loads
    r = c.post("/auth/register", json={"name": name, "email": email,
                                       "password": "Wardrobe123", "confirm_password": "Wardrobe123"})
    assert r.status_code == 201, r.text
    c.headers["Authorization"] = f"Bearer {r.json()['access_token']}"
    return c


@pytest.fixture()
def client(tmp_path, monkeypatch):
    Base.metadata.drop_all(engine)
    Base.metadata.create_all(engine)
    monkeypatch.setattr(main, "UPLOAD_DIR", tmp_path)
    monkeypatch.setattr(main.tagger, "tag", fake_tag)
    NEXT_TAGS.clear()
    return signed_in()


def jpeg(colour=(128, 0, 0)) -> bytes:
    buf = io.BytesIO()
    Image.new("RGB", (64, 64), colour).save(buf, "JPEG")
    return buf.getvalue()


def upload(client, category, colour="maroon", tone="warm", material="cotton") -> dict:
    NEXT_TAGS.append((category, colour, tone, material))
    r = client.post("/items", files={"file": ("photo.jpg", jpeg(), "image/jpeg")})
    assert r.status_code == 201, r.text
    return r.json()


def desi_wardrobe(client) -> dict[str, dict]:
    return {
        "kurta": upload(client, "kurta", "maroon", "warm", "lawn"),
        "shalwar": upload(client, "shalwar", "off-white", "neutral", "cotton"),
        "khussa": upload(client, "khussa", "gold", "warm", "embroidered fabric"),
        "jeans": upload(client, "jeans", "navy", "neutral", "denim"),
        "sneakers": upload(client, "sneakers", "white", "neutral", "canvas"),
    }


# ---------------- general ----------------
def test_lists(client):
    assert client.get("/").json() == {"message": "OOTD running"}
    assert any(c["name"] == "kurta" and c["desi"] for c in client.get("/categories").json())
    assert any(c["name"] == "maroon" for c in client.get("/colours").json())
    assert {"desi", "chic", "modern"} <= {m["key"] for m in client.get("/moods").json()}
    materials = {m["name"]: m["slots"] for m in client.get("/materials").json()}
    assert "metal" in materials and materials["metal"] == ["jewellery"]


# ---------------- Digital Vault ----------------
def test_upload_saves_tags_moods_and_alternatives(client, tmp_path):
    item = upload(client, "kurta", "maroon", "warm", "lawn")
    assert item["category"] == "kurta" and item["slot"] == "top"
    assert item["material"] == "lawn" and item["confidence"] == 0.9
    assert item["mood_tags"][0] == "desi"
    assert [a["category"] for a in item["alternatives"]] == ["kurta", "dress", "skirt"]
    file_name = item["image_url"].split("/")[-1].split("?")[0]
    assert (tmp_path / file_name).exists()
    assert item["name"] is None and item["last_worn"] is None


def test_upload_rejects_bad_files(client):
    r = client.post("/items", files={"file": ("x.txt", b"not an image", "text/plain")})
    assert r.status_code == 400
    buf = io.BytesIO()
    Image.new("RGB", (8, 8)).save(buf, "BMP")
    r = client.post("/items", files={"file": ("x.bmp", buf.getvalue(), "image/bmp")})
    assert r.status_code == 400


def test_list_filters(client):
    desi_wardrobe(client)
    assert len(client.get("/items").json()) == 5
    assert [i["category"] for i in client.get("/items?category=kurta").json()] == ["kurta"]
    assert {i["category"] for i in client.get("/items?slot=shoes").json()} == {"khussa", "sneakers"}
    assert [i["category"] for i in client.get("/items?colour=navy").json()] == ["jeans"]
    assert "kurta" in {i["category"] for i in client.get("/items?mood=desi").json()}


def test_get_patch_delete(client, tmp_path):
    item = upload(client, "blouse", "white", "neutral", "cotton")
    assert client.get(f"/items/{item['id']}").json()["category"] == "blouse"

    r = client.patch(f"/items/{item['id']}", json={"category": "kurta", "colour": "maroon"})
    assert r.status_code == 200
    fixed = r.json()
    assert fixed["category"] == "kurta" and fixed["confidence"] == 1.0  # confirmed by the user
    assert fixed["tone"] == "warm"  # recomputed from the new colour
    assert "desi" in fixed["mood_tags"]  # recomputed from the new category

    assert client.patch(f"/items/{item['id']}", json={"category": "spaceship"}).status_code == 400
    assert client.patch(f"/items/{item['id']}", json={"colour": "rainbow"}).status_code == 400
    assert client.patch(f"/items/{item['id']}", json={"material": "plastic"}).status_code == 400
    assert client.patch(f"/items/{item['id']}", json={"mood_tags": ["sporty"]}).status_code == 400

    assert client.delete(f"/items/{item['id']}").status_code == 204
    assert not list(tmp_path.iterdir())  # photo removed too
    assert client.get(f"/items/{item['id']}").status_code == 404
    assert client.delete(f"/items/{item['id']}").status_code == 404


def test_retag(client):
    item = upload(client, "t-shirt", "white", "neutral", "cotton")
    NEXT_TAGS.append(("kurta", "maroon", "warm", "lawn"))
    r = client.post(f"/items/{item['id']}/retag")
    assert r.status_code == 200
    assert r.json()["category"] == "kurta" and r.json()["material"] == "lawn"
    assert client.post("/items/9999/retag").status_code == 404


def test_stats(client):
    desi_wardrobe(client)
    s = client.get("/stats").json()
    assert s["total_items"] == 5 and s["untagged"] == 0
    assert s["by_slot"] == {"top": 1, "bottom": 2, "shoes": 2}
    assert s["by_category"]["kurta"] == 1
    assert s["saved_outfits"] == 0


# ---------------- StyleSense ----------------
def test_outfit_for_mood(client):
    items = desi_wardrobe(client)
    r = client.get("/outfit?mood=desi")
    assert r.status_code == 200
    best = r.json()["outfits"][0]
    assert best["items"]["top"]["id"] == items["kurta"]["id"]
    assert best["items"]["bottom"]["id"] == items["shalwar"]["id"]
    assert 0 <= best["score"] <= 1 and best["reason"]


def test_outfit_anchor_and_errors(client):
    items = desi_wardrobe(client)
    r = client.get(f"/outfit?mood=desi&anchor_id={items['jeans']['id']}")
    assert all(o["items"]["bottom"]["id"] == items["jeans"]["id"] for o in r.json()["outfits"])
    assert client.get("/outfit?mood=sporty").status_code == 400
    assert client.get("/outfit?mood=desi&anchor_id=9999").status_code == 404


def test_outfit_empty_wardrobe(client):
    r = client.get("/outfit?mood=chic").json()
    assert r["outfits"] == [] and r["message"]


def test_outfit_messages_explain_why_there_is_no_look(client):
    upload(client, "t-shirt", "white", "neutral")
    only_tops = client.get("/outfit?mood=chic").json()
    assert only_tops["outfits"] == [] and "top and one bottom" in only_tops["message"]

    jeans = upload(client, "jeans", "blue", "cool")
    desi = client.get("/outfit?mood=desi").json()  # t-shirt + jeans is not a Desi look
    assert desi["outfits"] == [] and "Desi mood" in desi["message"]
    assert client.get("/outfit?mood=modern").json()["outfits"]  # but it is a Modern one
    anchored = client.get(f"/outfit?mood=vintage&anchor_id={jeans['id']}").json()
    assert anchored["outfits"] == [] and "This piece" in anchored["message"]
    assert client.get("/recommendations?mood=desi").json() == []  # nothing invented, nothing stored


def test_outfits_use_only_the_signed_in_users_items(client):
    mine = {i["id"] for i in desi_wardrobe(client).values()}
    other = signed_in("Sana", "sana@example.com")
    for category in ("kurta", "shalwar", "khussa"):
        NEXT_TAGS.append((category, "maroon", "warm", "lawn"))
        other.post("/items", files={"file": ("p.jpg", jpeg(), "image/jpeg")})
    theirs = {i["id"] for o in other.get("/outfit?mood=desi&limit=10").json()["outfits"] for i in o["items"].values()}
    ours = {i["id"] for o in client.get("/outfit?mood=desi&limit=10").json()["outfits"] for i in o["items"].values()}
    assert theirs and ours <= mine and not theirs & mine


# ---------------- recommendation history + feedback ----------------
def test_recommendations_are_stored(client):
    items = desi_wardrobe(client)
    outfits = client.get("/outfit?mood=desi").json()["outfits"]
    history = client.get("/recommendations").json()
    assert sorted(o["recommendation_id"] for o in outfits) == sorted(h["id"] for h in history)
    best = next(h for h in history if h["id"] == outfits[0]["recommendation_id"])
    assert best["rank"] == 1 and best["mood"] == "desi" and best["liked"] is None
    assert {s: i["id"] for s, i in best["items"].items()} == {s: i["id"] for s, i in outfits[0]["items"].items()}
    assert best["score"] == outfits[0]["score"] and best["reason"] == outfits[0]["reason"]

    client.get(f"/outfit?mood=chic&anchor_id={items['jeans']['id']}")
    chic = client.get("/recommendations?mood=chic").json()
    assert chic and all(h["anchor_item_id"] == items["jeans"]["id"] for h in chic)
    # Deleting the anchor piece keeps the history but drops the piece from it.
    client.delete(f"/items/{items['jeans']['id']}")
    chic = client.get("/recommendations?mood=chic").json()
    assert all(h["anchor_item_id"] is None and items["jeans"]["id"] not in [i["id"] for i in h["items"].values()]
               for h in chic)


def test_empty_wardrobe_stores_nothing(client):
    client.get("/outfit?mood=chic")
    assert client.get("/recommendations").json() == []


def test_feedback_on_a_look(client):
    desi_wardrobe(client)
    first, second = client.get("/outfit?mood=desi").json()["outfits"][:2]
    r = client.post(f"/recommendations/{first['recommendation_id']}/feedback", json={"liked": True})
    assert r.status_code == 200 and r.json()["liked"] is True
    client.post(f"/recommendations/{second['recommendation_id']}/feedback", json={"liked": False})

    assert [h["id"] for h in client.get("/recommendations?feedback=liked").json()] == [first["recommendation_id"]]
    assert [h["id"] for h in client.get("/recommendations?feedback=passed").json()] == [second["recommendation_id"]]

    # Changing your mind updates the same answer instead of adding another.
    client.post(f"/recommendations/{first['recommendation_id']}/feedback", json={"liked": False})
    assert len(client.get("/recommendations?feedback=passed").json()) == 2
    assert client.get("/recommendations?feedback=liked").json() == []

    assert client.delete(f"/recommendations/{first['recommendation_id']}/feedback").status_code == 204
    none = [h["id"] for h in client.get("/recommendations?feedback=none").json()]
    assert first["recommendation_id"] in none and second["recommendation_id"] not in none


def test_feedback_validation_and_isolation(client):
    desi_wardrobe(client)
    rec = client.get("/outfit?mood=desi").json()["outfits"][0]["recommendation_id"]
    assert client.post("/recommendations/9999/feedback", json={"liked": True}).status_code == 404
    assert client.post(f"/recommendations/{rec}/feedback", json={}).status_code == 422
    assert client.post(f"/recommendations/{rec}/feedback", json={"liked": "maybe"}).status_code == 422
    assert client.get("/recommendations?feedback=loved").status_code == 422

    other = signed_in("Sana", "sana@example.com")
    assert other.post(f"/recommendations/{rec}/feedback", json={"liked": False}).status_code == 404
    assert other.delete(f"/recommendations/{rec}/feedback").status_code == 404
    assert other.get("/recommendations").json() == []


# ---------------- saved outfits ----------------
def test_saved_outfits(client):
    items = desi_wardrobe(client)
    ids = [items["kurta"]["id"], items["shalwar"]["id"], items["khussa"]["id"]]
    r = client.post("/saved-outfits", json={"mood": "desi", "item_ids": ids, "score": 0.8, "reason": "test"})
    assert r.status_code == 201
    saved = r.json()
    assert saved["mood_label"] == "Desi" and [i["id"] for i in saved["items"]] == ids

    assert len(client.get("/saved-outfits").json()) == 1
    assert client.get("/saved-outfits?mood=chic").json() == []
    assert client.get("/stats").json()["saved_outfits"] == 1

    # A wardrobe item deleted later simply disappears from the saved outfit.
    client.delete(f"/items/{items['khussa']['id']}")
    assert len(client.get("/saved-outfits").json()[0]["items"]) == 2

    assert client.delete(f"/saved-outfits/{saved['id']}").status_code == 204
    assert client.delete(f"/saved-outfits/{saved['id']}").status_code == 404


def test_saved_outfit_validation(client):
    item = upload(client, "kurta")
    assert client.post("/saved-outfits", json={"mood": "sporty", "item_ids": [item["id"]]}).status_code == 400
    assert client.post("/saved-outfits", json={"mood": "desi", "item_ids": []}).status_code == 400
    assert client.post("/saved-outfits", json={"mood": "desi", "item_ids": [item["id"], 9999]}).status_code == 404

# OOTD: AI Virtual Stylist (FYP)

```
ootd-fyp/
├── backend/    Python FastAPI server + PostgreSQL + AI (tagging, StyleSense)
│   ├── app/
│   │   ├── main.py        API endpoints
│   │   ├── taxonomy.py    clothing categories (Western + Desi) and outfit slots
│   │   ├── tagger.py      AI category tagging (Marqo-FashionSigLIP, zero-shot)
│   │   ├── colour.py      dominant colour + warm/cool tone (OpenCV k-means)
│   │   └── stylesense.py  StyleSense v0: mood rules, scoring, outfit builder
│   ├── scripts/evaluate_tagging.py   tagging accuracy for the report
│   └── tests/                        unit tests
├── mobile/     Flutter Android app
└── dataset/    your labelled photos, one folder per category (for accuracy testing)
```

## 1. First-time setup (once per laptop)

1. In `backend/`, copy `.env.example` to `.env` and put your PostgreSQL password in `DB_PASSWORD`.
   The database and table are created automatically when the server starts.
2. Python packages (only needed on a new laptop; already done on this one):
   ```powershell
   cd backend
   python -m venv venv
   .\venv\Scripts\pip install torch torchvision --index-url https://download.pytorch.org/whl/cpu
   .\venv\Scripts\pip install -r requirements.txt -r requirements-dev.txt
   ```
3. The first time the server starts it downloads the AI model (~800 MB) from Hugging Face.
   Check `http://localhost:8000/status`: `tagger_ready: true` means it's loaded.

## 2. Run the backend

```powershell
cd backend
.\run.bat
```
Open http://localhost:8000/docs to try the API in the browser.

| Endpoint | What it does |
|---|---|
| `GET /status` | Is the AI model loaded? |
| `POST /items` | Upload a photo; it is tagged automatically (category, confidence, colour, tone) |
| `GET /items` | List items (optional `?category=kurta`) |
| `GET/PATCH/DELETE /items/{id}` | View, correct tags, delete |
| `GET /categories`, `/colours`, `/moods` | Lists for the app |
| `GET /outfit?mood=desi` | Up to 3 outfits with score breakdown and reason. Add `&anchor_id=5` to build around item 5 |

## 3. Run the app

**Emulator** (Android Studio → Device Manager → start a phone):
```powershell
cd mobile
flutter run
```
**Real phone** (USB debugging on, same Wi-Fi as the laptop):
```powershell
flutter run --dart-define=API_URL=http://<laptop-IP>:8000
```
Find the laptop IP with `ipconfig` (Wi-Fi "IPv4 Address"). Allow Python through the firewall on Private networks.

Screens: **Wardrobe** (grid, add photo, tap to view/fix tags, long-press to delete) and
**Style Me** (pick a mood → outfits with match score, score bars and the reason).
On an item, **Style this piece** builds outfits around it.

## 4. Measure tagging accuracy (for the report)

Put photos into `dataset/<category>/`, using folder names from `taxonomy.py` (e.g. `dataset/kurta/`, `dataset/jeans/`). Then:
```powershell
cd backend
.\venv\Scripts\python.exe -m scripts.evaluate_tagging ..\dataset
```
It prints top-1 / top-3 accuracy, per-category accuracy and common mistakes, and saves `evaluation_results.csv`.

## 5. Tests
```powershell
cd backend
.\venv\Scripts\python.exe -m pytest -q
```

## 6. Progress (FYP-1, 30%)

- [x] Digital Vault: upload, list, view, edit tags, delete
- [x] AI tagging: category (31 classes incl. Desi) + colour + tone
- [x] StyleSense v0: 6 moods, item scoring, colour harmony, accessories, explanation, "style this piece"
- [x] App screens: Wardrobe, Item Detail, Style Me, Outfit Result
- [ ] Collect your own photos into `dataset/` and run the accuracy script
- [ ] Screenshots for report section 4.5

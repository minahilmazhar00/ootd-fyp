"""Measure how accurate the automatic category tagging is.

Put labelled photos in one folder per category (folder name = category name from taxonomy.py):

    dataset/
        kurta/      photo1.jpg photo2.jpg ...
        shalwar/    ...
        jeans/      ...

Run from the backend folder:

    venv\\Scripts\\python.exe -m scripts.evaluate_tagging ..\\dataset

It prints top-1 and top-3 accuracy, per-category accuracy and the most common mistakes,
and writes every prediction to evaluation_results.csv (use it for the report's tables).
"""
import csv
import sys
import time
from collections import Counter, defaultdict
from pathlib import Path

from PIL import Image, ImageOps

from app.taxonomy import CATEGORIES
from app.tagger import tagger

IMAGE_SUFFIXES = {".jpg", ".jpeg", ".png", ".webp"}


def main(dataset_dir: str) -> None:
    root = Path(dataset_dir)
    samples = []
    for folder in sorted(p for p in root.iterdir() if p.is_dir()):
        if folder.name not in CATEGORIES:
            print(f"Skipping folder '{folder.name}': not a category in taxonomy.py")
            continue
        samples += [(f, folder.name) for f in sorted(folder.iterdir()) if f.suffix.lower() in IMAGE_SUFFIXES]
    if not samples:
        sys.exit(f"No labelled images found in {root}. See the docstring for the folder layout.")

    print(f"Loading model and tagging {len(samples)} images...")
    tagger.start_loading()
    if not tagger.wait_until_loaded(600):
        sys.exit(f"Model failed to load: {tagger.error}")

    rows, top1, top3 = [], 0, 0
    per_class = defaultdict(lambda: [0, 0])  # category -> [correct, total]
    mistakes = Counter()
    start = time.perf_counter()
    for path, truth in samples:
        image = ImageOps.exif_transpose(Image.open(path)).convert("RGB")
        ranked = tagger.classify(image)
        predicted, confidence = ranked[0]
        best3 = [name for name, _ in ranked[:3]]
        ok = predicted == truth
        top1 += ok
        top3 += truth in best3
        per_class[truth][0] += ok
        per_class[truth][1] += 1
        if not ok:
            mistakes[(truth, predicted)] += 1
        rows.append([str(path), truth, predicted, f"{confidence:.3f}", ok, "|".join(best3)])
    seconds = (time.perf_counter() - start) / len(samples)

    n = len(samples)
    print(f"\nImages: {n}   Avg time per image: {seconds:.2f}s")
    print(f"Top-1 accuracy: {top1 / n:.1%}  ({top1}/{n})")
    print(f"Top-3 accuracy: {top3 / n:.1%}  ({top3}/{n})")
    print("\nPer category:")
    for cat, (correct, total) in sorted(per_class.items()):
        print(f"  {cat:<10} {correct / total:6.1%}  ({correct}/{total})")
    if mistakes:
        print("\nMost common mistakes (true -> predicted):")
        for (truth, pred), count in mistakes.most_common(10):
            print(f"  {truth} -> {pred}: {count}")

    out = Path("evaluation_results.csv")
    with out.open("w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f)
        writer.writerow(["image", "true_category", "predicted", "confidence", "correct", "top3"])
        writer.writerows(rows)
    print(f"\nAll predictions saved to {out.resolve()}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Usage: python -m scripts.evaluate_tagging <dataset folder>")
    main(sys.argv[1])

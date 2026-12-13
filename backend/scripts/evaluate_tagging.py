"""Measure how accurate the automatic category tagging is.

Put labelled photos in one folder per category (folder name = category name from taxonomy.py):

    dataset/
        kurta/      photo1.jpg photo2.jpg ...
        shalwar/    ...
        jeans/      ...

Run from the backend folder:

    venv\\Scripts\\python.exe -m scripts.evaluate_tagging ..\\dataset

It prints top-1 and top-3 accuracy, precision / recall / F1 per category (plus macro and weighted
averages) and the most common mistakes. It writes every prediction to evaluation_results.csv and
the per-category metrics to evaluation_metrics.csv (use them for the report's tables).

Precision = of the photos the AI called X, how many really were X.
Recall    = of the photos that really were X, how many the AI called X.
F1        = the balance of the two (harmonic mean).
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
    predicted_count = Counter()  # category -> how many times the AI predicted it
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
        predicted_count[predicted] += 1
        if not ok:
            mistakes[(truth, predicted)] += 1
        rows.append([str(path), truth, predicted, f"{confidence:.3f}", ok, "|".join(best3)])
    seconds = (time.perf_counter() - start) / len(samples)

    n = len(samples)
    print(f"\nImages: {n}   Avg time per image: {seconds:.2f}s")
    print(f"Top-1 accuracy: {top1 / n:.1%}  ({top1}/{n})")
    print(f"Top-3 accuracy: {top3 / n:.1%}  ({top3}/{n})")
    metrics = []  # category, precision, recall, f1, support
    for cat, (correct, total) in sorted(per_class.items()):
        precision = correct / predicted_count[cat] if predicted_count[cat] else 0.0
        recall = correct / total
        f1 = 2 * precision * recall / (precision + recall) if precision + recall else 0.0
        metrics.append((cat, precision, recall, f1, total))
    k = len(metrics)
    macro = [sum(m[i] for m in metrics) / k for i in (1, 2, 3)]
    weighted = [sum(m[i] * m[4] for m in metrics) / n for i in (1, 2, 3)]

    print("\nPer category:")
    print(f"  {'category':<10} {'precision':>9} {'recall':>7} {'F1':>6} {'images':>7}")
    for cat, precision, recall, f1, total in metrics:
        print(f"  {cat:<10} {precision:9.1%} {recall:7.1%} {f1:6.2f} {total:7}")
    print(f"  {'macro avg':<10} {macro[0]:9.1%} {macro[1]:7.1%} {macro[2]:6.2f} {n:7}")
    print(f"  {'weighted':<10} {weighted[0]:9.1%} {weighted[1]:7.1%} {weighted[2]:6.2f} {n:7}")
    other = {p for p in predicted_count if p not in per_class}
    if other:
        print(f"  (also predicted, but not in the test set: {', '.join(sorted(other))})")
    if mistakes:
        print("\nMost common mistakes (true -> predicted):")
        for (truth, pred), count in mistakes.most_common(10):
            print(f"  {truth} -> {pred}: {count}")

    out = Path("evaluation_results.csv")
    with out.open("w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f)
        writer.writerow(["image", "true_category", "predicted", "confidence", "correct", "top3"])
        writer.writerows(rows)
    metrics_out = Path("evaluation_metrics.csv")
    with metrics_out.open("w", newline="", encoding="utf-8") as f:
        writer = csv.writer(f)
        writer.writerow(["category", "precision", "recall", "f1", "images"])
        for cat, precision, recall, f1, total in metrics:
            writer.writerow([cat, f"{precision:.3f}", f"{recall:.3f}", f"{f1:.3f}", total])
        writer.writerow(["macro avg", *(f"{v:.3f}" for v in macro), n])
        writer.writerow(["weighted avg", *(f"{v:.3f}" for v in weighted), n])
        writer.writerow(["top-1 accuracy", f"{top1 / n:.3f}", "", "", n])
        writer.writerow(["top-3 accuracy", f"{top3 / n:.3f}", "", "", n])
    print(f"\nAll predictions saved to {out.resolve()}")
    print(f"Per-category metrics saved to {metrics_out.resolve()}")


if __name__ == "__main__":
    if len(sys.argv) != 2:
        sys.exit("Usage: python -m scripts.evaluate_tagging <dataset folder>")
    main(sys.argv[1])

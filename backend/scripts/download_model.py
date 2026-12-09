"""Download the Marqo-FashionSigLIP model into backend/models/ (resumable).

Run once per laptop from the backend folder:

    venv\\Scripts\\python.exe -m scripts.download_model

The weights file is ~813 MB. If the internet drops, run it again: it continues where it stopped.
"""
import sys
import time
import urllib.request
from pathlib import Path

REPO = "Marqo/marqo-fashionSigLIP"
FILES = ["open_clip_config.json", "open_clip_pytorch_model.bin"]
MODEL_DIR = Path(__file__).resolve().parent.parent / "models" / "marqo-fashionSigLIP"


def remote_size(url: str) -> int:
    req = urllib.request.Request(url, method="HEAD")
    with urllib.request.urlopen(req, timeout=60) as resp:
        return int(resp.headers["Content-Length"])


def download(name: str) -> None:
    url = f"https://huggingface.co/{REPO}/resolve/main/{name}"
    target = MODEL_DIR / name
    partial = target.with_suffix(target.suffix + ".part")
    total = remote_size(url)
    if target.exists() and target.stat().st_size == total:
        print(f"{name}: already downloaded")
        return
    while True:
        have = partial.stat().st_size if partial.exists() else 0
        if have >= total:
            break
        req = urllib.request.Request(url, headers={"Range": f"bytes={have}-"})
        try:
            with urllib.request.urlopen(req, timeout=60) as resp, partial.open("ab") as out:
                last_print = 0.0
                while chunk := resp.read(1024 * 256):
                    out.write(chunk)
                    have += len(chunk)
                    if time.monotonic() - last_print > 15:
                        print(f"{name}: {have / 1e6:.0f} / {total / 1e6:.0f} MB ({have / total:.0%})", flush=True)
                        last_print = time.monotonic()
        except Exception as exc:  # network hiccup: wait and resume
            print(f"{name}: connection problem ({exc}); retrying in 10 s", flush=True)
            time.sleep(10)
    partial.replace(target)
    print(f"{name}: done ({total / 1e6:.0f} MB)", flush=True)


if __name__ == "__main__":
    MODEL_DIR.mkdir(parents=True, exist_ok=True)
    for f in FILES:
        download(f)
    print(f"Model ready in {MODEL_DIR}")
    sys.exit(0)

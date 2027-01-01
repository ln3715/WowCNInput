"""Build a runtime-only package; never include the legacy adapters or personal files."""
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED

root = Path(__file__).resolve().parents[1]
toc = (root / "WowCNInput.toc").read_text()
files = [line.strip().replace("\\", "/") for line in toc.splitlines() if line.strip() and not line.startswith("#")]
files += ["WowCNInput.toc", "Bindings.xml", "LICENSE", "README.md", "Doc/FOREVER-UI-REFERENCES.md"]
version=(root / "version.txt").read_text().strip()
dest = root / "dist" / f"WowCNInput-Forever-{version}.zip"
dest.parent.mkdir(exist_ok=True)
with ZipFile(dest, "w", ZIP_DEFLATED) as z:
    for rel in files:
        assert rel.startswith(("Forever/", "Dict/Pinyin/")) or rel in ("WowCNInput.toc", "Bindings.xml", "LICENSE", "README.md", "Doc/FOREVER-UI-REFERENCES.md")
        z.write(root/rel, "WowCNInput/"+rel)
with ZipFile(dest) as z:
    assert z.testzip() is None
    assert set(z.namelist()) == {"WowCNInput/"+rel for rel in files}
print(dest.relative_to(root))

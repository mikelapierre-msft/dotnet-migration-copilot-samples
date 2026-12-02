"""Content-only packaging of the actual filesystem publish; no restore or app edits."""
import hashlib
import json
import os
from pathlib import Path
import shutil
import xml.etree.ElementTree as ET
import zipfile

ROOT = Path.cwd()
OUT = Path(__file__).resolve().parent
STAGE = Path(os.environ["TEMP"]) / "cu-zip-priority-20261202-stage"
ZIP = OUT / "ContosoUniversity-safe-content.zip"


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest().upper()


if ZIP.exists():
    raise RuntimeError("Existing ZIP: inspect rather than overwrite")
if not (STAGE / "Web.config").is_file() or not (STAGE / "Views").is_dir():
    raise RuntimeError("Filesystem publish root absent")
cfg = ET.parse(STAGE / "Web.config")
assert cfg.find("./appSettings/add[@key='DatabaseInitializationEnabled']").get("value") == "false"
assert sha(STAGE / "bin/ContosoUniversity.dll") == sha(ROOT / "bin/ContosoUniversity.dll")
hashcode = "76B1260CE747A317E9B514433B89A81B038411FCABDDC6F9C7DBABB0742D8B81"
assert sha(STAGE / "bin/Microsoft.Bcl.HashCode.dll") == hashcode
assert sha(ROOT / "packages/Microsoft.Bcl.HashCode.1.1.1/lib/net461/Microsoft.Bcl.HashCode.dll") == hashcode

# Existing AfterBuild copies SNI into bin, but WPP omits those non-item outputs.
# Add only those exact, pinned, already-built runtime assets to the stage.
added = []
for arch in ("x64", "x86"):
    cache = ROOT / f"packages/Microsoft.Data.SqlClient.SNI.runtime.2.1.1/runtimes/win-{arch}/native/Microsoft.Data.SqlClient.SNI.dll"
    for relative in (f"bin/Microsoft.Data.SqlClient.SNI.{arch}.dll", f"bin/{arch}/Microsoft.Data.SqlClient.SNI.dll"):
        source = ROOT / relative
        assert sha(source) == sha(cache)
        destination = STAGE / relative
        destination.parent.mkdir(exist_ok=True, parents=True)
        shutil.copyfile(source, destination)
        added.append({"path": relative, "sha256": sha(destination), "pin": "SNI.runtime.2.1.1"})

excluded = []
for path in sorted(STAGE.rglob("*")):
    if path.is_file() and (path.suffix.lower() == ".pdb" or path.name == "packages.config" or
                           path.relative_to(STAGE).parts[0].lower() == "uploads"):
        excluded.append(path.relative_to(STAGE).as_posix())
        path.unlink()
inventory = []
for path in sorted(STAGE.rglob("*")):
    if not path.is_file():
        continue
    relative = path.relative_to(STAGE).as_posix()
    assert relative.split("/")[0] in ("bin", "Content", "Scripts", "Views", "Global.asax", "Web.config"), relative
    assert path.suffix.lower() not in (".cs", ".csproj", ".sln", ".pdb", ".zip", ".nupkg", ".log"), relative
    inventory.append({"path": relative, "bytes": path.stat().st_size, "sha256": sha(path)})
for view in (ROOT / "Views").rglob("*.cshtml"):
    assert sha(view) == sha(STAGE / view.relative_to(ROOT))
with zipfile.ZipFile(ZIP, "x", zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
    for item in inventory:
        archive.write(STAGE / item["path"], item["path"])
with zipfile.ZipFile(ZIP) as archive:
    assert archive.testzip() is None
    assert set(archive.namelist()) == {item["path"] for item in inventory}
    for item in inventory:
        assert hashlib.sha256(archive.read(item["path"])).hexdigest().upper() == item["sha256"]
receipt = {
    "zipPath": str(ZIP), "sha256": sha(ZIP), "bytes": ZIP.stat().st_size,
    "fileCount": len(inventory), "rootLayoutVerified": True,
    "publishedInitializationFalse": True, "hashCodePackage": "1.1.1",
    "hashCodeAssembly": "1.0.0.0", "hashCodeSha256": hashcode,
    "runtimeAssetsAddedFromExistingPinnedBin": added, "excluded": excluded,
    "inventory": inventory,
}
(OUT / "package-inventory.json").write_text(json.dumps(receipt, indent=2), encoding="utf-8")
print(json.dumps({key: value for key, value in receipt.items() if key != "inventory"}, indent=2))

#!/usr/bin/env python3
"""Package the static website. Bundle a verified ZIP for offline use, or link to Releases with --online."""
import argparse
import hashlib
from io import BytesIO
import json
from pathlib import Path
import plistlib
import subprocess
import sys
from tempfile import TemporaryDirectory
from urllib.parse import quote_from_bytes
from zipfile import ZipFile, ZIP_DEFLATED, ZIP_STORED

root = Path(__file__).resolve().parents[1]
site = root / "website"
dest = root / "dist"
version = plistlib.loads((root / "scripts/Info.plist").read_bytes())["CFBundleShortVersionString"]
filename = f"ScreenFit-{version}-AppleSilicon.zip"
release = f"https://github.com/weiyouz/ScreenFit/releases/download/v{version}/"
entries = [
    "index.html", "screenfit.js", "translations.js", "style.css", "assets/dawn.svg", "assets/screenfit.png",
    "assets/GitHub_Invertocat_Black.svg", "assets/GitHub_Invertocat_White.svg",
    "library/index.html", "library/library.css", "library/library.js", "library/profiles.js", "library/data.js",
]
languages = json.loads((site / "library/text.json").read_text(encoding="utf-8"))
entries += [f"assets/screens/{code}-{theme}.avif" for code in languages for theme in ("light", "dark")]


def local_download():
    app = dest / filename
    check = dest / (filename + ".sha256")
    if not app.is_file() or not check.is_file():
        raise SystemExit("Run ./scripts/package.sh first, or use --online to link to GitHub Releases.")
    if app.is_symlink() or check.is_symlink():
        raise SystemExit("Expected regular files in dist")
    data = app.read_bytes()
    digest = hashlib.sha256(data).hexdigest()
    checksum = f"{digest}  {filename}\n".encode("ascii")
    if check.read_bytes() != checksum:
        raise SystemExit("App checksum mismatch. Rebuild before packaging the website.")
    with ZipFile(BytesIO(data)) as archive:
        prefix = filename[:-4] + "/ScreenFit.app/Contents/"
        info = plistlib.loads(archive.read(prefix + "Info.plist"))
        if (archive.testzip() or info.get("CFBundleShortVersionString") != version
                or info.get("CFBundleExecutable") != "ScreenFit" or "UUProfileFolder" in info
                or prefix + "MacOS/ScreenFit" not in archive.namelist()):
            raise SystemExit("App archive does not match this website")
    return data, checksum


def package_site(online):
    name = f"ScreenFit-{version}-website" + ("-online" if online else "")
    subprocess.run([sys.executable, str(root / "scripts/build-library.py"), "--check"], check=True)
    dest.mkdir(exist_ok=True)
    html = (site / "index.html").read_text(encoding="utf-8")
    if (html.count(f'href="{release}{filename}"') != 3 or
            html.count(f'href="{release}{filename}.sha256"') != 1):
        raise SystemExit("Check the versioned download and checksum links in website/index.html")
    files = {}
    if not online:
        app, checksum = local_download()
        files = {"downloads/" + filename: app, "downloads/" + filename + ".sha256": checksum}
        # file:// pages in Chromium may display a text file instead of saving it.
        checksum_url = "data:application/octet-stream," + quote_from_bytes(checksum)
        html = html.replace(f'href="{release}{filename}.sha256" download',
                            f'href="{checksum_url}" download="{filename}.sha256"')
        html = html.replace(release, "./downloads/")
        html = html.replace("ZIP · 1.6 MB", f"ZIP · {len(app) / 1_000_000:.1f} MB")
    with TemporaryDirectory(dir=dest) as folder:
        package = Path(folder) / (name + ".zip")
        with ZipFile(package, "w", ZIP_DEFLATED) as archive:
            for entry in entries:
                source = (site / entry).resolve(strict=True)
                if site not in source.parents or source != site / entry:
                    raise ValueError(entry)
                if entry == "index.html":
                    archive.writestr(name + "/" + entry, html.encode("utf-8"))
                else:
                    archive.write(source, name + "/" + entry)
            for entry, body in files.items():
                archive.writestr(name + "/" + entry, body, ZIP_STORED)
            archive.write(root / "LICENSE", name + "/LICENSE")
        with ZipFile(package) as archive:
            if archive.testzip() or b'name="screenfit-api" content="off"' not in archive.read(name + "/library/index.html"):
                raise ValueError("Static site check failed")
            for entry, body in files.items():
                if archive.read(name + "/" + entry) != body:
                    raise ValueError(entry)
        path = package.replace(dest / package.name)
    checksum = f"{hashlib.sha256(path.read_bytes()).hexdigest()}  {path.name}\n"
    path.with_suffix(".zip.sha256").write_text(checksum, encoding="utf-8")
    print(checksum, end="")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--online", action="store_true", help="Link directly to the versioned GitHub release")
    package_site(parser.parse_args().online)

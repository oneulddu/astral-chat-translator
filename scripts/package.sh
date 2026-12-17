#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
dev=${ASTRAL_DEV:-astral-dev}
"$dev" lint plugins/chat-translator
"$dev" test plugins/chat-translator
python3 - "${1:-dist/chat-translator.zip}" <<'PY'
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile, ZIP_DEFLATED
import sys

plugin = Path("plugins/chat-translator")
output = Path(sys.argv[1]).absolute()
if output.suffix != ".zip":
    raise SystemExit("expected a .zip output path")
files = [plugin / "manifest.toml", plugin / "main.lua",
         *sorted(plugin.glob("lib/*.lua")), *sorted(plugin.glob("i18n/*.toml"))]
output.parent.mkdir(parents=True, exist_ok=True)
with TemporaryDirectory(prefix="ct-package-") as directory:
    archive = Path(directory) / "chat-translator.zip"
    with ZipFile(archive, "x", ZIP_DEFLATED) as bundle:
        for source in files:
            bundle.write(source, source.relative_to(plugin))
    with ZipFile(archive) as bundle:
        if bundle.testzip() is not None or len(bundle.namelist()) != len(files):
            raise SystemExit("invalid ZIP")
    from shutil import move
    move(archive, output)
print(f"{sys.argv[1]}: {len(files)} files verified")
PY

#!/bin/sh
# Packs every game build in zig-out/release (not the headless test builds) for download:
# opencent-<arch>-<os>.tar.gz (opencent, LICENSE, README.md), .zip with opencent.exe for Windows.
# Inside the archive the program has its plain name, ready to copy next to CENTURIO.EXE.
set -eu
mkdir -p dist
for f in zig-out/release/opencent-*; do
    case "$f" in *headless*) continue ;; esac
    name=$(basename "$f" .exe)
    pkg=$(mktemp -d)
    cp LICENSE README.md "$pkg/"
    case "$f" in
    *.exe)
        cp "$f" "$pkg/opencent.exe"
        (cd "$pkg" && zip -q "$OLDPWD/dist/$name.zip" opencent.exe LICENSE README.md)
        ;;
    *)
        cp "$f" "$pkg/opencent"
        chmod +x "$pkg/opencent"
        tar czf "dist/$name.tar.gz" -C "$pkg" opencent LICENSE README.md
        ;;
    esac
    rm -rf "$pkg"
done
ls -l dist

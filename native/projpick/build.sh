#!/bin/sh
# Builds bin/project-picker.exe (cross-compiles from Linux/macOS/Windows with Zig).
set -e
cd "$(dirname "$0")"
mkdir -p ../../bin
zig test src/fuzzy.zig --cache-dir .zig-cache
zig build-exe src/main.zig src/project-picker.rc -target x86_64-windows-gnu -O ReleaseFast --subsystem windows -fstrip \
    --name project-picker -femit-bin=../../bin/project-picker.exe --cache-dir .zig-cache
rm -f ../../bin/project-picker.pdb ../../bin/project-picker.lib
ls -l ../../bin/project-picker.exe

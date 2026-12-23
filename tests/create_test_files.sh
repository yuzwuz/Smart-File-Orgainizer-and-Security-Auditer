#!/usr/bin/env bash
# Build a sample tree with known types, sizes, ages and permissions.
# Usage: bash tests/create_test_files.sh [TARGET]   (default: test_files)
# The files are small stand-ins whose first bytes match their type.
set -eu
APP_DIR="$(dirname -- "$(dirname -- "$(realpath -- "${BASH_SOURCE[0]}")")")"
T="${1:-$APP_DIR/test_files}"

# Only rebuild the project's own test_files folder, a new or empty folder,
# or one this script made earlier (remembered by a marker file beside it).
MARKER="$(dirname -- "$T")/.$(basename -- "$T").sample"
if [ "$(realpath -m -- "$T")" != "$APP_DIR/test_files" ] && [ ! -f "$MARKER" ] &&
   [ -d "$T" ] && [ -n "$(ls -A -- "$T")" ]; then
    echo "Refusing to overwrite $T: it was not created by this script." >&2
    exit 1
fi
rm -rf -- "$T"
mkdir -p -- "$T/documents" "$T/images" "$T/videos" "$T/audio" "$T/scripts" "$T/archives" "$T/other" "$T/empty_folder"
: >"$MARKER"

printf '%%PDF-1.4\n1 0 obj<<>>endobj\ntrailer<<>>\n%%%%EOF\n' >"$T/documents/notes.pdf"
echo "Operating Systems lecture notes" >"$T/documents/readme.txt"
echo "A file name containing spaces" >"$T/documents/my semester report.txt"
echo "marks,subject" >"$T/documents/budget (final) & draft.txt"
echo "API_TOKEN=example-only" >"$T/documents/my_secret_notes.txt"
printf '\x89PNG\r\n\x1a\n\x00\x00\x00\x0dIHDR\x00\x00\x00\x01\x00\x00\x00\x01\x08\x02\x00\x00\x00' >"$T/images/logo.png"
printf '\xff\xd8\xff\xe0\x00\x10JFIF\x00\x01\x01\x00\x00\x01\x00\x01\x00\x00\xff\xd9' >"$T/images/photo.jpg"
printf '\x00\x00\x00\x18ftypmp42\x00\x00\x00\x00mp42isom' >"$T/videos/lecture.mp4"
printf 'RIFF\x24\x00\x00\x00WAVEfmt \x10\x00\x00\x00\x01\x00\x01\x00\x40\x1f\x00\x00\x80\x3e\x00\x00\x02\x00\x10\x00data\x00\x00\x00\x00' >"$T/audio/beep.wav"
printf '#!/usr/bin/env bash\necho "backup"\n' >"$T/scripts/backup.sh"
printf '# helper functions, meant to be sourced\nname=demo\n' >"$T/scripts/library.sh"
printf '#include <stdio.h>\nint main(void) { return 0; }\n' >"$T/scripts/hello.c"
printf '#!/usr/bin/env bash\necho "no extension"\n' >"$T/scripts/runme"
tar -czf "$T/archives/documents.tar.gz" -C "$T" documents
printf 'plain text without any extension\n' >"$T/other/README"
printf '\x00\x01\x02\x03binary' >"$T/other/data.xyz"
printf 'shared notes anyone can edit\n' >"$T/other/shared.dat"

# Sizes: truncate makes sparse files, so no real disk space is used.
truncate -s 5M   "$T/videos/medium_clip.mkv"
truncate -s 101M "$T/videos/large_movie.avi"

# Known starting permissions, including deliberately unsafe ones.
find "$T" -type f -exec chmod 644 {} +
find "$T" -type d -exec chmod 755 {} +
chmod 777 "$T/documents/notes.pdf"
chmod 666 "$T/documents/my semester report.txt"
chmod 755 "$T/scripts/backup.sh"
chmod 777 "$T/scripts/runme"
chmod 666 "$T/other/shared.dat"
chmod 600 "$T/audio/beep.wav"

# Ages: 15 days (Older) and 90 / 400 days (Very Old).
touch -d '15 days ago'  "$T/documents/readme.txt" "$T/images/photo.jpg"
touch -d '90 days ago'  "$T/scripts/hello.c"
touch -d '400 days ago' "$T/other/data.xyz"

# A symbolic link: it must be listed but never followed.
ln -s ../documents/notes.pdf "$T/other/link_to_notes"

echo "Sample files created in: $T"

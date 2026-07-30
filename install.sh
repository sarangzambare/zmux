#!/bin/bash
# Installs zmux onto PATH via symlink.
set -euo pipefail
SRC="$(cd "$(dirname "$0")" && pwd)/zmux"
chmod +x "$SRC"
for DIR in /usr/local/bin "$HOME/.local/bin" "$HOME/bin"; do
  if [ -d "$DIR" ] && [ -w "$DIR" ]; then
    ln -sf "$SRC" "$DIR/zmux"
    echo "zmux installed -> $DIR/zmux"
    case ":$PATH:" in
      *":$DIR:"*) ;;
      *) echo "note: $DIR is not on your PATH — add it to your shell profile" ;;
    esac
    exit 0
  fi
done
echo "No writable bin dir found. Run: sudo ln -sf \"$SRC\" /usr/local/bin/zmux"
exit 1

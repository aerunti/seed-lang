# Portable timeout for the compiler gates. macOS has no timeout(1); Homebrew
# coreutils installs gtimeout outside a non-interactive PATH, so probe the
# standard prefixes. If neither exists, run the command unbounded instead of
# failing every case.
TIMEOUT_BIN=""
for cand in timeout gtimeout /opt/homebrew/bin/gtimeout /usr/local/bin/gtimeout; do
  found="$(command -v "$cand" 2>/dev/null || true)"
  if [ -n "$found" ]; then TIMEOUT_BIN="$found"; break; fi
  if [ -x "$cand" ]; then TIMEOUT_BIN="$cand"; break; fi
done
timeout() {
  secs="$1"
  shift
  if [ -n "$TIMEOUT_BIN" ]; then
    "$TIMEOUT_BIN" "$secs" "$@"
  else
    "$@"
  fi
}

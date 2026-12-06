# seed_units DIR MAIN — print MAIN and every module it imports (transitively),
# one path relative to DIR per line, sorted. Imports are relative to the
# importing file and must stay inside DIR so a caller can never under-hash a
# build input; subdirectories are allowed (`lib/src/text.sd`).
# Shared by tools/seed/seedbuild.sd and the bootstrap/checker gates. The compiler
# module closure lives in compiler/.
seed_units() {
  local dir="$1" main="$2" f rel joined normalized part
  local -a stack=("$main") out=()
  while [ "${#stack[@]}" -gt 0 ]; do
    f="${stack[$((${#stack[@]} - 1))]}"
    unset "stack[$((${#stack[@]} - 1))]"
    case " ${out[*]-} " in *" $f "*) continue ;; esac
    out+=("$f")
    case "$f" in
      /*) echo "seed_units: absolute import: $f" >&2; return 1 ;;
      ..|../*|*/..|*/../*) echo "seed_units: import escapes the source directory: $dir/$f" >&2; return 1 ;;
    esac
    [ -f "$dir/$f" ] || { echo "seed_units: imported module not found: $dir/$f" >&2; return 1; }
    while IFS= read -r rel; do
      [ -n "$rel" ] || continue
      case "$rel" in /*) echo "seed_units: absolute import: $rel" >&2; return 1 ;; esac
      joined="$(dirname -- "$f")/$rel"
      normalized=""
      IFS='/' read -r -a parts <<< "$joined"
      for part in "${parts[@]}"; do
        case "$part" in
          ''|.) continue ;;
          ..)
            [ -n "$normalized" ] || {
              echo "seed_units: import escapes the source directory: $f -> $rel" >&2
              return 1
            }
            case "$normalized" in */*) normalized="${normalized%/*}" ;; *) normalized="" ;; esac
            ;;
          *) normalized="${normalized:+$normalized/}$part" ;;
        esac
      done
      [ -n "$normalized" ] || { echo "seed_units: invalid empty import: $f -> $rel" >&2; return 1; }
      stack+=("$normalized")
    done < <(sed -n 's/^import "\([^"]*\)";.*/\1/p' "$dir/$f")
  done
  printf '%s\n' "${out[@]}" | LC_ALL=C sort
}

#!/usr/bin/env bash
# N9 P6 — seeddeps without Python on the required path.
# `seeddeps.sh resolve|install|install-bin|verify DIR ... [--store DIR]`
#
# Same contract as tools/seeddeps.py minus the pinned-descriptor traversal
# (openat/O_NOFOLLOW): the pre-flight rules are kept (name/version grammar,
# relative paths without .., no symlink anywhere in a dependency, file/byte/
# entry/depth caps, [scripts]/[hooks] refused, nothing executed, refuse
# before any write, atomic staging+rename installation, content-addressed
# store, lock-bound binaries). Entries built by one tool are identified by
# the lock's canonical JSON; the two tools never mix stores.
set -u
set -o pipefail

MAX_FILES=64
MAX_BYTES=$((256 * 1024))
MAX_ENTRIES=4096
MAX_DEPTH=64
NAME_RE='^[a-z][a-z0-9_]*$'
VER_RE='^[0-9]+\.[0-9]+\.[0-9]+$'
REFUSE=""

refused() {
  echo "seed deps: refused — $REFUSE" >&2
  exit 1
}

trim() {
  local s="$1"
  s="${s#"${s%%[![:space:]]*}"}"
  s="${s%"${s##*[![:space:]]}"}"
  printf '%s' "$s"
}

# TOML subset: [section] + key = "value", comments after #.
declare -A TOML_VAL=()
parse_toml() { # parse_toml FILE -> 0 ok, 1 with REFUSE set
  local raw line sec key value
  sec=""
  TOML_VAL=()
  while IFS= read -r raw || [ -n "$raw" ]; do
    line="${raw%%#*}"
    line="$(trim "$line")"
    [ -z "$line" ] && continue
    if [ "${line:0:1}" = "[" ] && [ "${line: -1}" = "]" ]; then
      sec="$(trim "${line:1:${#line}-2}")"
      case "${sec%%.*}" in
        scripts | hooks | execute)
          REFUSE="forbidden section in manifest: [$sec]"; return 1 ;;
      esac
      continue
    fi
    case "$line" in
      *=*) ;;
      *) REFUSE="invalid line in manifest: $(trim "$raw")"; return 1 ;;
    esac
    key="$(trim "${line%%=*}")"
    value="$(trim "${line#*=}")"
    if [ ${#value} -lt 2 ] || [ "${value:0:1}" != '"' ] || [ "${value: -1}" != '"' ]; then
      REFUSE="value must be a string: $key"; return 1
    fi
    TOML_VAL["$sec|$key"]="${value:1:${#value}-2}"
  done < "$1"
  return 0
}

toml_keys() { # toml_keys SECTION -> key=value pairs sorted by key
  local entry
  for entry in "${!TOML_VAL[@]}"; do
    [ "${entry%%|*}" = "$1" ] || continue
    printf '%s\t%s\n' "${entry#*|}" "${TOML_VAL[$entry]}"
  done | sort
}

check_path() { # check_path VALUE -> NORM set, 0 ok
  local v="$1" comp out norm=()
  case "$v" in
    /*) REFUSE="absolute path is not allowed: $v"; return 1 ;;
  esac
  case "$v" in
    "~" | "~/"*) REFUSE="absolute path is not allowed: $v"; return 1 ;;
  esac
  local IFS='/'
  read -r -a norm <<< "$v"
  for comp in "${norm[@]}"; do
    if [ "$comp" = ".." ]; then
      REFUSE="path with '..' is not allowed: $v"; return 1
    fi
  done
  local -a kept=()
  for comp in "${norm[@]}"; do
    [ -z "$comp" ] && continue
    [ "$comp" = "." ] && continue
    kept+=("$comp")
  done
  if [ ${#kept[@]} -eq 0 ]; then out="."; else out="$(IFS=/; printf '%s' "${kept[*]}")"; fi
  NORM="$out"
  return 0
}

# The dependency root's ancestors are part of the trust boundary: a symlinked
# parent would let the walk leave the project without the link itself showing
# up in the scan. Check every component below BASE.
no_symlink_chain() { # no_symlink_chain BASE REL
  local base="$1" rel="$2" prefix="" comp
  local -a parts=()
  local IFS='/'
  read -r -a parts <<< "$rel"
  for comp in "${parts[@]}"; do
    [ -z "$comp" ] || [ "$comp" = "." ] && continue
    if [ -z "$prefix" ]; then prefix="$comp"; else prefix="$prefix/$comp"; fi
    if [ -L "$base/$prefix" ]; then
      REFUSE="symlink in dependency path: $rel (at $prefix)"; return 1
    fi
  done
  return 0
}

declare -A DS=() # rel -> sha256 of the last dep_scan
DS_TOTAL=0
dep_scan() { # dep_scan ABS_ROOT — walk without following links; DS_ALL=1 includes non-.sd
  local root="$1" line type rel entries=0 files=0 size total=0 comp depth
  local -a parts
  DS=()
  DS_TOTAL=0
  [ -d "$root" ] && [ ! -L "$root" ] \
    || { REFUSE="symlink or invalid path in dependency $root"; return 1; }
  while IFS= read -r line; do
    type="${line%% *}"; rel="${line#* }"
    if [ "$rel" = "$line" ]; then rel=""; fi
    if [ -z "$rel" ]; then continue; fi
    entries=$((entries + 1))
    if [ "$type" = "l" ]; then
      REFUSE="symlink in dependency: $rel"; return 1
    fi
    if [ "$type" = "d" ]; then
      IFS='/' read -r -a parts <<< "$rel"
      depth=${#parts[@]}
      if [ "$depth" -ge "$MAX_DEPTH" ]; then
        REFUSE="dependency exceeds depth $MAX_DEPTH"; return 1
      fi
      continue
    fi
    if [ "$type" != "f" ]; then
      if [ "${DS_ALL:-0}" = "1" ] || [[ "$rel" == *.sd ]]; then
        REFUSE="source is not a regular file: $rel"; return 1
      fi
      continue
    fi
    if [ "${DS_ALL:-0}" = "1" ] || [[ "$rel" == *.sd ]]; then
      files=$((files + 1))
      if [ "$files" -gt "$MAX_FILES" ]; then
        REFUSE="dependency with more than $MAX_FILES files"; return 1
      fi
      size=$(stat -c%s -- "$root/$rel") || \
        { REFUSE="source is not a regular file: $rel"; return 1; }
      total=$((total + size))
      if [ "$total" -gt "$MAX_BYTES" ]; then
        REFUSE="dependency with more than $MAX_BYTES bytes"; return 1
      fi
      DS[$rel]=$(sha256sum -- "$root/$rel" | cut -d' ' -f1)
    fi
  done < <(find "$root" -mindepth 0 -printf '%y %P\n' 2>/dev/null)
  if [ "$entries" -gt "$MAX_ENTRIES" ]; then
    REFUSE="dependency with more than $MAX_ENTRIES entries"; return 1
  fi
  DS_TOTAL=$total
  return 0
}

# files object {rel: hash} from the last dep_scan, keys sorted by jq -S
ds_files_json() {
  local rel
  if [ ${#DS[@]} -eq 0 ]; then printf '{}'; return 0; fi
  for rel in "${!DS[@]}"; do
    printf '%s\t%s\n' "$rel" "${DS[$rel]}"
  done | jq -Rn '[inputs | split("\t") | {(.[0]): .[1]}] | add'
}

build_lock() { # build_lock PROJECT -> LOCK on stdout (canonical, -S indent 2)
  local project="$1" name version dep_name dep_path dep_version rel files lock deps='{}'
  [ -f "$project/seed.toml" ] \
    || { REFUSE="no seed.toml in $project"; return 1; }
  parse_toml "$project/seed.toml" || return 1
  name="${TOML_VAL[package|name]:-}"
  version="${TOML_VAL[package|version]:-}"
  if ! [[ "$name" =~ $NAME_RE ]]; then
    REFUSE="invalid package name: $name"; return 1
  fi
  if ! [[ "$version" =~ $VER_RE ]]; then
    REFUSE="invalid version: $version"; return 1
  fi
  while IFS=$'\t' read -r dep_name dep_path; do
    [ -n "$dep_name" ] || continue
    if ! [[ "$dep_name" =~ $NAME_RE ]]; then
      REFUSE="invalid dependency name: $dep_name"; return 1
    fi
    check_path "$dep_path" || return 1
    rel="$NORM"
    no_symlink_chain "$project" "$rel" || return 1
    DS_ALL=0 dep_scan "$project/$rel" || return 1
    files=$(ds_files_json)
    dep_version=""
    if [ -f "$project/$rel/seed.toml" ]; then
      parse_toml "$project/$rel/seed.toml" || return 1
      dep_version="${TOML_VAL[package|version]:-}"
      if [ -n "$dep_version" ] && ! [[ "$dep_version" =~ $VER_RE ]]; then
        REFUSE="invalid dependency version for $dep_name: $dep_version"; return 1
      fi
    fi
    deps=$(jq -S --arg n "$dep_name" --arg p "$rel" --arg v "$dep_version" \
      --argjson f "$files" \
      '. + {($n): {files: $f, path: $p, version: $v}}' <<< "$deps")
  done < <(toml_keys dependencies)
  lock=$(jq -S --indent 2 --arg name "$name" --arg version "$version" \
    --argjson deps "$deps" \
    '{dependencies: $deps, package: {name: $name, version: $version}}' <<< '{}')
  printf '%s\n' "$lock"
}

lock_writer() { # lock_writer PROJECT CMD... — serializes writers
  local project="$1"; shift
  local path="$project/.seed.lock.writer"
  if [ -L "$path" ]; then REFUSE="write lock is not a regular file"; return 1; fi
  : >> "$path"
  (
    flock 9 || exit 1
    "$@"
  ) 9>"$path"
}

# write_lock_atomic PROJECT TEXTFILE — seed.lock via tmp+rename
write_lock_atomic() {
  local project="$1" textfile="$2" tmp
  tmp=$(mktemp -- "$project/.seed.lock-XXXXXXXX") || return 1
  cp -- "$textfile" "$tmp" || { rm -f -- "$tmp"; return 1; }
  mv -T -- "$tmp" "$project/seed.lock" || { rm -f -- "$tmp"; return 1; }
}

cmd_resolve() {
  local project="$1" text digest deps sources
  text=$(mktemp) || exit 1
  build_lock "$project" > "$text" 2>/dev/null || { rm -f -- "$text"; refused; }
  digest=$(sha256sum < "$text" | cut -d' ' -f1)
  deps=$(jq '.dependencies | length' < "$text")
  sources=$(jq '[.dependencies[].files | length] | add // 0' < "$text")
  lock_writer "$project" write_lock_atomic "$project" "$text" || { rm -f -- "$text"; refused; }
  rm -f -- "$text"
  echo "seed deps: $deps dependency(s), $sources source(s), lock ${digest:0:16}"
}

validate_lock_text() { # validate_lock_text TEXTFILE — REFUSE on format problems
  local textfile="$1" entry rel hash name
  jq -e 'type == "object" and (.package | type) == "object"' < "$textfile" >/dev/null \
    || { REFUSE="invalid lock: missing package"; return 1; }
  name=$(jq -r '.package.name // empty' < "$textfile")
  [[ "$name" =~ $NAME_RE ]] || { REFUSE="invalid lock: package name"; return 1; }
  name=$(jq -r '.package.version // empty' < "$textfile")
  [[ "$name" =~ $VER_RE ]] || { REFUSE="invalid lock: version"; return 1; }
  jq -e '.dependencies | type == "object"' < "$textfile" >/dev/null \
    || { REFUSE="invalid lock: dependencies"; return 1; }
  jq -e '.dependencies | to_entries | all((.value | type) == "object" and (.value.path | type) == "string")' \
    < "$textfile" >/dev/null || { REFUSE="invalid lock: dependency"; return 1; }
  while IFS=$'\t' read -r entry rel; do
    [[ "$entry" =~ $NAME_RE ]] || { REFUSE="invalid lock: dependency"; return 1; }
    check_path "$rel" || return 1
    [ "$NORM" = "$rel" ] || { REFUSE="invalid lock: dependency path"; return 1; }
  done < <(jq -r '.dependencies | to_entries[] | [.key, .value.path] | @tsv' < "$textfile")
  jq -e '.dependencies | to_entries | all((.value.files | type) == "object" and (.value.files | length) <= '"$MAX_FILES"')' \
    < "$textfile" >/dev/null || { REFUSE="invalid lock: files"; return 1; }
  while IFS=$'\t' read -r rel hash; do
    if [ -z "$rel" ] || [ "$rel" = "." ] || [[ "$rel" != *.sd ]] \
       || ! [[ "$hash" =~ ^[0-9a-f]{64}$ ]]; then
      REFUSE="invalid lock: file or hash"; return 1
    fi
    check_path "$rel" || return 1
    [ "$NORM" = "$rel" ] || { REFUSE="invalid lock: file or hash"; return 1; }
  done < <(jq -r '.dependencies[].files | to_entries[] | [.key, .value] | @tsv' < "$textfile")
  jq -e '.binaries? // {} | type == "object"' < "$textfile" >/dev/null \
    || { REFUSE="invalid lock: binaries"; return 1; }
  while IFS=$'\t' read -r entry hash; do
    if [ -z "$entry" ] || [ "$entry" = "." ] || [ "$entry" = ".." ] \
       || [ "$(basename -- "$entry")" != "$entry" ] \
       || ! [[ "$hash" =~ ^[0-9a-f]{64}$ ]]; then
      REFUSE="invalid lock: binary or hash"; return 1
    fi
  done < <(jq -r '.binaries? // {} | to_entries[] | [.key, .value] | @tsv' < "$textfile")
  return 0
}

dep_path_of() { jq -r --arg n "$1" '.dependencies[$n].path' < "$2"; }
files_json_of() { jq -cS --arg n "$1" '.dependencies[$n].files' < "$2"; }

# verify_store_entry STORE_DIR ENTRY FILESJSON — content vs lock, extras refused
verify_store_entry() {
  local store="$1" entry="$2" want="$3" rel hash extra missing
  DS_ALL=1 dep_scan "$store/$entry" || return 1
  local have
  have=$(ds_files_json)
  extra=$(comm -13 <(jq -r 'keys[]' <<< "$want" | sort) <(jq -r 'keys[]' <<< "$have" | sort) | head -1)
  missing=$(comm -23 <(jq -r 'keys[]' <<< "$want" | sort) <(jq -r 'keys[]' <<< "$have" | sort) | head -1)
  if [ -n "$extra" ]; then REFUSE="extra file in store: $extra"; return 1; fi
  if [ -n "$missing" ]; then REFUSE="missing file in store: $missing"; return 1; fi
  while IFS=$'\t' read -r rel hash; do
    if [ "${DS[$rel]:-}" != "$hash" ]; then
      REFUSE="hash of $rel does not match in the store"; return 1
    fi
  done < <(jq -r 'to_entries[] | [.key, .value] | @tsv' <<< "$want")
  return 0
}

tree_hash12() { sha256sum <<< "$1" | cut -d' ' -f1 | cut -c1-12; }

cmd_install() {
  local project="$1" store="$2" lock current text name dep files target digest staging rel
  [ -f "$project/seed.lock" ] || { REFUSE="no seed.lock in $project; run resolve"; refused; }
  lock="$project/seed.lock"
  text=$(mktemp) || exit 1
  validate_lock_text "$lock" || { rm -f -- "$text"; refused; }
  current=$(mktemp) || { rm -f -- "$text"; exit 1; }
  build_lock "$project" > "$current" 2>/dev/null || { rm -f -- "$text" "$current"; refused; }
  if [ "$(jq -cS '{package, dependencies}' < "$lock")" \
       != "$(jq -cS '{package, dependencies}' < "$current")" ]; then
    rm -f -- "$text" "$current"
    REFUSE="manifest or dependencies differ from seed.lock; run resolve"; refused
  fi
  rm -f -- "$current"
  # snapshot check before touching the store
  while IFS= read -r name; do
    files=$(files_json_of "$name" "$lock")
    local relpath; relpath=$(dep_path_of "$name" "$lock")
    no_symlink_chain "$project" "$relpath" || { rm -f -- "$text"; refused; }
    DS_ALL=0 dep_scan "$project/$relpath" || { rm -f -- "$text"; refused; }
    if [ "$(ds_files_json | jq -cS .)" != "$(jq -cS . <<< "$files")" ]; then
      rm -f -- "$text"
      REFUSE="content changed during installation: $name"; refused
    fi
  done < <(jq -r '.dependencies | keys[]' < "$lock")
  mkdir -p -- "$store" || refused
  local -a done_paths=()
  while IFS= read -r name; do
    files=$(files_json_of "$name" "$lock")
    local relpath depdir; relpath=$(dep_path_of "$name" "$lock")
    digest=$(tree_hash12 "$files")
    # tree hash binds the whole dependency record
    digest=$(tree_hash12 "$(jq -cS --arg n "$name" --arg p "$relpath" --argjson f "$files" \
      '{files: $f, path: $p, version: ""}' <<< '{}')")
    target="$store/$name-$digest"
    done_paths+=("$target")
    if [ -e "$target" ] || [ -L "$target" ]; then
      verify_store_entry "$store" "$name-$digest" "$files" \
        || { rm -f -- "$text"; refused; }
      continue
    fi
    staging=$(mktemp -d -- "$store/.staging-${digest}-XXXXXXXX") || { rm -f -- "$text"; exit 1; }
    while IFS=$'\t' read -r rel _; do
      mkdir -p "$(dirname -- "$staging/$rel")"
      cp -- "$project/$relpath/$rel" "$staging/$rel" || { rm -f -- "$text"; exit 1; }
    done < <(jq -r 'keys[]' <<< "$files" | awk '{print $0"\t-"}')
    if [ ! -d "$target" ]; then
      mv -T -- "$staging" "$target" || { rm -rf -- "$staging"; rm -f -- "$text"; exit 1; }
    fi
    rm -rf -- "$staging" 2>/dev/null
    verify_store_entry "$store" "$name-$digest" "$files" \
      || { rm -f -- "$text"; refused; }
  done < <(jq -r '.dependencies | keys[]' < "$lock")
  rm -f -- "$text"
  local p
  for p in "${done_paths[@]}"; do echo "seed deps: store $p"; done
}

default_store() { # default_store [user]
  local as_user=""
  if [ "${1:-}" = "user" ]; then as_user=1
  elif [ -n "${SEED_STORE_AS_USER:-}" ]; then [ "$SEED_STORE_AS_USER" = "1" ] && as_user=1 || as_user=0
  elif [ "$(id -u)" -ne 0 ]; then as_user=1
  else as_user=0; fi
  if [ "$as_user" = "1" ]; then
    printf '%s\n' "${XDG_DATA_HOME:-$HOME/.local/share}/seed"
  else
    printf '%s\n' "/usr/local/lib/seed"
  fi
}

read_bin_sha() { sha256sum -- "$1" | cut -d' ' -f1; }

cmd_install_bin() {
  local project="$1" binary="$2" store="$3" opt_target="${4:-x86_64-linux}" opt_abi="${5:-seed-abi-1}" name version text sha digest bindir target staging lock
  text=$(mktemp) || exit 1
  if [ ! -f "$project/seed.toml" ]; then
    rm -f -- "$text"; REFUSE="no seed.toml in $project"; refused
  fi
  if ! parse_toml "$project/seed.toml"; then
    rm -f -- "$text"; refused
  fi
  name="${TOML_VAL[package|name]:-}"
  version="${TOML_VAL[package|version]:-}"
  if ! [[ "$name" =~ $NAME_RE ]] || ! [[ "$version" =~ $VER_RE ]]; then
    rm -f -- "$text"; REFUSE="invalid manifest to install binary"; refused
  fi
  if ! [[ "$opt_target" =~ ^[A-Za-z0-9_.-]+$ ]] || \
     ! [[ "$opt_abi" =~ ^[A-Za-z0-9_.-]+$ ]]; then
    rm -f -- "$text"; REFUSE="invalid target or abi for install-bin"; refused
  fi
  [ -f "$binary" ] && [ ! -L "$binary" ] \
    || { rm -f -- "$text"; REFUSE="invalid binary: $binary"; refused; }
  lock="$project/seed.lock"
  # initial lock state under the writer lock
  local -a initial=()
  capture_lock_state() {
    if [ -f "$lock" ]; then
      validate_lock_text "$lock" || return 1
      jq -cS '{package, dependencies}' < "$lock" > "$text.initial" || return 1
      if [ "$(jq -cS .package < "$lock")" != "$(jq -c -n --arg n "$name" --arg v "$version" '{name:$n, version:$v}')" ]; then
        REFUSE="manifest package differs from lock"; return 1
      fi
      printf 'yes' > "$text.exists"
    else
      printf 'no' > "$text.exists"
      : > "$text.initial"
    fi
  }
  lock_writer "$project" capture_lock_state || { rm -f -- "$text"; refused; }
  sha=$(read_bin_sha "$binary")
  digest="${sha:0:12}"
  bindir="$store/bin"
  mkdir -p -- "$bindir" || { rm -f -- "$text"; refused; }
  [ -d "$bindir" ] && [ ! -L "$bindir" ] \
    || { rm -f -- "$text"; REFUSE="invalid bin directory or symlink"; refused; }
  target="$bindir/$name-$version-$opt_target-$opt_abi-$digest"
  staging=$(mktemp -- "$bindir/.staging-XXXXXXXX") || { rm -f -- "$text"; exit 1; }
  cp -- "$binary" "$staging" || { rm -f -- "$staging" "$text"; exit 1; }
  chmod 755 -- "$staging"
  if [ "$(read_bin_sha "$staging")" != "$sha" ]; then
    rm -f -- "$staging" "$text"
    REFUSE="binary changed during installation"; refused
  fi
  if [ ! -e "$target" ]; then
    ln -- "$staging" "$target" 2>/dev/null \
      || cp -- "$staging" "$target" || { rm -f -- "$staging" "$text"; exit 1; }
    chmod 755 -- "$target"
  fi
  if [ "$(read_bin_sha "$target")" != "$sha" ]; then
    rm -f -- "$staging" "$text"
    REFUSE="existing binary in store does not match"; refused
  fi
  rm -f -- "$staging"
  # register in the lock (only when a lock exists)
  register_bin() {
    if [ ! -f "$lock" ] && [ "$(cat "$text.exists")" = "yes" ]; then
      REFUSE="lock changed during binary installation"; return 1
    fi
    if [ -f "$lock" ]; then
      validate_lock_text "$lock" || return 1
      if [ "$(jq -cS '{package, dependencies}' < "$lock")" != "$(cat "$text.initial")" ]; then
        REFUSE="lock changed during binary installation"; return 1
      fi
      local newtext; newtext=$(mktemp) || return 1
      jq -S --indent 2 --arg b "$(basename -- "$target")" --arg h "$sha" \
        '.binaries = (.binaries // {}) | .binaries[$b] = $h' < "$lock" > "$newtext" || { rm -f -- "$newtext"; return 1; }
      write_lock_atomic "$project" "$newtext" || { rm -f -- "$newtext"; return 1; }
      rm -f -- "$newtext"
    fi
    return 0
  }
  lock_writer "$project" register_bin || { rm -f -- "$text"; refused; }
  rm -f -- "$text" "$text.exists" "$text.initial" 2>/dev/null
  echo "seed deps: store $target"
}

cmd_verify() {
  local project="$1" store="$2" lock text name entry files relpath digest problems=() want rel hash bfile h
  [ -f "$project/seed.lock" ] || { REFUSE="no seed.lock in $project"; refused; }
  lock="$project/seed.lock"
  validate_lock_text "$lock" || refused
  text=$(mktemp) || exit 1
  if ! build_lock "$project" > "$text" 2>/dev/null; then
    rm -f -- "$text"
    REFUSE="manifest or dependencies cannot be resolved"; refused
  fi
  if [ "$(jq -cS '{package, dependencies}' < "$lock")" \
       != "$(jq -cS '{package, dependencies}' < "$text")" ]; then
    rm -f -- "$text"
    REFUSE="manifest or dependencies differ from seed.lock; run resolve"; refused
  fi
  rm -f -- "$text"
  while IFS= read -r name; do
    if ! [[ "$name" =~ $NAME_RE ]]; then
      problems+=("invalid name in lock: $name"); continue
    fi
    files=$(files_json_of "$name" "$lock")
    digest=$(tree_hash12 "$(jq -cS --arg n "$name" --arg p "$(dep_path_of "$name" "$lock")" --argjson f "$files" \
      '{files: $f, path: $p, version: ""}' <<< '{}')")
    if ! verify_store_entry "$store" "$name-$digest" "$files"; then
      problems+=("$name: $REFUSE")
    fi
  done < <(jq -r '.dependencies | keys[]' < "$lock")
  # manifest package must match the lock
  local pkgname="" pkgversion=""
  if [ -f "$project/seed.toml" ] && parse_toml "$project/seed.toml"; then
    pkgname="${TOML_VAL[package|name]:-}"
    pkgversion="${TOML_VAL[package|version]:-}"
  fi
  if [ "$(jq -cS .package < "$lock")" != "$(jq -c -n --arg n "$pkgname" --arg v "$pkgversion" '{name:$n, version:$v}')" ]; then
    problems+=('manifest package differs from lock')
  fi
  local want_prefix="$pkgname-$pkgversion-"
  local bindir="$store/bin"
  if [ -e "$bindir" ] || [ -L "$bindir" ]; then
    if [ ! -d "$bindir" ] || [ -L "$bindir" ]; then
      problems+=('bin: invalid directory or symlink')
    else
      while IFS=$'\t' read -r entry hash; do
        if [ ! -f "$bindir/$entry" ] || [ -L "$bindir/$entry" ]; then
          problems+=("bin: $entry from the lock is not in the store")
        elif [ "$(read_bin_sha "$bindir/$entry")" != "$hash" ]; then
          problems+=("bin: $entry does not match the lock")
        fi
      done < <(jq -r '.binaries? // {} | to_entries[] | [.key, .value] | @tsv' < "$lock")
      while IFS= read -r bfile; do
        local base; base=$(basename -- "$bfile")
        if [[ "$base" == .staging-* ]]; then
          problems+=("bin: forgotten staging $base"); continue
        fi
        h="${base##*-}"
        stem="${base%-*}"
        if [ -z "$stem" ] || [ "$stem" = "$base" ] || [ ${#h} -ne 12 ]; then
          problems+=("bin: name without hash12: $base"); continue
        fi
        if [ -n "$want_prefix" ] && [[ "$base" != "$want_prefix"* ]]; then
          problems+=("bin: $base is not from the package (expected ${want_prefix}…)"); continue
        fi
        if [ "${h}" != "$(read_bin_sha "$bfile" | cut -c1-12)" ]; then
          problems+=("bin: content of $base does not match")
        fi
      done < <(find "$bindir" -mindepth 1 -maxdepth 1 2>/dev/null | sort)
    fi
  else
    if [ "$(jq '.binaries? // {} | length' < "$lock")" -gt 0 ]; then
      problems+=('bin: missing directory')
    fi
  fi
  if [ ${#problems[@]} -gt 0 ]; then
    local joined
    joined="$(printf '%s; ' "${problems[@]}")"
    echo "seed deps: inconsistent store — ${joined%; }" >&2
    exit 1
  fi
  local deps_count
  deps_count=$(jq '.dependencies | length' < "$lock")
  echo "seed deps: store matches the lock ($deps_count dependency(ies))"
}

main() {
  local argv=("$@") store positionals=() a i rest=() opt_target="x86_64-linux" opt_abi="seed-abi-1"
  _extract_store() { # sets store/positionals from remaining args
    store=""; positionals=()
    while [ $# -gt 0 ]; do
      a="$1"
      case "$a" in
        --store) [ $# -ge 2 ] || { REFUSE="--store requires a directory"; refused; }
                 store="$2"; shift 2 ;;
        --store=*) store="${a#--store=}"; shift ;;
        --target) [ $# -ge 2 ] || { REFUSE="--target requires a value"; refused; }
                  opt_target="$2"; shift 2 ;;
        --target=*) opt_target="${a#--target=}"; shift ;;
        --abi) [ $# -ge 2 ] || { REFUSE="--abi requires a value"; refused; }
               opt_abi="$2"; shift 2 ;;
        --abi=*) opt_abi="${a#--abi=}"; shift ;;
        --*) shift ;;
        *) positionals+=("$a"); shift ;;
      esac
    done
  }
  if [ ${#argv[@]} -ge 2 ] && [ "${argv[0]}" = "verify" ]; then
    _extract_store "${argv[@]:1}"
    [ -n "$store" ] || store=$(default_store)
    cmd_verify "${argv[1]}" "$store"
    return 0
  fi
  if [ ${#argv[@]} -ge 1 ] && [ "${argv[0]}" = "--print-store" ]; then
    local user=""
    for a in "${argv[@]:1}"; do [ "$a" = "--user" ] && user="user"; done
    default_store "$user"
    return 0
  fi
  if [ ${#argv[@]} -ge 2 ] && [ "${argv[0]}" = "install-bin" ]; then
    _extract_store "${argv[@]:1}"
    [ ${#positionals[@]} -ge 2 ] || {
      echo "usage: seeddeps.sh install-bin DIR BIN [--store DIR] [--target TRIPLE] [--abi ABI]" >&2; return 2; }
    [ -n "$store" ] || store=$(default_store)
    cmd_install_bin "${positionals[0]}" "${positionals[1]}" "$store" \
      "$opt_target" "$opt_abi"
    return 0
  fi
  if [ ${#argv[@]} -ge 2 ] && [ "${argv[0]}" = "install" ]; then
    _extract_store "${argv[@]:1}"
    [ -n "$store" ] || store=$(default_store)
    cmd_install "${argv[1]}" "$store"
    return 0
  fi
  if [ ${#argv[@]} -eq 2 ] && [ "${argv[0]}" = "resolve" ]; then
    cmd_resolve "${argv[1]}"
    return 0
  fi
  echo "usage: seeddeps.sh resolve|install|install-bin|verify ..." >&2
  return 2
}

main "$@"

#!/usr/bin/env bash
# Scrup — copia un binario + las dependencias (NEEDED) que el runtime flatpak
# no provee. Uso interno de bundle_libmpv.sh.
#
# Uso:  collect_deps.sh <binario> <destino>
set -uo pipefail
trap 'exit 1' PIPE

SRC="${1:?Uso: collect_deps.sh <binario> <destino>}"
DEST="${2:?Uso: collect_deps.sh <binario> <destino>}"

# Directorio de libs del runtime GNOME 50 (org.gnome.Platform).
RUNTIME_LIB="$(flatpak info --show-location org.gnome.Platform//50 2>/dev/null)/files/lib/x86_64-linux-gnu"
if [ ! -d "$RUNTIME_LIB" ]; then
  echo "ERROR: no se encuentra el runtime org.gnome.Platform//50 ($RUNTIME_LIB)." >&2
  exit 1
fi

# Cache ldconfig del host en un archivo temporal (evita ARG_MAX en awk).
LCONFIG_CACHE="$(mktemp)"
trap 'rm -f "$LCONFIG_CACHE"' EXIT
ldconfig -p 2>/dev/null > "$LCONFIG_CACHE"

# patchelf: busca el binario empaquetado en el repo o uno de sistema.
PATCHELF="${PATCHELF:-}"
if [ -z "$PATCHELF" ]; then
  for cand in "$(dirname "$0")/patchelf" "$(command -v patchelf 2>/dev/null)"; do
    if [ -n "$cand" ] && [ -x "$cand" ]; then PATCHELF="$cand"; break; fi
  done
fi
if [ -z "$PATCHELF" ]; then
  echo "ERROR: patchelf no disponible (busca linux/flatpak/patchelf o el de sistema)." >&2
  exit 1
fi

# Busca "<name> " (tras TAB) en la cache y devuelve el path tras "=> ".
# awk lee del archivo (nunca de stdin) → no interfiere con el BFS del caller.
resolve() {
  local name="$1"
  awk -v n="$name" -v cache="$LCONFIG_CACHE" '
    BEGIN {
      while ((getline line < cache) > 0) {
        if (index(line, n " ") == 2) {
          sub(/.*=> /, "", line)
          print line
          close(cache)
          exit 0
        }
      }
      close(cache)
      exit 1
    }' < /dev/null
}

# Copia la lib con su SONAME (dereferencia symlinks, conserva nombre).
have() { [ -e "$DEST/$1" ]; }

# Corrige NEEDED con ruta absoluta y elimina RPATH/RUNPATH del host (no existen
# en /app dentro del sandbox; impiden que DL resuelva via LD_LIBRARY_PATH).
run_patchelf() {
  local f="$1"
  local rp
  rp="$(readelf -d "$f" 2>/dev/null | grep NEEDED | sed -n 's#.*\(\[/[^]]*\]\).*#\1#p' | sed -n '1p')"
  if [ -n "$rp" ]; then
    local old new
    old="${rp:1:${#rp}-2}"
    new="$(basename "$old")"
    echo "  patchelf: $f ($old -> $new)"
    "$PATCHELF" --replace-needed "$old" "$new" "$f"
  fi
  if readelf -d "$f" 2>/dev/null | grep -qE 'RUNPATH|RPATH'; then
    echo "  patchelf: $f (--remove-rpath)"
    "$PATCHELF" --remove-rpath "$f"
  fi
}

copy_lib() {
  local name="$1"
  local real
  real="$(resolve "$name")"
  if [ -z "$real" ] || [ ! -r "$real" ]; then
    echo "  AVISO: $name no resuelto en el host" >&2
    return 1
  fi
  cp -fL "$real" "$DEST/$name"
  run_patchelf "$DEST/$name"
}

# Copia el binario raíz bajo su SONAME real.
ROOT_SONAME="$(readelf -d "$SRC" 2>/dev/null | grep SONAME | sed -E 's/.*\[([^]]+)\]/\1/')"
ROOT_SONAME="${ROOT_SONAME:-$(basename "$SRC")}"
echo "  + $ROOT_SONAME (raíz)"
cp -fL "$SRC" "$DEST/$ROOT_SONAME"
run_patchelf "$DEST/$ROOT_SONAME"

# Expande una lib en sus dependencias NEEDED (árbol/BFS).
declare -a queue=("$DEST/$ROOT_SONAME")
declare -A seen=()
while [ "${#queue[@]}" -gt 0 ]; do
  lib="${queue[0]}"; queue=("${queue[@]:1}")
  [ -n "${seen[$lib]:-}" ] && continue
  seen[$lib]=1
  # Resuelve la ruta real: ya copiada en DEST, o en el host.
  full="$lib"
  [ -e "$full" ] || full="$DEST/$lib"
  [ -e "$full" ] || full="$(resolve "$lib" 2>/dev/null)"
  [ -n "$full" ] || continue
  while read -r need; do
    [ -z "$need" ] && continue
    need="${need##*/}"
    # Si el runtime ya la provee con ese SONAME exacto, no hay que empaquetarla.
    # OJO: un glob (p.ej. libbz2.so.1.0*) matchearía libbz2.so.1.0.8 y dejaría
    # fuera la versión exacta que pide el loader.
    if [ -e "$RUNTIME_LIB/$need" ]; then
      continue
    fi
    if ! have "$need"; then
      echo "  + $need"
      copy_lib "$need" || continue
    fi
    queue+=("$need")
  done < <(readelf -d "$full" 2>/dev/null | grep NEEDED | sed -E 's/.*\[([^]]+)\]/\1/')
done
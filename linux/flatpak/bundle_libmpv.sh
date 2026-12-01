#!/usr/bin/env bash
# Scrup — empaqueta libmpv (host) + sus dependencias para el sandbox flatpak.
#
# El runtime org.gnome.Platform NO provee libmpv, y su ffmpeg (libavcodec 61)
# es más viejo que el de muchas distros (Arch/CachyOS: 63), por lo que la
# libmpv del sistema no resuelve sus deps dentro del sandbox.
#
# Solución: copiar libmpv y SOLO las dependencias de su árbol que faltan en el
# runtime a tools/libmpv/, y desde scrup-launcher exportar
# LIBMPV_LIBRARY_PATH + LD_LIBRARY_PATH para que media_kit las cargue.
#
# Uso:  bash linux/flatpak/bundle_libmpv.sh <bundle>
#   donde <bundle> = build/linux/x64/release/bundle (contiene tools/).
set -euo pipefail

BUNDLE="${1:?Uso: bundle_libmpv.sh <bundle>}"
DEST="$BUNDLE/tools/libmpv"
mkdir -p "$DEST"
rm -f "$DEST"/*

# libmpv del host (dereferencia enlace simbólico, conserva el SONAME).
LCONF="$(mktemp)"
trap 'rm -f "$LCONF"' EXIT
ldconfig -p 2>/dev/null > "$LCONF" || true
MPV_LIB="$(awk '/libmpv\.so\.2/{print $NF; exit}' "$LCONF")"
if [ -z "$MPV_LIB" ] || [ ! -r "$MPV_LIB" ]; then
  echo "ERROR: no se encontró libmpv.so.2 en el sistema." >&2
  exit 1
fi

"$(dirname "$0")/collect_deps.sh" "$MPV_LIB" "$DEST"

chmod +x "$DEST"/* 2>/dev/null || true
echo "==> libmpv empaquetado en $DEST:"
du -sh "$DEST"
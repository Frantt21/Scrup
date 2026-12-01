#!/usr/bin/env bash
# Scrup - descarga los binarios sidecar (yt-dlp + ffmpeg) para la plataforma actual.
# Uso:  bash tool/fetch_binaries.sh
# Salida: bin/<windows|linux|macos>/{yt-dlp, ffmpeg/ffmpeg, ffprobe}
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$ROOT/bin"

# --- Detectar plataforma -----------------------------------------------------
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) PLATFORM="windows"; EXT=".exe" ;;
  Linux*)               PLATFORM="linux";   EXT="" ;;
  Darwin*)              PLATFORM="macos";   EXT="" ;;
  *) echo "Plataforma no soportada: $(uname -s)"; exit 1 ;;
esac

DEST="$BIN/$PLATFORM"
mkdir -p "$DEST/ffmpeg"

echo "==> Plataforma: $PLATFORM  (destino: $DEST)"

# --- yt-dlp ---------------------------------------------------------------
# El asset "yt-dlp" es un zipapp que exige Python >= 3.11 en el sistema;
# usamos losbinario standalone (PyInstaller) para no depender del Python del runner.
case "$PLATFORM" in
  windows) YTDLP_ASSET="yt-dlp.exe" ;;
  macos)   YTDLP_ASSET="yt-dlp_macos" ;;
  linux)
    case "$(uname -m)" in
      aarch64|arm64) YTDLP_ASSET="yt-dlp_linux_aarch64" ;;
      # yt-dlp no publica standalone suelto para armv7 (solo .zip): el
      # zipapp genérico es el único asset directamente ejecutable.
      armv7l|armv6l) YTDLP_ASSET="yt-dlp" ;;
      *)             YTDLP_ASSET="yt-dlp_linux" ;;
    esac
    ;;
esac
YTDLP_URL="https://github.com/yt-dlp/yt-dlp/releases/latest/download/$YTDLP_ASSET"
echo "==> Descargando yt-dlp ($YTDLP_ASSET)..."
curl -L --fail --retry 3 --progress-bar -o "$DEST/yt-dlp$EXT" "$YTDLP_URL"
chmod +x "$DEST/yt-dlp$EXT" 2>/dev/null || true
"$DEST/yt-dlp$EXT" --version

# --- ffmpeg ---------------------------------------------------------------
case "$PLATFORM" in
  windows)
    # Build esencial (gyan.dev): ffmpeg-release-essentials.zip
    ZIP="$DEST/ffmpeg-tmp.zip"
    echo "==> Descargando ffmpeg (gyan.dev essentials)..."
    curl -L --fail --progress-bar -o "$ZIP" "https://www.gyan.dev/ffmpeg/builds/ffmpeg-release-essentials.zip"
    # Extraer solo los binarios
    rm -f "$DEST/ffmpeg/ffmpeg$EXT" "$DEST/ffmpeg/ffprobe$EXT"
    unzip -j -o "$ZIP" "*/bin/ffmpeg.exe" "*/bin/ffprobe.exe" -d "$DEST/ffmpeg" >/dev/null
    rm -f "$ZIP"
    ;;
  linux)
    # Build estático (BtbN, GitHub releases; johnvansickle.com da timeouts en CI).
    case "$(uname -m)" in
      x86_64|amd64) FFMPEG_ARCH="linux64" ;;
      aarch64|arm64) FFMPEG_ARCH="linuxarm64" ;;
      *) echo "Arquitectura Linux no soportada para ffmpeg: $(uname -m)"; exit 1 ;;
    esac
    TAR="$DEST/ffmpeg-tmp.tar.xz"
    FFMPEG_URL="https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-${FFMPEG_ARCH}-gpl.tar.xz"
    echo "==> Descargando ffmpeg (BtbN ${FFMPEG_ARCH})..."
    curl -L --fail --retry 3 --progress-bar -o "$TAR" "$FFMPEG_URL"
    rm -f "$DEST/ffmpeg/ffmpeg" "$DEST/ffmpeg/ffprobe"
    tar -xJf "$TAR" -C "$DEST/ffmpeg" --strip-components=2 --wildcards "*/bin/ffmpeg" "*/bin/ffprobe"
    rm -f "$TAR"
    if [ ! -x "$DEST/ffmpeg/ffmpeg" ] || [ ! -x "$DEST/ffmpeg/ffprobe" ]; then
      echo "ERROR: la extracción de ffmpeg no produjo los binarios esperados" >&2
      exit 1
    fi
    ;;
  macos)
    # Build de evermeet: ffmpeg-x.x.zip (x86_64) - para Apple Silicon usa homebrew
    ZIP="$DEST/ffmpeg-tmp.zip"
    echo "==> Descargando ffmpeg (evermeet)..."
    # Normaliza la versión a formato mayor.menor (evermeet no publica patches)
    FFMPEG_VERSION=$(curl -s "https://evermeet.cx/ffmpeg/info/ffmpeg/release" | grep -o '"version":"[^"]*"' | head -1 | cut -d'"' -f4 | awk -F. '{print $1"."$2}')
    FFMPEG_VERSION="${FFMPEG_VERSION:-7.1}"
    echo "    ffmpeg versión: $FFMPEG_VERSION"
    curl -L --fail --progress-bar -o "$ZIP" "https://evermeet.cx/ffmpeg/getrelease/ffmpeg/$FFMPEG_VERSION"
    rm -f "$DEST/ffmpeg/ffmpeg" "$DEST/ffmpeg/ffprobe"
    unzip -j -o "$ZIP" -d "$DEST/ffmpeg" >/dev/null
    # ffprobe viene en un zip separado en evermeet
    curl -L --fail --progress-bar -o "$ZIP" "https://evermeet.cx/ffmpeg/getrelease/ffprobe/$FFMPEG_VERSION"
    unzip -j -o "$ZIP" -d "$DEST/ffmpeg" >/dev/null
    rm -f "$ZIP"
    echo "    Nota: en Apple Silicon (arm64) considera instalar ffmpeg vía homebrew: brew install ffmpeg"
    ;;
esac

chmod +x "$DEST/ffmpeg/ffmpeg" "$DEST/ffmpeg/ffprobe" 2>/dev/null || true
echo "==> ffmpeg:"
"$DEST/ffmpeg/ffmpeg" -version | head -1

# --- deno (runtime JS de yt-dlp) -----------------------------------------
# yt-dlp 2026+ deprecó la extracción de YouTube sin runtime JS ("some formats
# may be missing"). deno en el PATH del subproceso mantiene la extracción
# completa. Es OPCIONAL: si falla la descarga, la app sigue funcionando (la
# extracción sin JS aún funciona, solo degradada).
ARCH="$(uname -m)"
case "$PLATFORM/$ARCH" in
  windows/x86_64) DENO_TARGET="x86_64-pc-windows-msvc" ;;
  linux/x86_64)   DENO_TARGET="x86_64-unknown-linux-gnu" ;;
  linux/aarch64)  DENO_TARGET="aarch64-unknown-linux-gnu" ;;
  macos/arm64)    DENO_TARGET="aarch64-apple-darwin" ;;
  macos/x86_64)   DENO_TARGET="x86_64-apple-darwin" ;;
  *) echo "==> deno: arquitectura no soportada ($ARCH), se omite (extracción sin runtime JS, degradada)"; DENO_TARGET="" ;;
esac
if [ -n "$DENO_TARGET" ]; then
  ZIP="$DEST/deno-tmp.zip"
  echo "==> Descargando deno ($DENO_TARGET)..."
  curl -L --fail --progress-bar -o "$ZIP" "https://github.com/denoland/deno/releases/latest/download/deno-$DENO_TARGET.zip" \
    && rm -f "$DEST/deno$EXT" \
    && unzip -j -o "$ZIP" "deno$EXT" -d "$DEST" >/dev/null \
    && chmod +x "$DEST/deno$EXT" 2>/dev/null || true
  rm -f "$ZIP"
  if [ -x "$DEST/deno$EXT" ]; then
    echo "==> deno:"
    "$DEST/deno$EXT" --version 2>/dev/null | head -1 || echo "    (no se pudo ejecutar; se usará el runtime del sistema si existe)"
  else
    echo "==> deno: descarga fallida (opcional); la extracción de YouTube puede degradarse"
  fi
fi

echo "==> Listo. Binarios en $DEST"

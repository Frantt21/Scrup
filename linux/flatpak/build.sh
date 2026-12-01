#!/usr/bin/env bash
# Scrup — build del paquete flatpak (Linux).
#
# Requiere: flutter (SDK), flatpak y flatpak-builder.
#   # Fedora
#   sudo dnf install flatpak flatpak-builder
#   # Arch/CachyOS
#   sudo pacman -S flatpak
#   flatpak install -y flathub org.gnome.Sdk//50
#
# Uso (desde la raíz del repo):
#   bash linux/flatpak/build.sh
#
# Resultado:
#   - Bundle publicable (el asset que subes a la release y que descarga
#     install-linux.sh): release/com.scrup.scrup.flatpak
#   - App instalada para el usuario actual:  flatpak run com.scrup.scrup
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
cd "$ROOT"

APP_ID="com.scrup.scrup"

if [ "$(uname -s)" != "Linux" ]; then
  echo "ERROR: el build de flatpak solo puede ejecutarse en Linux." >&2
  exit 1
fi
for tool in flutter flatpak flatpak-builder; do
  command -v "$tool" >/dev/null || { echo "Falta: $tool" >&2; exit 1; }
done

MANIFEST="linux/flatpak/com.scrup.scrup.yml"
BUNDLE="build/linux/x64/release/bundle"
BUILD_DIR="build/flatpak"
REPO_DIR="build/flatpak-repo"
# Bundle .flatpak que se publica como asset de la release. El nombre debe
# coincidir con el que busca install-linux.sh (primer asset *.flatpak).
FLATPAK_OUT="release/$APP_ID.flatpak"
# Al instalar el bundle, flatpak resuelve el runtime org.gnome.Platform desde
# esta URL si el usuario no tiene el remoto flathub.
FLATHUB_REPO="https://dl.flathub.org/repo/flathub.flatpakrepo"

# 1) Bundle de release.
flutter build linux --release

# 2) Sidecars (yt-dlp + ffmpeg + deno) dentro del bundle: en flatpak /app es
#    de solo lectura y el app no puede autodescargarlos (las rutas se inyectan
#    desde scrup-launcher).
bash tool/fetch_binaries.sh
# tools/ se regenera ENTERO: `flutter build linux` no limpia lo que ya hubiera
# ahí, y si alguna vez se ha ejecutado la app desde el bundle nativo,
# binaries.dart deja restos en tools/ (p. ej. ffmpeg-static.tar, ~40 MB) que
# acabarían dentro del flatpak publicado.
rm -rf "$BUNDLE/tools"
mkdir -p "$BUNDLE/tools"
cp -f bin/linux/yt-dlp "$BUNDLE/tools/"
cp -f bin/linux/deno "$BUNDLE/tools/" 2>/dev/null || true
cp -a bin/linux/ffmpeg "$BUNDLE/tools/"
chmod +x "$BUNDLE/tools/yt-dlp" "$BUNDLE/tools/deno" \
  "$BUNDLE/tools/ffmpeg/ffmpeg" "$BUNDLE/tools/ffmpeg/ffprobe"

# 2b) libmpv ya NO se empaqueta desde el host: el manifest lo compila como
#     módulo (mpv 0.36 + parche) contra el ffmpeg del runtime GNOME, que es
#     glibc-compatible. La dependencia queda reproducida en el build.

# 3) Build al repo ostree.
#    Se construye UNA vez (--repo) y de ese repo salen tanto el bundle que se
#    publica como la instalación local, en vez de compilar dos veces
#    (--force-clean borra el build dir en cada pasada).
#    --disable-rofiles-fuse: systems sin /dev/fuse en el sandbox (CI, containers).
echo "==> Compilando (libmpv tarda; es lo más lento del build)..."
flatpak-builder --user --force-clean --disable-rofiles-fuse \
  --repo="$REPO_DIR" "$BUILD_DIR" "$MANIFEST"

# 3b) Bundle publicable. --runtime-repo incrusta la URL de flathub para que
#     flatpak instale el runtime org.gnome.Platform automáticamente al
#     instalar el bundle.
mkdir -p "$(dirname "$FLATPAK_OUT")"
echo "==> Generando $FLATPAK_OUT..."
flatpak build-bundle --runtime-repo="$FLATHUB_REPO" \
  "$REPO_DIR" "$FLATPAK_OUT" "$APP_ID" master

# 3c) Instalación local DESDE EL BUNDLE: así se prueba exactamente el fichero
#     que se publica. Se intenta `--reinstall` (válido con un bundle y conserva
#     los datos del usuario); solo si falla se desinstala y se reinstala, porque
#     un `flatpak uninstall` que falla (visto: "Fallo al desinstalar: El
#     directorio no está vacío") abortaba el script con `set -e` ANTES de
#     instalar y dejaba la app SIN instalar. `flatpak uninstall` NO borra los
#     datos del usuario (viven en ~/.var/app/com.scrup.scrup) salvo con
#     --delete-data.
if ! flatpak info --user "$APP_ID" >/dev/null 2>&1; then
  echo "==> Instalando el bundle..."
  flatpak install --user -y "$FLATPAK_OUT"
elif ! flatpak install --user --reinstall -y "$FLATPAK_OUT"; then
  echo "AVISO: '--reinstall' falló; se desinstala y se reinstala (datos intactos)." >&2
  flatpak uninstall --user -y "$APP_ID"
  flatpak install --user -y "$FLATPAK_OUT"
fi

# 3b) La entrada del menú del flatpak se exporta a
#     ~/.local/share/flatpak/exports/share/applications/. Si existe ADEMÁS una
#     entrada "de bundle" escrita a mano en ~/.local/share/applications/ (p. ej.
#     por linux/install.sh, o por una versión antigua de las instrucciones),
#     ENSOMBRECE a la del flatpak (mismo desktop-id, y ~/.local/share tiene
#     prioridad en XDG_DATA_DIRS). Si apunta a un bundle que ya no existe o a
#     un --branch equivocado, lanzar desde el menú no hace nada. Se retira (con
#     copia .bak) para que gane la del flatpak.
# OJO al invocar `flatpak list`: NO admite un patrón de app junto a --columns
# ("Demasiados argumentos", exit 1) y `| head -1` con `set -o pipefail` puede
# matar al escritor por SIGPIPE. Cualquiera de las dos cosas hace que el
# pipeline devuelva != 0 y, con `set -e`, el script aborte AQUÍ — justo después
# de instalar — sin llegar a retirar la entrada de menú obsoleta ni a refrescar
# las cachés. Por eso se listan todas las apps del usuario y filtra awk, que
# consume toda la entrada hasta EOF y se queda con la última coincidencia.
USER_APPS="$(flatpak list --user --app --columns=application,branch 2>/dev/null || true)"
BRANCH="$(printf '%s\n' "$USER_APPS" | awk -v id="$APP_ID" '$1 == id { b = $2 } END { print b }')"
BRANCH="${BRANCH:-master}"
STALE="$HOME/.local/share/applications/$APP_ID.desktop"
if [ -f "$STALE" ]; then
  if grep -q "flatpak run" "$STALE" && ! grep -q -- "--branch=$BRANCH" "$STALE"; then
    echo "==> Retirando la entrada de menú obsoleta: $STALE"
    echo "    (invocaba 'flatpak run' con una rama que no existe; se guarda copia en $STALE.bak)"
    mv "$STALE" "$STALE.bak"
  else
    echo "AVISO: existe $STALE y ensombrece la entrada del flatpak" >&2
    echo "       (mismo id en ~/.local/share/applications, que tiene prioridad)." >&2
  fi
fi

# Refresca las cachés de menú/iconos del escritorio (best-effort).
command -v update-desktop-database >/dev/null && \
  update-desktop-database "$HOME/.local/share/flatpak/exports/share/applications" \
    >/dev/null 2>&1 || true
if command -v kbuildsycoca6 >/dev/null; then
  kbuildsycoca6 >/dev/null 2>&1 || true
elif command -v kbuildsycoca5 >/dev/null; then
  kbuildsycoca5 >/dev/null 2>&1 || true
fi

# Verificación: la entrada del menú debe existir y apuntar al comando correcto.
EXPORTED="$HOME/.local/share/flatpak/exports/share/applications/$APP_ID.desktop"
if [ -f "$EXPORTED" ]; then
  echo "==> Entrada de menú: $EXPORTED"
  grep -m1 '^Exec=' "$EXPORTED" | sed 's/^/    /'
else
  echo "AVISO: no se exportó la entrada de menú ($EXPORTED)." >&2
  echo "       Prueba: flatpak run $APP_ID" >&2
fi

echo
echo "==> Scrup instalado (solo para este usuario)."
echo "    Bundle:     $FLATPAK_OUT ($(du -h "$FLATPAK_OUT" | cut -f1))"
echo "    Ejecutar:   flatpak run $APP_ID"
echo "    Actualizar: volver a lanzar este script (desinstala y reinstala solo)."
echo "    Desinstalar: flatpak uninstall --user $APP_ID"
echo "    Datos (BD, caché de audio): ~/.var/app/$APP_ID"
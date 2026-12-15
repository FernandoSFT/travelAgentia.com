#!/usr/bin/env bash
# Publica la web estática de TravelAgentIA en el directorio que sirve Caddy.
#
# No modifica la configuración de Caddy ni lo recarga: solo sustituye los
# ficheros del directorio del sitio, después de guardar una copia.
#
#   scripts/deploy-caddy.sh detect      Muestra dónde sirve Caddy TravelAgentIA (solo lectura).
#   scripts/deploy-caddy.sh check       Compila y muestra los cambios sin publicar.
#   scripts/deploy-caddy.sh apply       Compila, guarda copia y publica (pide confirmación).
#   scripts/deploy-caddy.sh rollback [copia]   Restaura la última copia o la indicada.
#
# Variables: SITE_ROOT (obligatoria salvo en detect), ENV_FILE (obligatoria en check/apply),
# REF (por defecto origin/main), CADDYFILE (por defecto /etc/caddy/Caddyfile),
# BACKUP_DIR (por defecto /var/backups/travelagentia), DOMAIN (por defecto travelagentia.com).
set -Eeuo pipefail
trap 'echo "ERROR: fallo inesperado en la línea $LINENO de $0." >&2' ERR

MODE="${1:-}"
DOMAIN="${DOMAIN:-travelagentia.com}"
REF="${REF:-origin/main}"
CADDYFILE="${CADDYFILE:-/etc/caddy/Caddyfile}"
BACKUP_DIR="${BACKUP_DIR:-/var/backups/travelagentia}"
PROGRAM_PATH="/programa-implementacion-ia-agencias-viajes-enero-2027/"
REPO_DIR="$(git -C "$(dirname "${BASH_SOURCE[0]}")" rev-parse --show-toplevel)"

die() { echo "ERROR: $*" >&2; exit 1; }
info() { echo "==> $*"; }

# Imprime "host<TAB>root" y "host<TAB>upstream:dial" de la configuración activa de Caddy.
caddy_sites() {
  command -v caddy >/dev/null || return 1
  [[ -r "$CADDYFILE" ]] || return 1
  caddy adapt --config "$CADDYFILE" --adapter caddyfile 2>/dev/null | python3 -I -c '
import json, sys
cfg = json.load(sys.stdin)
def walk(node, found):
    if isinstance(node, dict):
        if node.get("handler") == "vars" and "root" in node: found.add(("root", node["root"]))
        if node.get("handler") == "file_server" and "root" in node: found.add(("root", node["root"]))
        if node.get("handler") == "reverse_proxy":
            for u in node.get("upstreams", []): found.add(("upstream", u.get("dial", "")))
        for v in node.values(): walk(v, found)
    elif isinstance(node, list):
        for v in node: walk(v, found)
for srv in cfg.get("apps", {}).get("http", {}).get("servers", {}).values():
    for route in srv.get("routes", []):
        hosts = [h for m in route.get("match", []) for h in m.get("host", [])] or ["*"]
        found = set()
        walk(route.get("handle", []), found)
        for h in hosts:
            for kind, val in sorted(found):
                print(f"{h}\t{kind}:{val}")
'
}

require_site_root() {
  [[ -n "${SITE_ROOT:-}" ]] || die "Define SITE_ROOT con el directorio que sirve Caddy para $DOMAIN (usa: $0 detect)."
  local given="${SITE_ROOT%/}"
  SITE_ROOT="$(realpath -e "$SITE_ROOT")" || die "SITE_ROOT no existe."
  [[ -d "$SITE_ROOT" ]] || die "SITE_ROOT no es un directorio."
  case "$SITE_ROOT" in
    /|/root|/home|/var|/var/www|/srv|/usr|/usr/share|/etc|/opt|/tmp) die "SITE_ROOT=$SITE_ROOT es demasiado general.";;
  esac
  [[ "$SITE_ROOT" =~ ^/home/[^/]+$ ]] && die "SITE_ROOT=$SITE_ROOT es demasiado general."
  [[ -f "$SITE_ROOT/index.html" && -d "$SITE_ROOT/_astro" ]] \
    || die "$SITE_ROOT no parece una compilación de Astro (falta index.html o _astro/)."

  local sites
  if sites="$(caddy_sites)"; then
    local ours others
    ours="$(awk -F'\t' -v d="$DOMAIN" '$1 == d || $1 == "www." d' <<<"$sites" | grep -F "root:" | sed 's/.*root://' | sort -u || true)"
    grep -qxF -e "$SITE_ROOT" -e "$given" <<<"$ours" \
      || die "La configuración de Caddy no sirve $DOMAIN desde $SITE_ROOT. Raíces encontradas: ${ours:-ninguna}"
    # Ningún otro sitio puede usar este directorio, ni uno que esté dentro o por encima.
    others="$(awk -F'\t' -v d="$DOMAIN" '$1 != d && $1 != "www." d' <<<"$sites" | grep -F "root:" | sed 's/^\([^\t]*\)\troot:/\1 /' || true)"
    while read -r host root; do
      [[ -z "$root" ]] && continue
      root="$(realpath -m "$root")"
      if [[ "$root" == "$SITE_ROOT" || "$root" == "$SITE_ROOT"/* || "$SITE_ROOT" == "$root"/* ]]; then
        die "El sitio $host usa $root, que coincide o se solapa con SITE_ROOT."
      fi
    done <<<"$others"
    info "Caddy sirve $DOMAIN desde $SITE_ROOT y ningún otro sitio usa ese directorio."
  else
    echo "AVISO: no se pudo leer la configuración de Caddy con 'caddy adapt' ($CADDYFILE)."
    echo "       Comprueba a mano que $SITE_ROOT es solo de $DOMAIN antes de confirmar."
  fi
}

build() {
  [[ -n "${ENV_FILE:-}" && -r "$ENV_FILE" ]] || die "Define ENV_FILE con el fichero de entorno de producción (NOTION_TOKEN, DS_*, PUBLIC_*)."
  command -v rsync >/dev/null || die "Falta rsync."
  local node_major
  node_major="$(node -p 'process.versions.node.split(".")[0]' 2>/dev/null || echo 0)"
  (( node_major >= 22 )) || die "Se necesita Node.js 22 o superior (versión actual: $(node -v 2>/dev/null || echo ninguna))."
  (( node_major >= 24 )) || echo "AVISO: el proyecto declara Node.js 24; se compila con $(node -v). Las comprobaciones de la compilación siguen siendo obligatorias."
  for var in NOTION_TOKEN PUBLIC_N8N_WEBHOOK PUBLIC_N8N_COURSE_WEBHOOK; do
    grep -Eq "^${var}=.+" "$ENV_FILE" || die "Falta $var en $ENV_FILE. La compilación de producción lo exige."
  done

  WORK="$(mktemp -d)"
  BUILD_DIR="$WORK/src"
  trap 'git -C "$REPO_DIR" worktree remove --force "$BUILD_DIR" >/dev/null 2>&1 || true; rm -rf "$WORK"' EXIT

  info "Descargando $REF"
  git -C "$REPO_DIR" fetch --quiet origin
  local commit
  commit="$(git -C "$REPO_DIR" rev-parse --verify "$REF^{commit}")"
  git -C "$REPO_DIR" worktree add --quiet --detach "$BUILD_DIR" "$commit"
  info "Compilando $(git -C "$BUILD_DIR" log -1 --format='%h %s')"

  install -m 600 "$ENV_FILE" "$BUILD_DIR/.env"
  (
    cd "$BUILD_DIR"
    npm ci --no-audit --no-fund
    npm run lint
    npm run check
    npm run booking:test
    npm audit --omit=dev --audit-level=high
    npm run build
  )
  DIST="$BUILD_DIR/dist"

  [[ -f "$DIST/index.html" && -f "$DIST/404.html" && -d "$DIST/_astro" ]] || die "La compilación está incompleta."
  grep -Fq '2.º Programa de Implementación de IA' "$DIST$PROGRAM_PATH/index.html" \
    || die "La página del programa no contiene el contenido esperado."

  if grep -q FreeSessionBooking "$DIST/reservar/index.html" 2>/dev/null; then
    info "La compilación usa la reserva propia: compruebo el servicio y la ruta /api/reservas/ en Caddy"
    curl -fsS --max-time 10 http://127.0.0.1:4326/api/reservas/horarios >/dev/null \
      || die "El servicio de reservas no responde en 127.0.0.1:4326."
    if sites="$(caddy_sites)"; then
      awk -F'\t' -v d="$DOMAIN" '$1 == d' <<<"$sites" | grep -qF "upstream:127.0.0.1:4326" \
        || die "El bloque de Caddy de $DOMAIN no tiene el proxy de /api/reservas/* (ver server/booking/README.md)."
    fi
  fi
  for var in PUBLIC_N8N_WEBHOOK PUBLIC_N8N_COURSE_WEBHOOK; do
    if grep -Eq "^${var}=[\"']?/" "$ENV_FILE"; then
      echo "AVISO: $var es una ruta del propio sitio; comprueba que Caddy la enruta antes de publicar."
    fi
  done
}

rsync_site() { # origen destino [opciones extra]
  local src="$1" dst="$2"; shift 2
  rsync -a --delete-after --delay-updates --no-owner --no-group \
    --chmod=Du=rwx,Dgo=rx,Fu=rw,Fgo=r "$@" "$src"/ "$dst"/
}

show_changes() {
  local changes
  changes="$(rsync_site "$DIST" "$SITE_ROOT" --dry-run --itemize-changes)"
  echo "Ficheros nuevos o modificados: $(grep -c '^[<>c]f' <<<"$changes" || true)"
  echo "Ficheros que se eliminarán:    $(grep -c '^\*deleting' <<<"$changes" || true)"
  if grep -q '^\*deleting' <<<"$changes"; then
    echo "Eliminaciones (las 40 primeras; los antiguos _astro/* son normales):"
    grep '^\*deleting' <<<"$changes" | grep -v ' _astro/' | head -40 || true
  fi
}

verify_live() {
  local body status
  body="$(mktemp)"
  status="$(curl -sS --max-time 15 --noproxy '*' -o "$body" -w '%{http_code}' \
    --resolve "$DOMAIN:443:127.0.0.1" "https://$DOMAIN$PROGRAM_PATH")" || true
  if [[ "$status" == 200 ]] && grep -Fq '2.º Programa de Implementación de IA' "$body"; then
    info "Caddy sirve la nueva versión ($DOMAIN$PROGRAM_PATH → 200)."
  else
    echo "AVISO: la comprobación local devolvió $status. Para volver atrás:"
    echo "       SITE_ROOT=$SITE_ROOT $0 rollback $BACKUP"
  fi
  rm -f "$body"
}

case "$MODE" in
  detect)
    if sites="$(caddy_sites)"; then
      echo "Sitios de Caddy ($CADDYFILE) relacionados con $DOMAIN:"
      grep -F "$DOMAIN" <<<"$sites" || echo "  (ninguno)"
    else
      echo "No se pudo usar 'caddy adapt'. Busca el bloque a mano:"
    fi
    grep -rn -F "$DOMAIN" "$(dirname "$CADDYFILE")" 2>/dev/null || true
    systemctl is-active caddy 2>/dev/null | sed 's/^/caddy (systemd): /' || true
    command -v docker >/dev/null && docker ps --format '{{.Names}} {{.Image}}' 2>/dev/null | grep -i caddy || true
    ;;
  check)
    require_site_root
    build
    show_changes
    echo "Comprobación terminada. No se ha publicado nada."
    ;;
  apply)
    require_site_root
    build
    show_changes
    read -r -p "Escribe 'publicar' para sustituir $SITE_ROOT: " answer
    [[ "$answer" == publicar ]] || die "Cancelado. No se ha publicado nada."
    BACKUP="$BACKUP_DIR/site-$(date +%Y%m%d-%H%M%S)"
    mkdir -p "$BACKUP_DIR"
    cp -a "$SITE_ROOT" "$BACKUP"
    info "Copia guardada en $BACKUP"
    rsync_site "$DIST" "$SITE_ROOT"
    if (( EUID == 0 )); then chown -R --reference="$SITE_ROOT" "$SITE_ROOT"; fi
    info "Publicado. Caddy no se ha recargado ni se ha tocado su configuración."
    verify_live
    ;;
  rollback)
    [[ -n "${SITE_ROOT:-}" ]] || die "Define SITE_ROOT."
    SITE_ROOT="$(realpath -e "$SITE_ROOT")"
    BACKUP="${2:-$(ls -1d "$BACKUP_DIR"/site-* 2>/dev/null | tail -1 || true)}"
    [[ -n "$BACKUP" && -f "$BACKUP/index.html" ]] || die "No hay copia válida en $BACKUP_DIR."
    read -r -p "Escribe 'restaurar' para volver a $BACKUP en $SITE_ROOT: " answer
    [[ "$answer" == restaurar ]] || die "Cancelado."
    rsync_site "$BACKUP" "$SITE_ROOT"
    if (( EUID == 0 )); then chown -R --reference="$SITE_ROOT" "$SITE_ROOT"; fi
    info "Restaurado desde $BACKUP."
    ;;
  *)
    sed -n '2,15p' "$0"
    exit 1
    ;;
esac

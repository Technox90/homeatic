        set -Eeuo pipefail
        export DEBIAN_FRONTEND=noninteractive

        ROOT_FREE_MB="$(df -Pm / | awk 'NR==2 {print $4}')"
        if [[ ! "$ROOT_FREE_MB" =~ ^[0-9]+$ ]] || (( ROOT_FREE_MB < 4096 )); then
            echo "FEHLER: Für Debian + Docker werden vor der Installation mindestens 4 GB freier Root-Speicher verlangt." >&2
            df -hT / >&2 || true
            exit 1
        fi

        mkdir -p \
            /var/cache/apt/archives/partial \
            /var/lib/apt/lists/partial

        cat > /etc/apt/apt.conf.d/90-persistent-installer-cache <<EOF
APT::Keep-Downloaded-Packages "true";
Binary::apt::APT::Keep-Downloaded-Packages "true";
EOF

        apt-get update
        apt-get install -y ca-certificates curl gnupg locales

        sed -i \
            -e "s/^# *de_DE.UTF-8 UTF-8/de_DE.UTF-8 UTF-8/" \
            -e "s/^# *en_US.UTF-8 UTF-8/en_US.UTF-8 UTF-8/" \
            /etc/locale.gen

        locale-gen de_DE.UTF-8 en_US.UTF-8
        update-locale LANG=de_DE.UTF-8 LANGUAGE=de_DE:de LC_ALL=de_DE.UTF-8

        install -m 0755 -d /etc/apt/keyrings

        [[ -s /mnt/docker-image-cache/docker.asc ]] || {
            echo "FEHLER: Docker Repository-Key fehlt im Cache."
            exit 1
        }

        cp -f /mnt/docker-image-cache/docker.asc /etc/apt/keyrings/docker.asc
        chmod a+r /etc/apt/keyrings/docker.asc

        . /etc/os-release

        echo "deb [arch=$(dpkg --print-architecture) signed-by=/etc/apt/keyrings/docker.asc] https://download.docker.com/linux/debian ${VERSION_CODENAME} stable" \
            > /etc/apt/sources.list.d/docker.list

        apt-get update
        apt-get install -y \
            docker-ce \
            docker-ce-cli \
            containerd.io \
            docker-buildx-plugin \
            docker-compose-plugin

        systemctl enable --now docker

        ROOT_FREE_MB="$(df -Pm / | awk 'NR==2 {print $4}')"
        if [[ ! "$ROOT_FREE_MB" =~ ^[0-9]+$ ]] || (( ROOT_FREE_MB < 3072 )); then
            echo "FEHLER: Nach der Docker-Installation sind weniger als 3 GB auf / frei." >&2
            echo "Die Root-Disk des LXC ist zu klein; Docker-Images werden NICHT geladen." >&2
            df -hT / >&2 || true
            exit 1
        fi

        cat > /usr/local/sbin/docker-cache-pull <<'EOS'
#!/usr/bin/env bash
set -Eeuo pipefail

COMPOSE_DIR="${1:-.}"
CACHE_DIR="/mnt/docker-image-cache"

cd "$COMPOSE_DIR"

# Syntax/Interpolation der Compose-Datei prüfen, bevor Registry oder Runtime
# verändert werden. Ein Fehler bricht hier eindeutig ab.
docker compose config -q

ROOT_FREE_MB="$(df -Pm / | awk 'NR==2 {print $4}')"
[[ "$ROOT_FREE_MB" =~ ^[0-9]+$ ]] || {
    echo "FEHLER: Verfügbaren Root-Speicher nicht messbar." >&2
    exit 1
}

if (( ROOT_FREE_MB < 3072 )); then
    echo "[WARN] Nur ${ROOT_FREE_MB} MB auf / frei. Räume unbenutzte Docker-Images auf ..."
    docker image prune -a -f
    ROOT_FREE_MB="$(df -Pm / | awk 'NR==2 {print $4}')"
fi

if [[ ! "$ROOT_FREE_MB" =~ ^[0-9]+$ ]] || (( ROOT_FREE_MB < 3072 )); then
    echo "FEHLER: Docker-Image-Pull abgebrochen: trotz Image-Bereinigung weniger als 3 GB auf / frei." >&2
    df -hT / >&2 || true
    exit 1
fi

mapfile -t IMAGES < <(
    docker compose config --images |
    awk 'NF' |
    sort -u
)

if (( ${#IMAGES[@]} == 0 )); then
    docker compose pull
    exit 0
fi

APP="$(
    basename "$(pwd)" |
    tr '[:upper:]' '[:lower:]' |
    sed 's/[^a-z0-9._-]/_/g'
)"

mkdir -p "$CACHE_DIR"

TAR="${CACHE_DIR}/${APP}.tar"
META="${CACHE_DIR}/${APP}.image-ids"
TMP="${TAR}.part"

echo
echo "Docker-Image-Cache:"
echo "  $TAR"

if [[ -s "$TAR" ]]; then
    # Nur Images nachladen, die lokal noch fehlen. Anderenfalls würden
    # ältere Stände aus dem persistenten Cache wieder importiert.
    CACHE_RESTORE_NEEDED=0
    for image in "${IMAGES[@]}"; do
        if ! docker image inspect "$image" >/dev/null 2>&1; then
            CACHE_RESTORE_NEEDED=1
            break
        fi
    done

    if (( CACHE_RESTORE_NEEDED == 1 )); then
        echo "Fehlende Images aus /home/img laden ..."
        docker load -i "$TAR" >/dev/null
    else
        echo "[OK] Benötigte Images bereits lokal vorhanden; Cache-Import übersprungen."
    fi
fi

echo "Prüfe Registry auf neuere Images ..."
docker compose pull

CURRENT="$(
    for image in "${IMAGES[@]}"; do
        printf '%s=' "$image"
        docker image inspect --format '{{.Id}}' "$image"
    done
)"

OLD=""
[[ -s "$META" ]] && OLD="$(cat "$META")"

if [[ ! -s "$TAR" || "$CURRENT" != "$OLD" ]]; then
    CACHE_FREE_MB="$(df -Pm "$CACHE_DIR" | awk 'NR==2 {print $4}')"

    if [[ "$CACHE_FREE_MB" =~ ^[0-9]+$ ]] && (( CACHE_FREE_MB >= 10240 )); then
        echo "Speichere aktuellen Docker-Image-Stand persistent ..."

        rm -f "$TMP"
        docker save "${IMAGES[@]}" -o "$TMP"
        mv -f "$TMP" "$TAR"
        printf '%s\n' "$CURRENT" > "$META"

        echo "[OK] Docker-Cache aktualisiert."
    else
        echo "[WARN] Weniger als 10 GB im Host-Image-Cache frei; docker save wird übersprungen."
        echo "       Die laufende Anwendung ist davon nicht betroffen."
        df -h "$CACHE_DIR" || true
    fi
else
    echo "[OK] Docker-Cache bereits aktuell."
fi
EOS

        chmod 755 /usr/local/sbin/docker-cache-pull

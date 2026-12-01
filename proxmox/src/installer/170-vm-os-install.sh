# =============================================================================
# HOME ASSISTANT
# =============================================================================


# =============================================================================
# BETRIEBSSYSTEM-INSTALLATION V61
# =============================================================================

download_os_image_v61() {
    local url="$1"
    local target="$2"

    mkdir -p "$(dirname "$target")"

    if [[ -s "$target" ]]; then
        ok "Image-Cache: $target"
        return 0
    fi

    local tmp="${target}.part"
    rm -f "$tmp"

    echo "Download:"
    echo "  $url"
    echo "  -> $target"

    curl -fL \
        --retry 3 \
        --connect-timeout 15 \
        --max-time 1800 \
        --progress-bar \
        "$url" \
        -o "$tmp"

    [[ -s "$tmp" ]] || die "Download fehlgeschlagen: $url"

    mv -f "$tmp" "$target"
    chmod 644 "$target"
}

ensure_virtio_windows_iso_v61() {
    local target="${ISO_CACHE_DIR}/virtio-win.iso"
    local url="https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/stable-virtio/virtio-win.iso"

    download_os_image_v61 "$url" "$target"
    OS_WINDOWS_VIRTIO_VOLUME="${IMAGE_CACHE_STORAGE}:iso/virtio-win.iso"
}

resize_imported_vm_disk_v61() {
    local vmid="$1"
    local disk_name="$2"
    local volume="$3"
    local target_gb="$4"
    local path=""
    local bytes=""
    local current_gb=""

    path="$(pvesm path "$volume" 2>/dev/null || true)"

    if [[ -n "$path" && -e "$path" ]]; then
        bytes="$(
            qemu-img info --output=json "$path" 2>/dev/null |
            python3 -c '
import json
import sys

try:
    data=json.load(sys.stdin)
    print(int(data.get("virtual-size") or 0))
except Exception:
    print(0)
'
        )"

        if [[ "$bytes" =~ ^[0-9]+$ ]] && (( bytes > 0 )); then
            current_gb="$(
                python3 - "$bytes" <<'PY'
import math
import sys

print(max(1, math.ceil(int(sys.argv[1]) / (1024 ** 3))))
PY
            )"

            if (( target_gb > current_gb )); then
                qm disk resize "$vmid" "$disk_name" "${target_gb}G"
            elif (( target_gb < current_gb )); then
                warn "Gewünschte ${target_gb} GB liegen unter der Imagegröße von ca. ${current_gb} GB. Die Disk wird nicht verkleinert."
            fi

            return 0
        fi
    fi

    qm disk resize "$vmid" "$disk_name" "${target_gb}G" || \
        warn "Diskgröße konnte nicht automatisch auf ${target_gb} GB angepasst werden."
}

create_windows_vm_v61() {
    local ostype="$1"

    ensure_virtio_windows_iso_v61

    qm create "$OS_ID" \
        --name "$OS_NAME" \
        --ostype "$ostype" \
        --machine q35 \
        --bios ovmf \
        --cpu host \
        --sockets 1 \
        --cores "$OS_CORES" \
        --memory "$OS_MEMORY" \
        --balloon 0 \
        --scsihw virtio-scsi-single \
        --net0 "virtio,bridge=${BRIDGE}" \
        --agent enabled=1,fstrim_cloned_disks=1 \
        --tablet 1 \
        --vga std \
        --onboot 0 \
        --description "${OS_LABEL} | ISO=${OS_ISO_FILE} | VirtIO-Treiber angehängt"

    if [[ "$OS_DISTRO" == "win11" ]]; then
        qm set "$OS_ID" \
            --efidisk0 "${DISK_STORAGE}:0,efitype=4m,pre-enrolled-keys=1"

        qm set "$OS_ID" \
            --tpmstate0 "${DISK_STORAGE}:0,version=v2.0"
    else
        qm set "$OS_ID" \
            --efidisk0 "${DISK_STORAGE}:0,efitype=4m,pre-enrolled-keys=0"
    fi

    qm set "$OS_ID" \
        --scsi0 "${DISK_STORAGE}:${OS_DISK},discard=on,ssd=1,iothread=1"

    qm set "$OS_ID" \
        --ide2 "${OS_ISO_VOLUME},media=cdrom"

    qm set "$OS_ID" \
        --sata1 "${OS_WINDOWS_VIRTIO_VOLUME},media=cdrom"

    qm set "$OS_ID" \
        --boot "order=ide2;scsi0"

    qm start "$OS_ID"

    ok "${OS_LABEL}: VM ${OS_ID} erstellt und ISO gestartet."

    echo
    echo "Windows-Installation über die Proxmox-Konsole fortsetzen."
    echo
    echo "Wenn die System-Disk im Windows-Setup nicht angezeigt wird:"
    echo "  Treiber laden -> VirtIO-CD -> vioscsi -> w11/w10 -> amd64"
    echo
    echo "Nach dem Setup:"
    echo "  VirtIO Guest Tools von der zweiten CD installieren."
}

create_linux_cloud_vm_v61() {
    local image_url=""
    local image_file=""
    local packages=""
    local desktop_commands=""

    case "$OS_DISTRO" in
        debian)
            image_url="https://cloud.debian.org/images/cloud/trixie/latest/debian-13-generic-amd64.qcow2"
            image_file="${OS_CACHE_DIR}/debian-13-generic-amd64.qcow2"

            if [[ "$OS_MODE" == "desktop" ]]; then
                packages=$'  - task-xfce-desktop\n  - lightdm\n'
                desktop_commands=$'  - [ systemctl, set-default, graphical.target ]\n'
            fi
            ;;
        ubuntu)
            image_url="https://cloud-images.ubuntu.com/noble/current/noble-server-cloudimg-amd64.img"
            image_file="${OS_CACHE_DIR}/ubuntu-24.04-noble-server-cloudimg-amd64.img"

            if [[ "$OS_MODE" == "desktop" ]]; then
                packages=$'  - ubuntu-desktop-minimal\n'
                desktop_commands=$'  - [ systemctl, set-default, graphical.target ]\n'
            fi
            ;;
        *)
            die "Cloud-Image für ${OS_DISTRO} nicht unterstützt."
            ;;
    esac

    download_os_image_v61 "$image_url" "$image_file"

    local password_hash
    password_hash="$(openssl passwd -6 "$OS_PASS")"

    local snippet_name="os-${OS_ID}-${OS_DISTRO}-${OS_MODE}.yaml"
    local snippet="${SNIPPET_CACHE_DIR}/${snippet_name}"

    cat > "$snippet" <<EOF
#cloud-config
hostname: ${OS_NAME}
manage_etc_hosts: true
timezone: $(pve_host_timezone)
ssh_pwauth: true

users:
  - name: ${OS_USER}
    groups:
      - sudo
      - adm
    shell: /bin/bash
    sudo: ALL=(ALL) NOPASSWD:ALL
    lock_passwd: false
    passwd: '${password_hash}'

chpasswd:
  expire: false

package_update: true
package_upgrade: true

packages:
  - qemu-guest-agent
  - curl
  - ca-certificates
${packages}
runcmd:
  - [ systemctl, enable, --now, qemu-guest-agent ]
${desktop_commands}
EOF

    if [[ "$OS_MODE" == "desktop" ]]; then
        cat >> "$snippet" <<'EOF'

power_state:
  delay: now
  mode: reboot
  message: "Desktop-Installation abgeschlossen"
  timeout: 30
  condition: true
EOF
    fi

    chmod 600 "$snippet"

    qm create "$OS_ID" \
        --name "$OS_NAME" \
        --ostype l26 \
        --machine q35 \
        --bios ovmf \
        --cpu host \
        --sockets 1 \
        --cores "$OS_CORES" \
        --memory "$OS_MEMORY" \
        --balloon 0 \
        --scsihw virtio-scsi-single \
        --net0 "virtio,bridge=${BRIDGE}" \
        --agent enabled=1,fstrim_cloned_disks=1 \
        --serial0 socket \
        --vga "$([[ "$OS_MODE" == "headless" ]] && echo serial0 || echo std)" \
        --onboot 1 \
        --description "${OS_LABEL} | ${OS_MODE} | cloud-init | ${OS_IP}"

    qm set "$OS_ID" \
        --efidisk0 "${DISK_STORAGE}:0,efitype=4m,pre-enrolled-keys=0"

    qm disk import "$OS_ID" "$image_file" "$DISK_STORAGE"

    local imported_disk
    imported_disk="$(
        qm config "$OS_ID" |
        awk -F': ' '/^unused0:/{print $2;exit}'
    )"

    [[ -n "$imported_disk" ]] || die "Importierte Linux-Disk wurde nicht gefunden."

    qm set "$OS_ID" \
        --scsi0 "${imported_disk},discard=on,ssd=1,iothread=1"

    resize_imported_vm_disk_v61 \
        "$OS_ID" \
        scsi0 \
        "$imported_disk" \
        "$OS_DISK"

    qm set "$OS_ID" \
        --ide2 "${DISK_STORAGE}:cloudinit"

    qm set "$OS_ID" \
        --cicustom "user=${IMAGE_CACHE_STORAGE}:snippets/${snippet_name}"

    qm set "$OS_ID" \
        --ipconfig0 "ip=${OS_CIDR},gw=${GATEWAY}" \
        --nameserver "$GATEWAY"

    qm set "$OS_ID" \
        --boot "order=scsi0"

    qm start "$OS_ID"

    ok "${OS_LABEL}: VM ${OS_ID} gestartet."

    echo
    echo "SSH:"
    echo "  ssh ${OS_USER}@${OS_IP}"

    if [[ "$OS_MODE" == "desktop" ]]; then
        echo
        echo "Desktop-Pakete werden beim ersten Boot automatisch installiert."
        echo "Die VM startet danach einmal neu."
    fi
}

create_linux_mint_vm_v61() {
    qm create "$OS_ID" \
        --name "$OS_NAME" \
        --ostype l26 \
        --machine q35 \
        --bios ovmf \
        --cpu host \
        --sockets 1 \
        --cores "$OS_CORES" \
        --memory "$OS_MEMORY" \
        --balloon 0 \
        --scsihw virtio-scsi-single \
        --net0 "virtio,bridge=${BRIDGE}" \
        --agent enabled=1,fstrim_cloned_disks=1 \
        --vga std \
        --tablet 1 \
        --onboot 0 \
        --description "Linux Mint | ${OS_MODE} | ISO=${OS_ISO_FILE}"

    qm set "$OS_ID" \
        --efidisk0 "${DISK_STORAGE}:0,efitype=4m,pre-enrolled-keys=0"

    qm set "$OS_ID" \
        --scsi0 "${DISK_STORAGE}:${OS_DISK},discard=on,ssd=1,iothread=1"

    qm set "$OS_ID" \
        --ide2 "${OS_ISO_VOLUME},media=cdrom"

    qm set "$OS_ID" \
        --boot "order=ide2;scsi0"

    qm start "$OS_ID"

    ok "Linux Mint: VM ${OS_ID} erstellt und ISO gestartet."

    if [[ "$OS_MODE" == "headless" ]]; then
        echo
        echo "Mint-Konsolenprofil:"
        echo "  Die Mint-Installation selbst bleibt grafisch."
        echo "  Danach für Konsolenstart:"
        echo "    sudo systemctl set-default multi-user.target"
        echo
        echo "Für echte Server-/Headless-Systeme ist Debian/Ubuntu empfohlen."
    fi
}

install_operating_system_v61() {
    case "$OS_DISTRO" in
        win11) create_windows_vm_v61 "win11" ;;
        win10) create_windows_vm_v61 "win10" ;;
        debian|ubuntu) create_linux_cloud_vm_v61 ;;
        mint) create_linux_mint_vm_v61 ;;
        *) die "Unbekanntes Betriebssystem: ${OS_DISTRO}" ;;
    esac
}

install_home_assistant() {
    header "HOME ASSISTANT OS INSTALLIEREN"

    # libguestfs wird verwendet, um die offizielle HAOS CONFIG/network-
    # Konfiguration vor dem ersten Boot direkt in die Boot-Partition
    # des qcow2-Images einzufügen.
    apt-get update
    apt-get install -y \
        curl \
        jq \
        xz-utils \
        libguestfs-tools \
        uuid-runtime

    prepare_image_cache_base

    local haos=""
    local cached_haos=""
    local stable_json="${HAOS_CACHE_DIR}/stable.json"
    local cache_xz=""
    local cache_image=""
    local image=""
    local network_file="/tmp/haos-network-${HA_ID}"
    local network_uuid

    cached_haos="$(find_cached_haos_version)"

    echo "Prüfe aktuelle Home-Assistant-OS Stable-Version ..."

    if curl -fsSL \
        https://version.home-assistant.io/stable.json \
        -o "${stable_json}.tmp"; then
        mv -f "${stable_json}.tmp" "$stable_json"
    else
        rm -f "${stable_json}.tmp"
        warn "HAOS Versionsprüfung fehlgeschlagen – vorhandener Cache wird verwendet."
    fi

    if [[ -s "$stable_json" ]]; then
        haos="$(jq -r '.hassos.ova // empty' "$stable_json")"
    fi

    [[ -n "$haos" && "$haos" != "null" ]] || haos="$cached_haos"

    [[ -n "$haos" && "$haos" != "null" ]] || \
        die "Keine HAOS-Version ermittelbar und kein Cache vorhanden."

    if [[ -n "$cached_haos" && "$haos" == "$cached_haos" ]]; then
        echo "[OK] HAOS-Cache ist aktuell."
    elif [[ -n "$cached_haos" ]]; then
        echo "Neuere HAOS-Version gefunden:"
        echo "  vorhanden: $cached_haos"
        echo "  aktuell:   $haos"
    fi

    cache_xz="${HAOS_CACHE_DIR}/haos_ova-${haos}.qcow2.xz"
    cache_image="${HAOS_CACHE_DIR}/haos_ova-${haos}.qcow2"
    image="/tmp/haos_ova-${haos}-vm${HA_ID}.qcow2"

    network_uuid="$(uuidgen)"

    echo "Home Assistant OS: $haos"
    echo "Image-Cache:       $HAOS_CACHE_DIR"
    echo "Statische IP:      $HA_CIDR"
    echo "Gateway:            $GATEWAY"
    echo "DNS:                $HA_DNS"
    echo "Web:                http://${HA_IP}:8123/"

    if [[ ! -s "$cache_image" ]]; then
        if [[ ! -s "$cache_xz" ]]; then
            echo
            echo "Lade HAOS EINMALIG direkt nach:"
            echo "  $cache_xz"

            curl -fL --retry 3 --progress-bar \
                "https://github.com/home-assistant/operating-system/releases/download/${haos}/haos_ova-${haos}.qcow2.xz" \
                -o "${cache_xz}.part"

            mv -f "${cache_xz}.part" "$cache_xz"
        else
            echo "Verwende vorhandenes komprimiertes HAOS-Image:"
            echo "  $cache_xz"
        fi

        echo "Entpacke HAOS einmalig im Cache ..."
        xz -dkf "$cache_xz"
    else
        echo "Verwende vorhandenes entpacktes HAOS-Image:"
        echo "  $cache_image"
    fi

    [[ -s "$cache_image" ]] || \
        die "HAOS-Cache-Image fehlt: $cache_image"

    qemu-img info "$cache_image" >/dev/null || \
        die "HAOS-Cache-Image ist kein gültiges qcow2-Image."

    # WICHTIG:
    # Das Cache-Original bleibt unverändert. Die individuelle statische
    # Netzwerkkonfiguration wird nur in eine Arbeitskopie geschrieben.
    rm -f "$image"

    cp --reflink=auto --sparse=always \
        "$cache_image" \
        "$image"

    [[ -s "$image" ]] || die "HAOS-Arbeitskopie konnte nicht erstellt werden."

    cat > "$network_file" <<EOF
[connection]
id=my-network
uuid=${network_uuid}
type=802-3-ethernet
llmnr=2
mdns=2

[ipv4]
method=manual
address=${HA_CIDR};${GATEWAY}
dns=${HA_DNS};

[ipv6]
addr-gen-mode=stable-privacy
method=auto
EOF

    # V183: HAOS gets its optional ULA in the NetworkManager profile
    # before the first boot; automatic IPv6/SLAAC remains enabled.
    local ha_ula=""
    if ha_ula="$(/usr/local/sbin/proxmox-managed-updates --ipv6-install-address "$HA_ID" "$BRIDGE")"; then
        if [[ -n "$ha_ula" ]]; then
            printf 'address1=%s\n' "$ha_ula" >> "$network_file"
            info "HAOS: feste lokale IPv6-Adresse $ha_ula im Startprofil."
        fi
    else
        warn "HAOS: IPv6-Startprofil nicht ergänzt; spätere Synchronisierung prüfen."
    fi

    chmod 600 "$network_file"

    echo
    echo "Injiziere statische Netzwerkkonfiguration in HAOS ..."

    local boot_part
    boot_part="$(
        guestfish --ro -a "$image" <<'EOF' 2>/dev/null
run
findfs-label hassos-boot
EOF
    )"

    boot_part="$(printf '%s\n' "$boot_part" | tail -n1 | tr -d '\r')"

    [[ -n "$boot_part" && "$boot_part" == /dev/* ]] || {
        rm -f "$network_file" "$image"
        die "HAOS Boot-Partition 'hassos-boot' wurde nicht gefunden."
    }

    guestfish --rw -a "$image" <<EOF
run
mount $boot_part /
mkdir-p /CONFIG
mkdir-p /CONFIG/network
upload $network_file /CONFIG/network/my-network
umount-all
EOF

    rm -f "$network_file"

    qm create "$HA_ID" \
        --name homeassistant \
        --ostype l26 \
        --machine q35 \
        --bios ovmf \
        --cpu host \
        --sockets 1 \
        --cores "$HA_CORES" \
        --memory "$HA_MEMORY" \
        --balloon 0 \
        --scsihw virtio-scsi-single \
        --net0 "virtio,bridge=${BRIDGE}" \
        --onboot 1 \
        --agent enabled=1 \
        --description "Home Assistant OS ${haos} | static-ip=${HA_IP} | web=http://${HA_IP}:8123/"

    qm set "$HA_ID" \
        --efidisk0 "${DISK_STORAGE}:0,efitype=4m,pre-enrolled-keys=0"

    qm disk import "$HA_ID" "$image" "$DISK_STORAGE"

    local hadisk
    hadisk="$(
        qm config "$HA_ID" |
        awk -F': ' '/^unused0:/{print $2;exit}'
    )"

    [[ -n "$hadisk" ]] || die "Importierte HAOS-Disk wurde nicht gefunden."

    qm set "$HA_ID" \
        --scsi0 "${hadisk},discard=on,ssd=1,iothread=1"

    # HAOS-Images haben bereits eine feste virtuelle Ausgangsgröße.
    # Auf den gewünschten Wert vergrößern; ein bewusst kleiner eingegebener
    # Wert darf das Image nicht schrumpfen und wird deshalb nur als Wunschwert
    # behandelt, wenn er größer als die importierte HAOS-Disk ist.
    local ha_disk_path=""
    local ha_current_bytes=""
    local ha_current_gb=""

    ha_disk_path="$(pvesm path "$hadisk" 2>/dev/null || true)"

    if [[ -n "$ha_disk_path" && -e "$ha_disk_path" ]]; then
        ha_current_bytes="$(
            qemu-img info --output=json "$ha_disk_path" 2>/dev/null |
            python3 -c '
import json
import sys

try:
    data=json.load(sys.stdin)
    print(int(data.get("virtual-size") or 0))
except Exception:
    print(0)
'
        )"

        if [[ "$ha_current_bytes" =~ ^[0-9]+$ ]] && (( ha_current_bytes > 0 )); then
            ha_current_gb="$(
                python3 - "$ha_current_bytes" <<'PY'
import math
import sys

value=int(sys.argv[1])
print(max(1, math.ceil(value / (1024 ** 3))))
PY
            )"

            if (( HA_DISK > ha_current_gb )); then
                qm disk resize "$HA_ID" scsi0 "${HA_DISK}G"
                ok "Home Assistant System-Disk auf ${HA_DISK} GB vergrößert."
            elif (( HA_DISK < ha_current_gb )); then
                warn "Home Assistant: gewünschte ${HA_DISK} GB liegen unter der HAOS-Imagegröße von ca. ${ha_current_gb} GB. Die Disk bleibt bei der Imagegröße; HAOS-Disks werden nicht verkleinert."
            else
                ok "Home Assistant System-Disk entspricht bereits ca. ${HA_DISK} GB."
            fi
        else
            warn "Home Assistant: aktuelle HAOS-Diskgröße konnte nicht ermittelt werden; versuche Zielgröße ${HA_DISK} GB."
            qm disk resize "$HA_ID" scsi0 "${HA_DISK}G" || true
        fi
    else
        warn "Home Assistant: Storage-Pfad konnte nicht ermittelt werden; versuche Zielgröße ${HA_DISK} GB."
        qm disk resize "$HA_ID" scsi0 "${HA_DISK}G" || true
    fi

    qm set "$HA_ID" --boot order=scsi0

    rm -f "$image"

    qm start "$HA_ID"

    ok "Home Assistant VM $HA_ID gestartet."
    echo
    echo "Statische IP:"
    echo "  $HA_IP"
    echo
    echo "Home Assistant Weboberfläche (HAOS nativ):"
    echo "  http://${HA_IP}:8123/"
    echo "  Hinweis: HAOS nutzt nativ Port 8123; HTTPS/443 benötigt einen Reverse Proxy."
    echo

    echo "Warte kurz auf die Netzwerkschnittstelle ..."

    local network_ready=0
    for _ in $(seq 1 60); do
        if ping -c 1 -W 1 "$HA_IP" >/dev/null 2>&1; then
            network_ready=1
            break
        fi
        sleep 2
    done

    if (( network_ready )); then
        ok "Home Assistant antwortet unter $HA_IP."
    else
        warn "HAOS bootet noch. Der erste Start kann mehrere Minuten dauern."
    fi

    echo
    echo "Weboberfläche:"
    echo "  http://${HA_IP}:8123/"
}



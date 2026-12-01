# =============================================================================
# V65 · LOKALE CA + STANDARDPORTS 80/443
# =============================================================================

ensure_local_ca_v65() {
    mkdir -p "$LOCAL_CA_ROOT"
    chmod 700 "$LOCAL_CA_ROOT"

    local created=0

    if [[ -e "$LOCAL_CA_CERT" || -e "$LOCAL_CA_KEY" ]]; then
        [[ -s "$LOCAL_CA_CERT" && -s "$LOCAL_CA_KEY" ]] || die "Lokale CA unvollständig; keine automatische Neuausstellung."
    fi
    if [[ ! -e "$LOCAL_CA_CERT" && ! -e "$LOCAL_CA_KEY" ]]; then
        openssl req \
            -x509 \
            -nodes \
            -newkey rsa:3072 \
            -sha256 \
            -days 3650 \
            -keyout "$LOCAL_CA_KEY" \
            -out "$LOCAL_CA_CERT" \
            -subj "/C=${TLS_CERT_COUNTRY}/ST=${TLS_CERT_STATE}/L=${TLS_CERT_LOCALITY}/O=${TLS_CERT_ORG}/OU=${TLS_CERT_OU}/CN=Proxmox Local CA" \
            >/dev/null 2>&1

        created=1
    fi

    [[ -s "$LOCAL_CA_CERT" ]] || \
        die "Proxmox Local CA Zertifikat fehlt: $LOCAL_CA_CERT"

    [[ -s "$LOCAL_CA_KEY" ]] || \
        die "Proxmox Local CA Schlüssel fehlt: $LOCAL_CA_KEY"

    chmod 600 "$LOCAL_CA_KEY"
    chmod 644 "$LOCAL_CA_CERT"

    install -m 0644 \
        "$LOCAL_CA_CERT" \
        /usr/local/share/ca-certificates/proxmox-local-ca.crt

    update-ca-certificates >/dev/null 2>&1 || true

    # V88: Client-Importhilfen persistent bereitstellen. Ohne einmaliges Vertrauen
    # der privaten CA melden Browser bei internen IP-Zertifikaten zwangsläufig
    # "nicht vertrauenswürdig", obwohl Zertifikat und SAN technisch korrekt sind.
    cat > "${LOCAL_CA_ROOT}/install-proxmox-ca-windows.ps1" <<'POWERSHELL'
$ErrorActionPreference = 'Stop'
$cert = Join-Path $PSScriptRoot 'proxmox-local-ca.crt'
if (-not (Test-Path $cert)) { throw "CA-Datei nicht gefunden: $cert" }
certutil.exe -addstore -f Root $cert
Write-Host 'Proxmox Local CA wurde in Vertrauenswürdige Stammzertifizierungsstellen importiert.'
POWERSHELL
    chmod 644 "${LOCAL_CA_ROOT}/install-proxmox-ca-windows.ps1"

    cat > "${LOCAL_CA_ROOT}/README-CA.txt" <<EOF
Proxmox Local CA
=================

CA-Datei:
  ${LOCAL_CA_CERT}

Windows (PowerShell als Administrator):
  powershell -ExecutionPolicy Bypass -File .\\install-proxmox-ca-windows.ps1

Alternativ manuell:
  proxmox-local-ca.crt in "Vertrauenswürdige Stammzertifizierungsstellen" importieren.

Danach Browser vollständig schließen und neu öffnen.
Die CA gilt nur für die von diesem Installer lokal ausgestellten Zertifikate.
EOF
    chmod 644 "${LOCAL_CA_ROOT}/README-CA.txt"

    if [[ -d /opt/dashboard/static ]]; then
        install -m 0644 "$LOCAL_CA_CERT" /opt/dashboard/static/proxmox-local-ca.crt
    fi

    # WICHTIG: keine Statusmeldung auf STDOUT.
    if (( created )); then
        ok "Proxmox Local CA erstellt: $LOCAL_CA_CERT" >&2
    else
        info "Proxmox Local CA vorhanden: $LOCAL_CA_CERT" >&2
    fi
}

issue_local_service_cert_v65() {
    local ip="$1"
    local hostname="$2"
    local output_dir="$3"

    ensure_local_ca_v65

    mkdir -p "$output_dir"
    chmod 700 "$output_dir"

    local key="${output_dir}/service.key"
    local csr="${output_dir}/service.csr"
    local cert="${output_dir}/service.crt"
    local ext="${output_dir}/service.ext"

    cat > "$ext" <<EOF
subjectAltName=IP:${ip},DNS:${hostname},DNS:${hostname}.local
basicConstraints=critical,CA:FALSE
extendedKeyUsage=serverAuth
keyUsage=critical,digitalSignature,keyEncipherment
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid,issuer
EOF

    openssl req \
        -nodes \
        -newkey rsa:2048 \
        -sha256 \
        -keyout "$key" \
        -out "$csr" \
        -subj "/C=${TLS_CERT_COUNTRY}/ST=${TLS_CERT_STATE}/L=${TLS_CERT_LOCALITY}/O=${TLS_CERT_ORG}/OU=${TLS_CERT_OU}/CN=${hostname}" \
        >/dev/null 2>&1

    openssl x509 \
        -req \
        -sha256 \
        -days "$TLS_CERT_DAYS" \
        -in "$csr" \
        -CA "$LOCAL_CA_CERT" \
        -CAkey "$LOCAL_CA_KEY" \
        -CAcreateserial \
        -out "$cert" \
        -extfile "$ext" \
        >/dev/null 2>&1

    chmod 600 "$key"
    chmod 644 "$cert"

    [[ -s "$cert" ]] || die "TLS-Zertifikat wurde nicht erzeugt: $cert"
    [[ -s "$key" ]] || die "TLS-Schlüssel wurde nicht erzeugt: $key"

    # Einzige zulässige STDOUT-Ausgabe: cert<TAB>key
    printf '%s\t%s\n' "$cert" "$key"
}

read_issued_cert_pair_v68() {
    local ip="$1"
    local hostname="$2"
    local output_dir="$3"
    local cert_var="$4"
    local key_var="$5"

    local parsed_cert=""
    local parsed_key=""
    local extra=""

    IFS=$'\t' read -r parsed_cert parsed_key extra < <(
        issue_local_service_cert_v65 \
            "$ip" \
            "$hostname" \
            "$output_dir"
    )

    [[ -z "$extra" ]] || \
        die "TLS-Zertifikatsübergabe enthält unerwartete Zusatzdaten."

    [[ -n "$parsed_cert" && -f "$parsed_cert" ]] || \
        die "TLS-Zertifikatspfad ungültig: ${parsed_cert:-leer}"

    [[ -n "$parsed_key" && -f "$parsed_key" ]] || \
        die "TLS-Schlüsselpfad ungültig: ${parsed_key:-leer}"

    printf -v "$cert_var" '%s' "$parsed_cert"
    printf -v "$key_var" '%s' "$parsed_key"
}

configure_lxc_web_standard_ports_v65() {
    local ctid="$1"
    local label="$2"
    local backend_scheme="$3"
    local backend_port="$4"

    local ip=""
    local hostname=""
    local cert_dir=""
    local issued=""
    local cert=""
    local key=""

    ip="$(
        pct exec "$ctid" -- bash -lc "hostname -I | awk '{print \$1}'" 2>/dev/null |
        tr -d '\r\n'
    )"

    hostname="$(
        pct exec "$ctid" -- hostname -s 2>/dev/null |
        tr -d '\r\n'
    )"

    [[ -n "$ip" ]] || die "${label}: Container-IP für TLS fehlt."
    hostname="${hostname:-service-${ctid}}"

    cert_dir="$(mktemp -d "/tmp/pve-master-cert-${ctid}.XXXXXX")"

    read_issued_cert_pair_v68 \
        "$ip" \
        "$hostname" \
        "$cert_dir" \
        cert \
        key

    [[ -s "$cert" ]] || \
        die "${label}: erzeugtes Zertifikat wurde nicht gefunden."

    [[ -s "$key" ]] || \
        die "${label}: erzeugter Zertifikatsschlüssel wurde nicht gefunden."

    pct exec "$ctid" -- mkdir -p /etc/pve-master/tls
    pct push "$ctid" "$cert" /etc/pve-master/tls/service.crt -perms 0644 >/dev/null
    pct push "$ctid" "$key" /etc/pve-master/tls/service.key -perms 0600 >/dev/null

    rm -rf "$cert_dir"

    pct exec "$ctid" -- bash -s -- \
        "$backend_scheme" \
        "$backend_port" <<'EOS'
set -Eeuo pipefail

BACKEND_SCHEME="$1"
BACKEND_PORT="$2"

export DEBIAN_FRONTEND=noninteractive

if command -v apt-get >/dev/null 2>&1; then
    if ! apt-get update -qq; then
        echo "APT-Update mit Standard-Sandbox fehlgeschlagen; einmaliger Root-Sandbox-Fallback." >&2
        apt-get -o APT::Sandbox::User=root update -qq
    fi
    if ! apt-get install -y -qq nginx curl >/dev/null; then
        echo "APT-Installation mit Standard-Sandbox fehlgeschlagen; einmaliger Root-Sandbox-Fallback." >&2
        apt-get -o APT::Sandbox::User=root install -y -qq nginx curl >/dev/null
    fi
elif command -v apk >/dev/null 2>&1; then
    apk add --no-cache nginx curl >/dev/null
else
    exit 1
fi

mkdir -p /etc/nginx/conf.d /etc/nginx/sites-enabled

rm -f \
    /etc/nginx/sites-enabled/default \
    /etc/nginx/conf.d/default.conf \
    /etc/nginx/http.d/default.conf 2>/dev/null || true

cat > /etc/nginx/conf.d/pve-master-standard-web.conf <<EOF
server {
    listen 80 default_server;
    listen [::]:80 default_server;
    server_name _;

    return 308 https://\$host\$request_uri;
}

server {
    listen 443 ssl default_server;
    listen [::]:443 ssl default_server;
    server_name _;

    ssl_certificate /etc/pve-master/tls/service.crt;
    ssl_certificate_key /etc/pve-master/tls/service.key;
    ssl_protocols TLSv1.2 TLSv1.3;
    ssl_session_cache shared:PVE_MASTER_TLS:10m;
    ssl_session_timeout 1d;
    ssl_session_tickets off;

    add_header X-Content-Type-Options nosniff always;
    add_header Referrer-Policy no-referrer-when-downgrade always;

    client_max_body_size 0;

    location / {
        proxy_pass ${BACKEND_SCHEME}://127.0.0.1:${BACKEND_PORT};
        proxy_http_version 1.1;
        proxy_buffering off;
        proxy_request_buffering off;
        proxy_set_header Host \$host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto https;
        proxy_set_header X-Forwarded-Port 443;
        proxy_set_header Upgrade \$http_upgrade;
        proxy_set_header Connection "upgrade";
        proxy_read_timeout 3600s;
        proxy_send_timeout 3600s;
    }
}
EOF

if [[ "$BACKEND_SCHEME" == "https" ]]; then
    sed -i \
        '/proxy_pass https:/a\        proxy_ssl_verify off;\n        proxy_ssl_server_name on;' \
        /etc/nginx/conf.d/pve-master-standard-web.conf
fi

nginx -t
systemctl enable nginx >/dev/null 2>&1 || true
systemctl restart nginx
EOS

    register_managed_tls_service_v88 "lxc" "$ctid" "$label" "$ip" "$hostname"
    ok "${label}: HTTPS aktiv: https://${ip}/ · HTTP leitet automatisch um."
}

# V88 · verwaltete TLS-Zertifikate automatisch erneuern.
# Die lokale CA bleibt unter /home/Data persistent. Alle vom Installer verwalteten
# nginx-Endpunkte werden registriert und wöchentlich geprüft. Zertifikate werden
# 45 Tage vor Ablauf erneuert und nginx anschließend ohne Downtime neu geladen.
install_managed_tls_renewer_v88() {
    ensure_local_ca_v65

    local renewer="/usr/local/sbin/proxmox-master-tls-renew"
    local service="/etc/systemd/system/proxmox-master-tls-renew.service"
    local timer="/etc/systemd/system/proxmox-master-tls-renew.timer"

    cat > "$renewer" <<'__TLS_RENEWER_V88__'
#!/usr/bin/env bash
set -Eeuo pipefail

CA_ROOT="/home/Data/proxmox-installer/tls"
CA_CERT="${CA_ROOT}/proxmox-local-ca.crt"
CA_KEY="${CA_ROOT}/proxmox-local-ca.key"
REGISTRY="${CA_ROOT}/managed-services.tsv"
DAYS=397
CHECKEND=$((45 * 24 * 60 * 60))

[[ -s "$CA_CERT" && -s "$CA_KEY" ]] || exit 0
[[ -s "$REGISTRY" ]] || exit 0

issue_cert() {
    local ip="$1" hostname="$2" out="$3"
    mkdir -p "$out"
    chmod 700 "$out"

    cat > "${out}/service.ext" <<EOF
subjectAltName=IP:${ip},DNS:${hostname},DNS:${hostname}.local
basicConstraints=critical,CA:FALSE
extendedKeyUsage=serverAuth
keyUsage=critical,digitalSignature,keyEncipherment
subjectKeyIdentifier=hash
authorityKeyIdentifier=keyid,issuer
EOF

    openssl req -nodes -newkey rsa:2048 -sha256 \
        -keyout "${out}/service.key" \
        -out "${out}/service.csr" \
        -subj "/C=DE/ST=Deutschland/L=HomeLab/O=Proxmox/OU=Proxmox/CN=${hostname}" \
        >/dev/null 2>&1

    openssl x509 -req -sha256 -days "$DAYS" \
        -in "${out}/service.csr" \
        -CA "$CA_CERT" -CAkey "$CA_KEY" -CAcreateserial \
        -out "${out}/service.crt" -extfile "${out}/service.ext" \
        >/dev/null 2>&1

    chmod 600 "${out}/service.key"
    chmod 644 "${out}/service.crt"
}

while IFS=$'\t' read -r kind id label ip hostname; do
    [[ -n "${kind:-}" && "${kind:0:1}" != "#" ]] || continue
    [[ -n "${ip:-}" && -n "${hostname:-}" ]] || continue

    if [[ "$kind" == "lxc" ]]; then
        [[ "$id" =~ ^[0-9]+$ ]] || continue
        pct config "$id" >/dev/null 2>&1 || continue
        pct status "$id" 2>/dev/null | grep -q 'status: running' || continue

        if pct exec "$id" -- test -s /etc/pve-master/tls/service.crt \
           && pct exec "$id" -- cat /etc/pve-master/tls/service.crt 2>/dev/null \
                | openssl x509 -checkend "$CHECKEND" -noout >/dev/null 2>&1; then
            continue
        fi

        tmp="$(mktemp -d /tmp/pve-master-tls-renew.XXXXXX)"
        issue_cert "$ip" "$hostname" "$tmp"
        pct exec "$id" -- mkdir -p /etc/pve-master/tls
        pct push "$id" "$tmp/service.crt" /etc/pve-master/tls/service.crt -perms 0644 >/dev/null
        pct push "$id" "$tmp/service.key" /etc/pve-master/tls/service.key -perms 0600 >/dev/null
        rm -rf "$tmp"
        pct exec "$id" -- nginx -t >/dev/null 2>&1
        pct exec "$id" -- systemctl reload nginx >/dev/null 2>&1 || pct exec "$id" -- systemctl restart nginx >/dev/null 2>&1
        logger -t proxmox-master-tls "renewed ${label} (${ip})"

    elif [[ "$kind" == "pbs-native" ]]; then
        [[ "$id" =~ ^[0-9]+$ ]] || continue
        pct config "$id" >/dev/null 2>&1 || continue
        pct status "$id" 2>/dev/null | grep -q 'status: running' || continue

        if pct exec "$id" -- test -s /etc/proxmox-backup/proxy.pem \
           && pct exec "$id" -- cat /etc/proxmox-backup/proxy.pem 2>/dev/null \
                | openssl x509 -checkend "$CHECKEND" -noout >/dev/null 2>&1; then
            continue
        fi

        tmp="$(mktemp -d /tmp/pbs-native-tls-renew.XXXXXX)"
        issue_cert "$ip" "$hostname" "$tmp"
        pct push "$id" "$tmp/service.crt" /etc/proxmox-backup/proxy.pem -perms 0640 >/dev/null
        pct push "$id" "$tmp/service.key" /etc/proxmox-backup/proxy.key -perms 0640 >/dev/null
        rm -rf "$tmp"
        pct exec "$id" -- chown root:backup /etc/proxmox-backup/proxy.pem /etc/proxmox-backup/proxy.key
        pct exec "$id" -- systemctl reload proxmox-backup-proxy >/dev/null 2>&1
        logger -t proxmox-master-tls "renewed PBS native certificate (${ip}:8007)"

    elif [[ "$kind" == "host-dashboard" ]]; then
        cert="/etc/pve-sensor-dashboard/dashboard.crt"
        key="/etc/pve-sensor-dashboard/dashboard.key"
        if [[ -s "$cert" ]] && openssl x509 -checkend "$CHECKEND" -noout -in "$cert" >/dev/null 2>&1; then
            continue
        fi

        tmp="$(mktemp -d /tmp/pve-dashboard-tls-renew.XXXXXX)"
        issue_cert "$ip" "$hostname" "$tmp"
        install -m 0644 "$tmp/service.crt" "$cert"
        install -m 0600 "$tmp/service.key" "$key"
        rm -rf "$tmp"
        nginx -t >/dev/null 2>&1 && systemctl reload nginx >/dev/null 2>&1
        logger -t proxmox-master-tls "renewed dashboard (${ip})"
    fi
done < "$REGISTRY"
__TLS_RENEWER_V88__

    chmod 700 "$renewer"

    cat > "$service" <<'EOF'
[Unit]
Description=Proxmox managed TLS certificate renewal
After=network-online.target pve-cluster.service
Wants=network-online.target

[Service]
Type=oneshot
ExecStart=/usr/local/sbin/proxmox-master-tls-renew
EOF

    cat > "$timer" <<'EOF'
[Unit]
Description=Weekly Proxmox TLS certificate renewal check

[Timer]
OnBootSec=15min
OnCalendar=weekly
RandomizedDelaySec=30min
Persistent=true
Unit=proxmox-master-tls-renew.service

[Install]
WantedBy=timers.target
EOF

    systemctl daemon-reload
    systemctl enable --now proxmox-master-tls-renew.timer >/dev/null 2>&1 || true
}

register_managed_tls_service_v88() {
    local kind="$1" id="$2" label="$3" ip="$4" hostname="$5"
    local registry="${LOCAL_CA_ROOT}/managed-services.tsv"
    local tmp="${registry}.tmp.$$"

    ensure_local_ca_v65
    mkdir -p "$LOCAL_CA_ROOT"
    touch "$registry"
    chmod 600 "$registry"

    awk -F '\t' -v k="$kind" -v i="$id" '!(NF >= 2 && $1 == k && $2 == i)' "$registry" > "$tmp" || true
    printf '%s\t%s\t%s\t%s\t%s\n' "$kind" "$id" "$label" "$ip" "$hostname" >> "$tmp"
    mv -f "$tmp" "$registry"
    chmod 600 "$registry"

    install_managed_tls_renewer_v88
}

# Bestehende PBS/Pulse/PVE-UPS-Aufrufe bleiben kompatibel,
# bekommen ab V65 aber automatisch Port 80 UND 443.
configure_lxc_web_port80() {
    configure_lxc_web_standard_ports_v65 "$@"
}

# COMMUNITY-SCRIPTS ERWEITERUNGEN
# =============================================================================


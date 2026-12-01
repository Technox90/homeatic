#!/usr/bin/env bash
set -Eeuo pipefail

DB="/opt/pihole/etc-pihole/gravity.db"
STAMP="$(date +%Y%m%d-%H%M%S)"
BACKUP="/opt/pihole/etc-pihole/gravity.db.pre-v82-${STAMP}"

BLOCK_PRO="https://raw.githubusercontent.com/hagezi/dns-blocklists/main/adblock/pro.txt"
BLOCK_TIF="https://raw.githubusercontent.com/hagezi/dns-blocklists/main/adblock/tif.txt"
ALLOW_TOBI="https://raw.githubusercontent.com/Technox90/homeatic/refs/heads/main/pihole/allowlist/allowlist.txt"
ALLOW_REFERRAL="https://raw.githubusercontent.com/hagezi/dns-blocklists/main/adblock/whitelist-referral-native.txt"
OLD_ALLOW_TOBI="https://raw.githubusercontent.com/Technox90/projekte/refs/heads/main/tobi-whitelist"

echo "============================================================"
echo " PI-HOLE STANDARDLISTEN V115"
echo "============================================================"
echo

docker ps --format '{{.Names}}' | grep -qx pihole || {
    echo "FEHLER: Docker-Container 'pihole' läuft nicht."
    exit 1
}

echo "Warte auf gravity.db ..."

for i in $(seq 1 45); do
    if [[ -s "$DB" ]]; then
        break
    fi

    if (( i == 10 )); then
        docker exec pihole pihole -g >/dev/null 2>&1 || true
    fi

    sleep 2
done

[[ -s "$DB" ]] || {
    echo "FEHLER: gravity.db wurde nicht gefunden: $DB"
    exit 1
}

if ! docker exec pihole pihole-FTL sqlite3 /etc/pihole/gravity.db \
    "PRAGMA table_info(adlist);" \
    | grep -q '|type|'; then
    echo "FEHLER: Pi-hole gravity.db unterstützt noch keine"
    echo "abonnierten Allowlisten (adlist.type fehlt)."
    echo "Für diese V82-Konfiguration wird Pi-hole v6 benötigt."
    exit 1
fi

cp -a "$DB" "$BACKUP"

echo "Backup:"
echo "  $BACKUP"
echo

SQL_FILE="/tmp/pihole-standardlisten-v82.sql"

cat > "$SQL_FILE" <<SQL
.timeout 30000
PRAGMA foreign_keys=ON;
BEGIN TRANSACTION;

INSERT INTO adlist (
    address,
    enabled,
    comment,
    type
)
VALUES (
    '${BLOCK_PRO}',
    1,
    'V82 · HaGeZi Pro Blocklist',
    0
)
ON CONFLICT(address,type) DO UPDATE SET
    enabled=1,
    comment=excluded.comment,
    date_modified=cast(strftime('%s','now') as int);

INSERT INTO adlist (
    address,
    enabled,
    comment,
    type
)
VALUES (
    '${BLOCK_TIF}',
    1,
    'V82 · HaGeZi TIF Threat Intelligence Feeds',
    0
)
ON CONFLICT(address,type) DO UPDATE SET
    enabled=1,
    comment=excluded.comment,
    date_modified=cast(strftime('%s','now') as int);

INSERT INTO adlist (
    address,
    enabled,
    comment,
    type
)
VALUES (
    '${ALLOW_TOBI}',
    1,
    'V115 · Technox90 Homeatic Allowlist',
    1
)
ON CONFLICT(address,type) DO UPDATE SET
    enabled=1,
    comment=excluded.comment,
    date_modified=cast(strftime('%s','now') as int);

INSERT INTO adlist (
    address,
    enabled,
    comment,
    type
)
VALUES (
    '${ALLOW_REFERRAL}',
    1,
    'V82 · HaGeZi Allowlist Referral Native',
    1
)
ON CONFLICT(address,type) DO UPDATE SET
    enabled=1,
    comment=excluded.comment,
    date_modified=cast(strftime('%s','now') as int);

-- Alten, früher verwendeten Technox90/projekte-Eintrag entfernen.
DELETE FROM adlist
WHERE address = '${OLD_ALLOW_TOBI}'
  AND type = 1;

COMMIT;
SQL

# V126: docker exec muss STDIN mit -i offen halten. Ohne -i konnte SQLite
# erfolgreich starten, ohne die SQL-INSERTs tatsächlich zu erhalten.
docker exec -i pihole \
    pihole-FTL sqlite3 /etc/pihole/gravity.db \
    < "$SQL_FILE"

LIST_COUNT="$(
    docker exec pihole \
        pihole-FTL sqlite3 /etc/pihole/gravity.db \
        "SELECT COUNT(*) FROM adlist
         WHERE (address='${BLOCK_PRO}' AND type=0)
            OR (address='${BLOCK_TIF}' AND type=0)
            OR (address='${ALLOW_TOBI}' AND type=1)
            OR (address='${ALLOW_REFERRAL}' AND type=1);" \
        2>/dev/null |
    tr -d '[:space:]'
)"

if [[ "$LIST_COUNT" != "4" ]]; then
    echo "FEHLER: Standardlisten wurden nicht vollständig in gravity.db eingetragen."
    echo "Erwartet: 4 · Gefunden: ${LIST_COUNT:-0}"
    exit 1
fi

rm -f "$SQL_FILE"

echo "Listen eingetragen und verifiziert (4/4)."
echo
echo "Aktualisiere Gravity ..."
echo

if ! docker exec pihole pihole -g; then
    echo
    echo "FEHLER: pihole -g ist fehlgeschlagen."
    echo "Die Datenbank wurde vor der Änderung gesichert."
    echo "Backup: $BACKUP"
    exit 1
fi

echo
echo "============================================================"
echo " EINGETRAGENE LISTEN"
echo "============================================================"

docker exec pihole pihole-FTL sqlite3 -header -column \
    /etc/pihole/gravity.db \
    "SELECT
       CASE type
         WHEN 0 THEN 'BLOCK'
         WHEN 1 THEN 'ALLOW'
         ELSE 'TYPE ' || type
       END AS Art,
       enabled AS Aktiv,
       number AS Eintraege,
       invalid_domains AS Ungueltig,
       status AS Status,
       address AS URL
     FROM adlist
     WHERE address IN (
       '${BLOCK_PRO}',
       '${BLOCK_TIF}',
       '${ALLOW_TOBI}',
       '${ALLOW_REFERRAL}'
     )
     ORDER BY type,address;"

echo
echo "Fertig."

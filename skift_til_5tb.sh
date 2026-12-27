#!/bin/bash
#
# Skifter Stock Screener Lab over på den fulde database på 5TB-disken (mariadb-stockoverview, port 3307),
# når den fulde indhentning (koer_fuld.sh) er færdig:
#   1) venter på "INGEST AFSLUTTET" i loggen
#   2) peger screenerens PHP-config på den nye base (den gamle gemmes som config.stocks.php)
#   3) benchmarks, precompute og den lille historik mod den nye base
#   4) kontrol: mindst 15.000 primære selskaber med nøgletal, ellers tilbage til den gamle config
#   5) upload til simply
#   6) kontrol af den rigtige side (screener.ans-consulting.dk): mindst 15.000 selskaber og en graf for AAPL.
#      Fejler uploaden eller kontrollen, lægges den gamle base op igen, så siden ikke står i stykker
#   7) natjobbet kl. 4 slås til igen
# Log: logs/skift-5tb.log. Startet 2026-12-27 med setsid nohup.
set -u
set -o pipefail
R=/home/allan/stockOverview
S=$R/screener
cd "$R"
exec >> logs/skift-5tb.log 2>&1
INDLOG=logs/indhentning-fuld-20261227.log
API=https://screener.ans-consulting.dk/api.php
UA=StockScreenerLab-tjek/1.0

# Svarer den rigtige side med mindst $1 selskaber og en graf for AAPL? (exit 0 = ja)
siden_virker() {
  local q s
  q=$(mktemp); s=$(mktemp)
  curl -s --max-time 120 -A "$UA" "$API?action=query&limit=2" -o "$q"
  curl -s --max-time 120 -A "$UA" "$API?action=stock&symbol=AAPL&window=1y" -o "$s"
  python3 - "$1" "$q" "$s" <<'PY'
import json, sys
mindst = int(sys.argv[1])
try:
    q = json.load(open(sys.argv[2], encoding="utf-8"))
    s = json.load(open(sys.argv[3], encoding="utf-8"))
    n, punkter = int(q.get("total") or 0), len(s.get("points") or [])
except Exception as e:
    print("rigtige side: svarer ikke med JSON:", e)
    sys.exit(1)
print(f"rigtige side: {n} selskaber, {punkter} punkter i AAPL-grafen")
sys.exit(0 if n >= mindst and punkter >= 50 else 1)
PY
  local rc=$?
  rm -f "$q" "$s"
  return $rc
}

echo "=== $(date '+%F %T') venter på den fulde indhentning (genstartet: kontrollerer også den rigtige side efter uploaden)"
while ! grep -q "INGEST AFSLUTTET" "$INDLOG"; do
  if ! pgrep -f "plexus-classworlds" >/dev/null; then
    sleep 60
    grep -q "INGEST AFSLUTTET" "$INDLOG" || { echo "indhentningen kører ikke og er ikke afsluttet: stopper uden at skifte"; exit 1; }
  fi
  sleep 300
done
echo "=== $(date '+%F %T') indhentningen er færdig"
grep -A6 "INGEST AFSLUTTET" "$INDLOG"

tilbage() { echo "$1: skifter tilbage til den gamle base"; cp "$S/config/config.stocks.php" "$S/config/config.php"; exit 1; }

set -a; . config/5tb.env; set +a
[ -f "$S/config/config.stocks.php" ] || cp "$S/config/config.php" "$S/config/config.stocks.php"
php -r '
$c = require "'"$S"'/config/config.stocks.php";
$c["db"] = ["host" => "127.0.0.1", "port" => 3307, "name" => "stockoverview",
  "user" => getenv("STOCKOVERVIEW_DB_USER"), "pass" => getenv("STOCKOVERVIEW_DB_PASS"), "charset" => "utf8mb4"];
echo "<?php\n// Stock Screener Lab: den fulde base på 5TB-disken (mariadb-stockoverview, port 3307).\n// Den gamle (stocks-basen på Linux-partitionen) er config.stocks.php.\nreturn " . var_export($c, true) . ";\n";
' > "$S/config/config.5tb.php" || tilbage "den nye config kunne ikke laves"
chmod 600 "$S/config/config.5tb.php"
cp "$S/config/config.5tb.php" "$S/config/config.php"

cd "$S"
echo "=== $(date '+%F %T') benchmarks"
php bin/fetch_benchmarks.php | tail -2 || tilbage "benchmarks fejlede"
echo "=== $(date '+%F %T') precompute"
php bin/precompute.php | tail -4 || tilbage "precompute fejlede"
echo "=== $(date '+%F %T') historik"
php bin/build_hist.php | tail -2 || tilbage "historikken fejlede"

N=$(php -r 'require "web/lib/db.php"; echo db()->query("SELECT COUNT(*) FROM " . t("screener") . " WHERE is_primary = 1 AND quality_1y IS NOT NULL")->fetchColumn();')
echo "primære selskaber med nøgletal: $N"
[ "${N:-0}" -ge 15000 ] || tilbage "for få selskaber"

echo "=== $(date '+%F %T') upload til simply"
if ! bash bin/push_to_simply.sh || ! siden_virker 15000; then
  echo "=== $(date '+%F %T') den rigtige side virker ikke med den nye base: lægger den gamle op igen"
  cp "$S/config/config.stocks.php" "$S/config/config.php"
  bash bin/push_to_simply.sh
  if siden_virker 5000; then echo "den gamle base er oppe igen"; else echo "ADVARSEL: den rigtige side svarer heller ikke med den gamle base"; fi
  exit 1
fi

cd "$R"
crontab -l | sed 's|^#0 4 \* \* \* /home/allan/stockOverview/daily_update.sh|0 4 * * * /home/allan/stockOverview/daily_update.sh|' | crontab -
crontab -l | grep stockOverview
echo "=== $(date '+%F %T') skiftet: screeneren kører på den fulde base"

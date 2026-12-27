#!/bin/bash
#
# Skifter Stock Screener Lab over på den fulde database på 5TB-disken (mariadb-stockoverview, port 3307),
# når den fulde indhentning (koer_fuld.sh) er færdig:
#   1) venter på "INGEST AFSLUTTET" i loggen
#   2) peger screenerens PHP-config på den nye base (den gamle gemmes som config.stocks.php)
#   3) benchmarks, precompute og den lille historik mod den nye base
#   4) kontrol: mindst 15.000 primære selskaber med nøgletal, ellers tilbage til den gamle config
#   5) upload til simply og natjobbet kl. 4 slået til igen
# Log: logs/skift-5tb.log. Startet 2026-12-27 med setsid nohup.
set -u
cd /home/allan/stockOverview
exec >> logs/skift-5tb.log 2>&1
INDLOG=logs/indhentning-fuld-20261227.log

echo "=== $(date '+%F %T') venter på den fulde indhentning"
while ! grep -q "INGEST AFSLUTTET" "$INDLOG"; do
  if ! pgrep -f "plexus-classworlds" >/dev/null; then
    sleep 60
    grep -q "INGEST AFSLUTTET" "$INDLOG" || { echo "indhentningen kører ikke og er ikke afsluttet: stopper uden at skifte"; exit 1; }
  fi
  sleep 300
done
echo "=== $(date '+%F %T') indhentningen er færdig"
grep -A6 "INGEST AFSLUTTET" "$INDLOG"

tilbage() { echo "$1: skifter tilbage til den gamle base"; cp screener/config/config.stocks.php screener/config/config.php; exit 1; }

set -a; . config/5tb.env; set +a
[ -f screener/config/config.stocks.php ] || cp screener/config/config.php screener/config/config.stocks.php
php -r '
$c = require "screener/config/config.stocks.php";
$c["db"] = ["host" => "127.0.0.1", "port" => 3307, "name" => "stockoverview",
  "user" => getenv("STOCKOVERVIEW_DB_USER"), "pass" => getenv("STOCKOVERVIEW_DB_PASS"), "charset" => "utf8mb4"];
echo "<?php\n// Stock Screener Lab: den fulde base på 5TB-disken (mariadb-stockoverview, port 3307).\n// Den gamle (stocks-basen på Linux-partitionen) er config.stocks.php.\nreturn " . var_export($c, true) . ";\n";
' > screener/config/config.5tb.php
chmod 600 screener/config/config.5tb.php
cp screener/config/config.5tb.php screener/config/config.php

cd screener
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
bash bin/push_to_simply.sh || { echo "uploaden fejlede (config peger stadig på den nye base, natjobbet er ikke slået til)"; exit 1; }

cd /home/allan/stockOverview
crontab -l | sed 's|^#0 4 \* \* \* /home/allan/stockOverview/daily_update.sh|0 4 * * * /home/allan/stockOverview/daily_update.sh|' | crontab -
crontab -l | grep stockOverview
echo "=== $(date '+%F %T') skiftet: screeneren kører på den fulde base"

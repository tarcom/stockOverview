#!/bin/bash
#
# Lægger screenerens webdel op på screener.ans-consulting.dk (simply.com).
# Køres fra BOOK6 i Git Bash: HTPC har koden og simply.cnf, men ingen SSH-adgang til simply.
#
#   bash deploy_simply.sh      (scriptet henter selv filerne fra HTPC over SSH)
#
# Webdelen (web/) erstatter mappen ~/screener på webhotellet; config/config.php laves af
# HTPC's config.php + deploy/simply.cnf med compact_hist = true (graferne læser den lille
# historik i stockOverview_hist). Brugernes gemte filtre ligger i databasen og røres ikke.
set -euo pipefail
VAERT=ans-consulting.dk@ssh.simply.com
TMP=$(mktemp -d); trap 'rm -rf "$TMP"' EXIT
ssh htpc 'tar -C ~/stockOverview/screener/web -cz .' > "$TMP/web.tgz"
ssh htpc 'cd ~/stockOverview/screener && php -r '"'"'
$c = require "config/config.php";
$cnf = parse_ini_file("deploy/simply.cnf", true)["client"];
$c["db"] = ["host" => $cnf["host"], "port" => 3306, "name" => "ans_consulting_dk_db_screener",
  "user" => $cnf["user"], "pass" => $cnf["password"], "charset" => "utf8mb4"];
$c["compact_hist"] = true;
echo "<?php\n// Webhotellets config (screener.ans-consulting.dk), lavet af bin/deploy_simply.sh. Ikke i git.\nreturn " . var_export($c, true) . ";\n";
'"'"'' > "$TMP/config.php"
scp -q "$TMP/web.tgz" "$VAERT:screener-web.tgz"
ssh "$VAERT" 'set -e; rm -rf screener.ny; mkdir -p screener.ny/config; tar -xzf screener-web.tgz -C screener.ny; rm screener-web.tgz
  printf "Require all denied\n" > screener.ny/config/.htaccess
  printf "Options -Indexes\nHeader set X-Robots-Tag \"noindex\"\n" > screener.ny/.htaccess'
scp -q "$TMP/config.php" "$VAERT:screener.ny/config/config.php"
ssh "$VAERT" 'set -e; chmod 600 screener.ny/config/config.php; /usr/local/bin/php -l screener.ny/config/config.php >/dev/null
  rm -rf screener.gl; mv screener screener.gl; mv screener.ny screener; rm -rf screener.gl'
code=$(curl -s -o /dev/null -w "%{http_code}" -A "QbIDeploy/1.0" "https://screener.ans-consulting.dk/api.php?action=query&limit=1")
echo "screener.ans-consulting.dk: $code"
[ "$code" = 200 ]

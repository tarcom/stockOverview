#!/bin/bash
#
# Daglig delta-sync af screener-data fra HTPC's lokale DB til simply.com (DB-til-DB).
# Simply tillader ekstern MySQL-adgang (mysql68.unoeuro.com), så vi bruger
# mysqldump | mysql direkte — hurtigere/enklere end HTTP-push'en til one.com.
#
#   - Små tabeller: full replace (drop+create+insert), de er små.
#   - Kurser: kun den lille historik (stockOverview_hist, ca. 30 MB), ikke prices.
#   - MariaDB 11.8 (HTPC) sorterer med utf8mb4_uca1400_ai_ci, som MySQL 8.4 (simply) ikke kender:
#     oversættes til utf8mb4_unicode_ci undervejs.
#   - userdata EKSKLUDERES bevidst: den holder live-brugernes gemte screens/favoritter
#     på simply og må ikke overskrives af HTPC's lokale (tomme) kopi.
#
# Kilde-creds læses fra screener/config/config.php; simply-creds fra
# screener/deploy/simply.cnf (gitignored).
#
set -o pipefail
DIR=/home/allan/stockOverview/screener
DSTCNF="$DIR/deploy/simply.cnf"
DSTDB=ans_consulting_dk_db_screener

[ -f "$DSTCNF" ] || { echo "push_to_simply: mangler $DSTCNF — springer over"; exit 0; }

# Lokal kilde fra PHP-config
read LH LU LP LN LPORT < <(php -r '$c=require "'"$DIR"'/config/config.php";$d=$c["db"];echo $d["host"]." ".$d["user"]." ".$d["pass"]." ".$d["name"]." ".($d["port"] ?? 3306);')
SRCCNF=$(mktemp); umask 077
printf '[client]\nhost=%s\nport=%s\nuser=%s\npassword=%s\n' "$LH" "$LPORT" "$LU" "$LP" > "$SRCCNF"

FULL="stockOverview_screener stockOverview_securities stockOverview_indexes stockOverview_fx stockOverview_ingest_log stockOverview_runs stockOverview_cache stockOverview_hist"

mysqldump --defaults-extra-file="$SRCCNF" --no-tablespaces --single-transaction --skip-lock-tables --hex-blob "$LN" $FULL \
  | sed -e "s/utf8mb4_uca1400_ai_ci/utf8mb4_unicode_ci/g" \
  | mysql --defaults-extra-file="$DSTCNF" "$DSTDB"
RC1=$?

# Dagskurserne sendes ikke længere: webhotellet har kun den lille historik (stockOverview_hist,
# bygget af bin/build_hist.php), så QbI og de andre sider beholder pladsen.
RC2=0

rm -f "$SRCCNF"
echo "push_to_simply: tabeller_rc=$RC1"
[ $RC1 -eq 0 ] && [ $RC2 -eq 0 ]

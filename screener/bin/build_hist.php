<?php
/**
 * Bygger den lille kurshistorik, som webhotellet får i stedet for hele prices-tabellen.
 *
 * Én række pr. aktie i stockOverview_hist med en komprimeret serie: daglige kurser de seneste
 * 200 dage, så den sidste kurs i hver uge tilbage til 3 år og den sidste i hver måned derefter.
 * Fylder ca. 4 KB pr. aktie (ca. 35 MB for 8.300 aktier), hvor prices fylder flere GB.
 * Graferne på webhotellet læser serien (cfg 'compact_hist'); lokalt bruges prices som før.
 *
 *   php bin/build_hist.php
 */
require __DIR__ . '/../web/lib/db.php';

$pdo = db();
$pdo->exec("CREATE TABLE IF NOT EXISTS " . t('hist') . " (
    symbol VARCHAR(24) NOT NULL PRIMARY KEY,
    n INT NOT NULL,
    first_date DATE NULL,
    last_date DATE NULL,
    serie MEDIUMBLOB NOT NULL,
    updated_at DATETIME NOT NULL
) ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");

$symbols = $pdo->query("SELECT symbol FROM " . t('screener'))->fetchAll(PDO::FETCH_COLUMN);
$cut1 = (new DateTime('-200 days'))->format('Y-m-d');
$cut2 = (new DateTime('-3 years'))->format('Y-m-d');
$q = $pdo->prepare("SELECT price_date, COALESCE(adj_close, close) p, volume FROM " . t('prices') . "
    WHERE symbol = ? AND COALESCE(adj_close, close) IS NOT NULL ORDER BY price_date");
$ins = $pdo->prepare("REPLACE INTO " . t('hist') . " (symbol, n, first_date, last_date, serie, updated_at)
    VALUES (?, ?, ?, ?, ?, NOW())");

$t0 = microtime(true);
$rows = 0;
$bytes = 0;
foreach ($symbols as $i => $sym) {
    $q->execute([$sym]);
    $spand = [];
    foreach ($q as $r) {
        $d = $r['price_date'];
        if ($d >= $cut1) $k = 'd' . $d;
        elseif ($d >= $cut2) $k = 'w' . date('oW', strtotime($d));
        else $k = 'm' . substr($d, 0, 7);
        // sidste række i spanden vinder (rækkerne kommer i datoorden)
        $spand[$k] = [$d, round((float) $r['p'], 6), $r['volume'] !== null ? (int) $r['volume'] : null];
    }
    if (!$spand) continue;
    $serie = array_values($spand);
    $blob = gzcompress(json_encode($serie), 6);
    $ins->execute([$sym, count($serie), $serie[0][0], end($serie)[0], $blob]);
    $rows += count($serie);
    $bytes += strlen($blob);
    if (($i + 1) % 1000 === 0) printf("[%d/%d] %.0fs\n", $i + 1, count($symbols), microtime(true) - $t0);
}
// aktier, der er røget ud af screeneren, skal heller ikke ligge i historikken
$pdo->exec("DELETE h FROM " . t('hist') . " h LEFT JOIN " . t('screener') . " s ON s.symbol = h.symbol WHERE s.symbol IS NULL");
printf("Historik: %d aktier, %d punkter, %.1f MB komprimeret, %.0fs\n", count($symbols), $rows, $bytes / 1e6, microtime(true) - $t0);

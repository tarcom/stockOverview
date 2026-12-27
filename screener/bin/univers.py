#!/usr/bin/env python3
"""Vælger screenerens univers: de største aktier i USA, Europa og Norden efter markedsværdi.

Henter Yahoos egen screener (samme kilde som ingesten) side for side og skriver én ticker
pr. linje til doc/univers.txt. Ingesten læser filen via INGEST_SYMBOLS_FILE.

  python3 screener/bin/univers.py            # standardkvoter, ca. 10.000 aktier
  python3 screener/bin/univers.py --vis      # skriv kun antal pr. region, gem intet
"""
import argparse
import re
import json
import sys
import time
from pathlib import Path

import requests

ROD = Path(__file__).resolve().parents[2]
UD = ROD / "doc" / "univers.txt"

# region -> (antal, tilladte børser). Kvoterne giver tilsammen ca. 10.000.
KVOTER = {
    "us": (5500, {"NMS", "NYQ", "NGM", "NCM", "ASE", "PCX", "BTS", "NYS"}),
    "dk": (180, {"CPH"}), "se": (600, {"STO"}), "no": (300, {"OSL"}), "fi": (180, {"HEL"}), "is": (25, {"ICE"}),
    "gb": (900, {"LSE"}), "de": (500, {"GER"}), "fr": (450, {"PAR"}), "ch": (230, {"EBS"}), "nl": (130, {"AMS"}),
    "it": (300, {"MIL"}), "es": (150, {"MCE"}), "be": (110, {"BRU"}), "at": (60, {"VIE"}), "ie": (40, {"ISE"}),
    "pt": (40, {"LIS"}), "pl": (220, {"WSE"}), "gr": (60, {"ATH"}),
}
# Præferenceaktier, warrants, units og rettigheder (fx BAC-PB, XYZ-WT, ABC-U) er ikke selskaber for sig.
UDELUK = re.compile(r"-(P[A-Z]?|WT|W|U|UN|R|RT)$")
UA = "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/143.0 Safari/537.36"


def session():
    s = requests.Session()
    s.headers["User-Agent"] = UA
    try:
        s.get("https://fc.yahoo.com", timeout=15)
    except requests.RequestException:
        pass
    crumb = s.get("https://query2.finance.yahoo.com/v1/test/getcrumb", timeout=15).text.strip()
    if not crumb or "<" in crumb:
        sys.exit(f"Fik ingen crumb fra Yahoo: {crumb[:80]!r}")
    return s, crumb


def side(s, crumb, region, offset, size=250):
    body = {"size": size, "offset": offset, "sortField": "intradaymarketcap", "sortType": "DESC",
            "quoteType": "EQUITY", "userId": "", "userIdType": "guid",
            "query": {"operator": "AND", "operands": [
                {"operator": "or", "operands": [{"operator": "EQ", "operands": ["region", region]}]},
                {"operator": "gt", "operands": ["intradaymarketcap", 50_000_000]}]}}
    url = (f"https://query2.finance.yahoo.com/v1/finance/screener?crumb={crumb}"
           "&lang=en-US&region=US&formatted=false&corsDomain=finance.yahoo.com")
    for forsøg in range(5):
        r = s.post(url, json=body, timeout=30)
        if r.status_code == 200:
            res = r.json()["finance"]["result"][0]
            return res.get("quotes", []), res.get("total", 0)
        time.sleep(5 * (forsøg + 1))
    raise RuntimeError(f"{region} offset {offset}: HTTP {r.status_code} {r.text[:200]}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--vis", action="store_true")
    a = ap.parse_args()
    s, crumb = session()
    valgt, set_ = [], set()
    for region, (antal, børser) in KVOTER.items():
        fundet, offset, total = [], 0, None
        while len(fundet) < antal:
            quotes, total = side(s, crumb, region, offset)
            if not quotes:
                break
            for q in quotes:
                sym = q.get("symbol")
                if not sym or sym in set_:
                    continue
                if børser and q.get("exchange") not in børser:
                    continue
                if UDELUK.search(sym):
                    continue
                fundet.append(sym)
                set_.add(sym)
                if len(fundet) >= antal:
                    break
            offset += len(quotes)
            if offset >= (total or 0):
                break
            time.sleep(0.6)
        print(f"{region}: {len(fundet)} (af {total})", flush=True)
        valgt += fundet
    print(f"I alt: {len(valgt)}")
    if not a.vis:
        UD.write_text("\n".join(valgt) + "\n", encoding="utf-8")
        print(f"Skrevet: {UD}")


if __name__ == "__main__":
    main()

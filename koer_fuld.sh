#!/bin/bash
# Fuld indhentning til Stock Screener Labs database på 5TB-disken: alle symboler i doc/alle.txt
# (den gamle liste fra 2015 + de nuværende største aktier) med hele historikken. Kan genoptages:
# kør igen, så springer den symboler hentet inden for 7 dage over.
cd /home/allan/stockOverview
set -a; . config/5tb.env; set +a
export INGEST_SYMBOLS_FILE=doc/alle.txt
mvn -q -Dexec.cleanupDaemonThreads=false compile exec:java

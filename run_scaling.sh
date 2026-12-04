#!/bin/bash
# Thread scaling for the BabyBear parameter set: RAYON_NUM_THREADS in {1,2,4,8,10,14}, 5 runs each.
# M4 Pro has 10 performance + 4 efficiency cores, so any change in slope after 10 threads
# reflects that boundary, not memory bandwidth.
set -uo pipefail
HB="$(cd "$(dirname "$0")/../upstream/f7ed-HasteBoots-3a37135" && pwd)"
OUT="$(cd "$(dirname "$0")" && pwd)/results"
mkdir -p "$OUT/logs"
CSV="$OUT/scaling.csv"
echo "threads,run,prover_s,prover_pcs_s,prover_piop_s,peak_rss_mb" > "$CSV"
to_s() { python3 -c "import re,sys;v=sys.argv[1];m=re.match(r'([\d.]+)\s*(ms|µs|us|ns|s)',v);f={'s':1,'ms':1e-3,'µs':1e-6,'us':1e-6,'ns':1e-9}[m.group(2)];print(float(m.group(1))*f)" "$1"; }
cd "$HB"
for t in 1 2 4 8 10 14; do
  for i in 1 2 3 4 5; do
    log="$OUT/logs/scaling_babybear_t${t}_r${i}.log"
    RAYON_NUM_THREADS=$t /usr/bin/time -l ./target/release/examples/zk_nand_babybear > "$log" 2>&1
    pt=$(grep -m1 'Prover Total Time:' "$log" | sed 's/.*: //')
    pp=$(grep -m1 'Prover PCS Time' "$log" | sed 's/.*: //; s/,.*//')
    pi=$(grep -m1 'Prover PIOP Time:' "$log" | sed 's/.*: //')
    rss=$(grep -m1 'maximum resident set size' "$log" | awk '{printf "%.1f", $1/1048576}')
    echo "$t,$i,$(to_s "$pt"),$(to_s "$pp"),$(to_s "$pi"),$rss" >> "$CSV"
    echo "t=$t run $i: prover $pt"
  done
done

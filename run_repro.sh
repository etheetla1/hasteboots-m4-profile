#!/bin/bash
# Reproduce HasteBoots Table 2 (Brakedown PCS) on this machine: 3 param sets x N runs.
# Parses the example's own "SNARK Statistics Summary" into results/repro.csv.
set -uo pipefail
N=${N:-10}
HB="$(cd "$(dirname "$0")/../upstream/f7ed-HasteBoots-3a37135" && pwd)"
OUT="$(cd "$(dirname "$0")" && pwd)/results"
mkdir -p "$OUT/logs"
CSV="$OUT/repro.csv"
echo "param,run,threads,prover_s,prover_pcs_s,prover_piop_s,verifier_s,proof_mb,pcs_proof_mb,peak_rss_mb" > "$CSV"

to_s() { # "2.75s" | "526.7ms" | "40.6µs" -> seconds
  python3 -c "import re,sys;v=sys.argv[1];m=re.match(r'([\d.]+)\s*(ms|µs|us|ns|s)',v);f={'s':1,'ms':1e-3,'µs':1e-6,'us':1e-6,'ns':1e-9}[m.group(2)];print(float(m.group(1))*f)" "$1"
}

cd "$HB"
for p in zama babybear goldilocks; do
  for i in $(seq 1 "$N"); do
    log="$OUT/logs/${p}_r${i}_t${RAYON_NUM_THREADS:-all}.log"
    /usr/bin/time -l ./target/release/examples/zk_nand_$p > "$log" 2>&1
    pt=$(grep -m1 'Prover Total Time:' "$log" | sed 's/.*: //')
    pp=$(grep -m1 'Prover PCS Time' "$log" | sed 's/.*: //; s/,.*//')
    pi=$(grep -m1 'Prover PIOP Time:' "$log" | sed 's/.*: //')
    vt=$(grep -m1 'Verifier Total Time:' "$log" | sed 's/.*: //')
    ps=$(grep -m1 '^Proof Sizes:' "$log" | sed 's/Proof Sizes: //; s/ MB.*//')
    pcs=$(grep -m1 '^PCS Proof Sizes:' "$log" | sed 's/PCS Proof Sizes: //; s/ MB.*//')
    rss=$(grep -m1 'maximum resident set size' "$log" | awk '{printf "%.1f", $1/1048576}')
    echo "$p,$i,${RAYON_NUM_THREADS:-all},$(to_s "$pt"),$(to_s "$pp"),$(to_s "$pi"),$(to_s "$vt"),$ps,$pcs,$rss" >> "$CSV"
    echo "$p run $i: prover $pt, proof ${ps} MB, rss ${rss} MB"
  done
done

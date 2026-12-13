#!/bin/bash
# Batch sweep: HasteBoots batched NAND/PBS proof (BabyBear, Brakedown) at batch sizes 2^k.
# Uses ../upstream-batch (copy of upstream with LOG_BATCH_SIZE read from env; nothing else changed).
# Note: upstream's batch example replicates one blind-rotation trace across the batch.
set -uo pipefail
source ~/.cargo/env 2>/dev/null
N=${N:-3}; KS=${KS:-"0 1 2 3 4 5"}
HB="$(cd "$(dirname "$0")/../upstream-batch" && pwd)"
OUT="$(cd "$(dirname "$0")" && pwd)/results"; mkdir -p "$OUT/logs"
CSV="$OUT/batch.csv"
echo "batch,run,prover_s,prover_pcs_s,verifier_s,proof_mb,max_rss_mb,peak_footprint_mb,wall_s" > "$CSV"
to_s() { python3 -c "import re,sys;m=re.match(r'([\d.]+)\s*(ms|µs|us|ns|s)',sys.argv[1]);print(float(m.group(1))*{'s':1,'ms':1e-3,'µs':1e-6,'us':1e-6,'ns':1e-9}[m.group(2)])" "$1"; }
cd "$HB"
for k in $KS; do b=$((1<<k)); for i in $(seq 1 "$N"); do
  log="$OUT/logs/batch_b${b}_r${i}.log"
  LOG_BATCH_SIZE=$k /usr/bin/time -l ./target/release/examples/zk_nand_batch > "$log" 2>&1 || { echo "b=$b run $i FAILED"; continue; }
  pt=$(grep -m1 'Prover Total Time:' "$log" | sed 's/.*: //')
  pp=$(grep -m1 'Prover PCS Time' "$log" | sed 's/.*: //; s/,.*//')
  vt=$(grep -m1 'Verifier Total Time:' "$log" | sed 's/.*: //')
  ps=$(grep -m1 '^Proof Sizes:' "$log" | sed 's/Proof Sizes: //; s/ MB.*//')
  rss=$(grep -m1 'maximum resident set size' "$log" | awk '{printf "%.1f",$1/1048576}')
  pf=$(grep -m1 'peak memory footprint' "$log" | awk '{printf "%.1f",$1/1048576}')
  wall=$(grep -m1 ' real ' "$log" | awk '{print $1}')
  echo "$b,$i,$(to_s "$pt"),$(to_s "$pp"),$(to_s "$vt"),$ps,$rss,$pf,$wall" >> "$CSV"
  echo "b=$b run $i: prover $pt proof ${ps}MB rss ${rss}MB footprint ${pf}MB"
done; done

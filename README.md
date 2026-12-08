# HasteBoots on Apple M4 Pro: reproduction and profile

A reproduction and CPU profile of the HasteBoots prover (Liu et al., USENIX Security 2026), which produces succinct arguments that a TFHE programmable bootstrapping was computed correctly. I wanted to know three things about verifiable FHE on a laptop-class CPU: where prover time goes, how it scales across cores, and what it costs in memory and proof size.

Upstream code: HasteBoots v1.0 artifact, [Zenodo 10.5281/zenodo.20275781](https://doi.org/10.5281/zenodo.20275781). It is not vendored here. Download it into `../upstream/` to rerun.

## Setup

- Apple M4 Pro (10 performance + 4 efficiency cores), 64 GB unified memory, macOS 26.6.2
- rustc 1.100.1, `cargo build -r -p vfhe --examples`, upstream code unmodified
- Commitment scheme: Brakedown (the only PCS in the released code)
- Peak memory is `/usr/bin/time -l` maximum resident set size for the whole example process: FHE setup, trace, prove and verify. It is not prover-only memory.

## 1. Reproduction of Table 2 (10 runs per parameter set, all threads)

| Parameter set | Prover (mean ± sd) | Paper (M4 Pro) | PCS share of prover | Verifier | Proof size (paper) | Peak RSS |
|---|---|---|---|---|---|---|
| Zama | 6.33 ± 0.55 s | 8.45 s | 27.3% | 372 ms | 181.54 MB (181.55) | 14.2 GB |
| BabyBear | 2.86 ± 0.05 s | 3.51 s | 19.8% | 202 ms | 135.45 MB (135.45) | 5.7 GB |
| Goldilocks | 3.82 ± 0.10 s | 5.09 s | 25.6% | 278 ms | 162.52 MB (162.51) | 12.0 GB |

Proof sizes match the paper exactly. Prover times are 19–25% lower than the paper's. I didn't investigate why; the compiler version and chip bin are the obvious candidates.

## 2. Thread scaling (BabyBear, `RAYON_NUM_THREADS`, 5 runs each)

| Threads | Prover | Speedup | PCS | PIOP |
|---|---|---|---|---|
| 1 | 10.49 s | 1.00x | 1.71 s | 8.78 s |
| 2 | 6.14 s | 1.71x | 1.06 s | 5.08 s |
| 4 | 4.10 s | 2.56x | 0.73 s | 3.38 s |
| 8 | 3.12 s | 3.36x | 0.57 s | 2.55 s |
| 10 | 2.99 s | 3.51x | 0.55 s | 2.44 s |
| 14 | 2.92 s | 3.59x | 0.56 s | 2.37 s |

Speedup reaches 3.6x on 14 cores (26% parallel efficiency). An Amdahl fit at 4 and 8 threads gives about 19% effectively serial work. The 10→14 step adds efficiency cores, so the flat tail there isn't evidence of a memory-bandwidth limit. I didn't measure bandwidth.

## 3. Where CPU time goes (samply, BabyBear, one run, 2 kHz, whole process)

By prover phase (innermost frame naming a component):

| Phase | Share of CPU time |
|---|---|
| Sumcheck (PIOP) | ~64% |
| Brakedown linear-code encoding | ~23% |
| SHA-256 / Merkle | ~3% |
| FHE / lattice | ~1% |

By kind of work at the leaf:
- **55.9%** of all CPU samples are a single function: multiplication in the degree-4 extension of BabyBear (`BinomialExtensionField<BabyBear, 4>::mul`).
- At least 12.5% is threads waiting or yielding (`__psynch_cvwait`, `swtch_pri`). Rayon helper frames make the exact split between compute and waiting unclear.
- About 8% is allocation and memory movement, and about 4% is SHA-256 compression.

## What I take from this

1. On CPU, the prover is dominated by extension-field multiplication inside sumcheck. NoCap-style hardware (wide modular multiply arrays) targets exactly this operation, so a prover accelerator would cut prover time.
2. It wouldn't touch the other two costs. Proofs are 135–182 MB per bootstrapping, and the process peaks at 6–14 GB. Proof size is a property of the commitment scheme (Brakedown). The authors' spreadsheet shows smaller-proof alternatives (BaseFold, Dory) cost much more prover time, or rely on pairings that aren't post-quantum. Deciding the right design point means co-designing the proof system and the hardware together.
3. Multicore scaling stops at ~3.6x, so a laptop CPU won't close the gap by adding cores.

## Limits

- Brakedown only. BaseFold and Dory numbers are the authors', from a different codebase; I didn't rerun them.
- One profile run, sampled at 2 kHz. Phase attribution comes from keyword matching on symbol names, so treat the percentages as approximate.
- RSS covers the whole process, not just the prover.
- I didn't check whether these arguments are zero-knowledge. The paper calls them succinct arguments.

## Reproduce

```bash
bench/run_repro.sh                  # Table 2, writes results/repro.csv
bench/run_scaling.sh                # thread scaling, writes results/scaling.csv
samply record --save-only --unstable-presymbolicate --rate 2000 \
  -o results/profile/babybear.json.gz <debug-info build>/zk_nand_babybear
python3 bench/analyze_profile.py results/profile/babybear.json.gz
```

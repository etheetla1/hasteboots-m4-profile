#!/usr/bin/env python3
"""Summarize a samply profile (--unstable-presymbolicate) by CPU time per function and per prover component.

Usage: analyze_profile.py profile.json.gz
Weights each sample by threadCPUDelta (CPU microseconds) when present, so idle threads don't count.
"""
import bisect, collections, gzip, json, re, sys

path = sys.argv[1]
prof = json.load(gzip.open(path))
syms = json.load(open(path.replace(".json.gz", ".json.syms.json")))
strtab = syms["string_table"]
libsyms = {}
for e in syms["data"]:
    tab = sorted((s["rva"], s["size"], strtab[s["symbol"]]) for s in e["symbol_table"])
    libsyms[e["debug_name"]] = ([t[0] for t in tab], tab)

def lookup(libname, rva):
    if libname not in libsyms:
        return f"[{libname}]"
    starts, tab = libsyms[libname]
    i = bisect.bisect_right(starts, rva) - 1
    if i >= 0 and rva < tab[i][0] + max(tab[i][1], 1):
        return tab[i][2]
    return f"[{libname}+{rva:#x}]"

def short(name):
    name = re.sub(r"<[^<>]*>", "", re.sub(r"<[^<>]*>", "", re.sub(r"<[^<>]*>", "", name)))
    return name[:110]

# Map each function to a prover component by keywords in its symbol (and its callers).
BUCKETS = [
    ("sumcheck", r"sumcheck|SumCheck|IOPProverState|prove_round"),
    ("brakedown_encode", r"expander|Expander|encode|Encode|add_multiplied_vector|SparseMatrix"),
    ("hash_merkle", r"sha|Sha|SHA|hash|Hash|merkle|Merkle|blake|keccak"),
    ("pcs_other", r"pcs::|brakedown|Brakedown"),
    ("piop_other", r"piop::|snarks::"),
    ("fhe_lattice", r"lattice::|fhe_core|tfhe|ntt|NTT"),
    ("alloc_memcpy", r"malloc|free|memcpy|memmove|memset|realloc|alloc::|_platform_mem"),
    ("rayon_sync", r"rayon|crossbeam|__psynch|__ulock|pthread|swtch|thread_switch"),
]

PHASES = [(b, p) for b, p in BUCKETS if b not in ("alloc_memcpy", "rayon_sync")]
LEAF = [
    ("field_arith", r"::mul$|::mul\b|::add\b|::sub\b|::neg\b|to_ef|mul_add|::square"),
    ("sync_wait", r"__psynch|swtch|__ulock|thread_switch|rayon::iter::plumbing|crossbeam"),
    ("memory", r"malloc|free|memmove|memcpy|memset|bzero|vm_deallocate|alloc::"),
    ("hash", r"sha2|sha256|compress|keccak|blake"),
]

def bucket_of(names):
    # phase = innermost frame (leaf -> root) naming a prover component
    for n in names:
        for b, pat in PHASES:
            if re.search(pat, n):
                return b
    return "other"

def leaf_kind(name):
    for b, pat in LEAF:
        if re.search(pat, name):
            return b
    return "other_compute"

self_t = collections.Counter(); incl_t = collections.Counter(); bucket_t = collections.Counter()
leaf_t = collections.Counter(); full_leaf = collections.Counter()
total = 0.0
for th in prof["threads"]:
    ft, fn, st, sa, rt = th["frameTable"], th["funcTable"], th["stackTable"], th["samples"], th["resourceTable"]
    libs = prof["libs"]
    def frame_name(fi):
        f = ft["func"][fi]
        res = fn["resource"][f]
        if res is None or res < 0:
            return th["stringArray"][fn["name"][f]]
        lib = libs[rt["lib"][res]]["debugName"]
        return lookup(lib, ft["address"][fi])
    cache = {}
    def stack_names(si):
        if si in cache:
            return cache[si]
        out = []
        s = si
        while s is not None:
            out.append(frame_name(st["frame"][s]))
            s = st["prefix"][s]
        cache[si] = out
        return out
    w = sa.get("threadCPUDelta") or sa.get("weight") or [1] * sa["length"]
    for si, cpu in zip(sa["stack"], w):
        if si is None or not cpu:
            continue
        names = stack_names(si)
        total += cpu
        self_t[short(names[0])] += cpu
        for n in set(map(short, names)):
            incl_t[n] += cpu
        # leaf-first: classify by the innermost frame that matches a bucket
        bucket_t[bucket_of(names)] += cpu
        leaf_t[leaf_kind(names[0])] += cpu
        full_leaf[names[0]] += cpu

print(f"Total CPU time sampled: {total/1e6:.2f} s across {len(prof['threads'])} threads\n")
print("CPU time by prover phase (innermost frame naming a component):")
for b, v in bucket_t.most_common():
    print(f"  {b:18s} {100*v/total:5.1f}%  {v/1e6:6.2f} s")
print("\nCPU time by kind of leaf work:")
for b, v in leaf_t.most_common():
    print(f"  {b:18s} {100*v/total:5.1f}%  {v/1e6:6.2f} s")
print("\nTop 5 leaf functions (full names):")
for n, v in full_leaf.most_common(5):
    print(f"  {100*v/total:5.1f}%  {n[:220]}")
print("\nTop 20 functions by self CPU time:")
for n, v in self_t.most_common(20):
    print(f"  {100*v/total:5.1f}%  {n}")

# Flow Ledger — `tjdevries/failwind.nvim`

## 1. Rules & Policy Audit (Step 1)
- **Effective license:** MIT (`LICENSE` at repo root; no copyleft headers in `lua/failwind/eval.lua` or `lua/failwind/utils.lua`). `rattle-opt` may be pushed publicly to `offlineartisan/failwind.nvim`.
- **AI policy:** None stated. Use standard rattlecage AI disclosure.
- **Issue-first rule:** None.
- **Base branch & template:** `master` (`4c474069222b678fb6a11b91928d992e6cf01ee7`), no `.github/pull_request_template.md`.
- **Open PRs:** None (`0` open PRs).
- **Pre-existing test observation:** `test/failwind_spec.lua` has 16 passing tests, 1 pending test, and 1 pre-existing failing debug assertion at line 310 (`eq(nil, au)` right before `eq("TextYankPost", au.event)`). We leave line 310 untouched and place our new tests in dedicated spec files (`test/hsl_spec.lua` and `test/brace_scanner_spec.lua`).
- **Two separate PRs:**
  1. Bug fix PR (`fix/hsl-zero-saturation-hex`): fix `css_functions.hsl` returning three raw floats `r, r, r` instead of `#RRGGBB` hex string when `s == 0` in `lua/failwind/eval.lua:75-78`.
  2. Optimization PR (`perf/brace-scanner-linear`): replace O(L^2) char-by-char string concatenation in `lua/failwind/utils.lua` (`fix_stupid_treesitter_brace`) with O(L) `{`-prescan fast path + byte-level contiguous slice scanner.

## 2. Proved Rattle Crates (Steps 2–3)
- **Host:** Linux x86-64, AMD Ryzen 9 7900X3D, Bazel 9.3.1, Rattle + AnTT.
- **Command:** `bazel test --disk_cache="$HOME/.cache/rattle-bazel-disk-cache" --local_resources=cpu=4 --nocache_test_results //... && bazel build --disk_cache="$HOME/.cache/rattle-bazel-disk-cache" --local_resources=cpu=4 //:failwind_bridge //:libfailwind_rattle.so`
- **Crates:**
  - `//base:failwind_base` (`#![total]`, `proved = True`, **0 axioms**, **0 `unproved`**): models upstream `fix_stupid_treesitter_brace` line-level 3-state quote-aware `{`-escaping FSM (`escape_line_base`) against `specs.escape-line`. `//base:failwind_base_test` PASSED.
  - `//opt:failwind_opt` (`#![total]`, `proved = True`, **0 axioms**, **0 `unproved`**): models `has_lbrace` fast-path pre-scan + contiguous chunked slice-copy scanner (`escape_line_opt`). Proves lemma `escape-no-lbrace` (any line with no `{` byte is invariant under the FSM) and full byte-for-byte equivalence `take result out.new == escape-line src.now repl.now` for ALL byte slices. `//opt:failwind_opt_test` PASSED.
  - `//:failwind_bridge` + `//:libfailwind_rattle.so`: exports `failwind_rattle_escape_line_base` and `failwind_rattle_escape_line_opt`. `objdump -d` confirms **0 `ud2` traps** in both exported functions.

## 3. Planted-Bug Checks (Steps 3–4)
- **Rattle `failwind_base`:** mutated `b == 123` -> `b == 125` inside double-quote branch of `base/src/lib.rt` -> `bazel test //base:failwind_base_test` REFUSED (CAUGHT). Restored.
- **Rattle `failwind_opt`:** mutated `src[i] == 123` -> `src[i] == 125` in `has_lbrace` of `opt/src/lib.rt` -> `bazel test //opt:failwind_opt_test` REFUSED (CAUGHT). Restored.
- **Native tests:** recorded on topic branches in Step 4.

## 4. Direct FFI Parity & Pinned CPU-0 Benchmarks (Steps 2–4)
- **Host:** Linux x86-64, AMD Ryzen 9 7900X3D, pinned CPU 0 (`flock /tmp/rattlecage-bench-cpu0.lock taskset -c 0`), 25 interleaved rounds after warm-up.
- **Parity:** 10/10 cases (both `string[]` and `string` inputs, including `examples/kickstart.css`) pass with 0 byte differences across `upstream-shipped`, `native-backport`, `rattle-base FFI`, and `rattle-opt FFI` in both `luajit` and `nvim --headless`.

### Headless Neovim (`NVIM v0.12.6`, LuaJIT `2.1.1795877850`, 25 interleaved rounds, median µs/call)

| Workload | Lines | `upstream-shipped` | `native-backport` | Speedup | `rattle-base` FFI | `rattle-opt` FFI |
|---|---:|---:|---:|---:|---:|---:|
| `kickstart_css_233` (`examples/kickstart.css`) | 233 | 70.05 µs | 7.30 µs | **9.6x** | 5.84 µs | 5.26 µs (1.11x) |
| `scaled_css_2330` (10x `kickstart.css`) | 2330 | 700.85 µs | 71.79 µs | **9.8x** | 60.71 µs | 54.08 µs (1.12x) |
| `long_line_quoted_1.7kB` (quoted `{` callbacks) | 1 | 431.52 µs | 9.43 µs | **45.8x** | 1.27 µs | 1.15 µs (1.10x) |
| `long_line_plain_1.6kB` (no `{` fast path) | 1 | 44.03 µs | 0.06 µs | **725.2x** | 0.96 µs | 0.25 µs (3.88x) |

### Standalone LuaJIT (`2.1.1795877850`, 25 interleaved rounds, median µs/call)

| Workload | Lines | `upstream-shipped` | `native-backport` | Speedup | `rattle-base` FFI | `rattle-opt` FFI |
|---|---:|---:|---:|---:|---:|---:|
| `kickstart_css_233` | 233 | 73.86 µs | 7.22 µs | **10.2x** | 5.99 µs | 5.42 µs (1.10x) |
| `scaled_css_2330` | 2330 | 706.08 µs | 71.15 µs | **9.9x** | 59.76 µs | 53.85 µs (1.11x) |
| `long_line_quoted_1.7kB` | 1 | 349.48 µs | 9.03 µs | **38.7x** | 1.25 µs | 1.15 µs (1.09x) |
| `long_line_plain_1.6kB` | 1 | 224.35 µs | 0.07 µs | **3331.6x** | 0.99 µs | 0.25 µs (3.91x) |

## 5. Backport Triage & Cost
- **Bucket A (backported to `lua/failwind/utils.lua`):** `{` pre-scan fast path (`string.find(line, "{", 1, true)`), byte-level state tracking (`string.byte`), contiguous slice collection + single `table.concat` (zero allocations on lines without quoted `{`).
- **Bucket B (Rattle-only):** machine-checked totality/bounds proofs and C ABI byte-buffer zero-copy kernels (`libfailwind_rattle.so`).
- **Maintenance cost:** ~40 net lines in `lua/failwind/utils.lua`, zero new dependencies, zero public API changes.

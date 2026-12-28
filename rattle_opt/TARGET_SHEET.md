# Target Sheet — `tjdevries/failwind.nvim`

## 1. Repository & Upstream Policy

- **Upstream URL:** `https://github.com/tjdevries/failwind.nvim`
- **Fork URL:** `https://github.com/offlineartisan/failwind.nvim`
- **Upstream HEAD at audit:** `4c474069222b678fb6a11b91928d992e6cf01ee7` (`master`)
- **PR Base Branch:** `master`
- **Root License:** MIT (`LICENSE`)
- **Target File Licenses:** MIT (`lua/failwind/eval.lua`, `lua/failwind/utils.lua`, `test/failwind_spec.lua`; `lua/failwind/deps.lua` carries an MIT header from Evgeni Chasnovski and is untouched).
- **Copyleft Boundary:** Permissive only (MIT). Standard `rattlecage` workflow applies; `rattle-opt` may be pushed publicly to `origin`.
- **AI Policy:** None stated (`CONTRIBUTING.md` absent, `.github/` absent, `README.md` has no AI restrictions or issue-first rule).
- **Formatting & Style:** `.stylua.toml` specifies `column_width = 120`, `line_endings = "Unix"`, `indent_type = "Spaces"`, `indent_width = 2`, `quote_style = "AutoPreferDouble"`, `call_parentheses = "None"`.
- **Work in Flight (Open PRs on `tjdevries/failwind.nvim`):** None (`0` open PRs).

## 2. Intended Execution Environments & Build Matrix

| Target / Preset | Hot-Path Backend | Runtime / Arch | Default FP Contraction | Stack Constraints | Verification Method |
|---|---|---|---|---|---|
| Neovim on Linux x86-64 (default) | LuaJIT 2.1 (`NVIM v0.12.6`) + tree-sitter CSS | x86-64 AMD Ryzen 9 7900X3D | N/A (exact integer/byte/string ops; simple IEEE-754 `floor(l*255+0.5)` for `hsl`) | Lua stack (O(1) depth) | Native (`nvim --headless` + `plenary.busted`, `luajit`) |
| Standalone LuaJIT x86-64 | LuaJIT 2.1.1795877850 | x86-64 Linux | N/A | Lua stack | Native (`luajit` + `ffi.load` parity & bench) |
| Rattle x86-64 FFI reference | `libfailwind_rattle.so` (`-O3`, whole-program) | x86-64 Linux, Bazel + Rattle | N/A (exact `u8`/`usize` byte ops) | Bounded non-recursive loops | Native (`bazel test` + LuaJIT `ffi.load`) |
| Neovim on macOS / ARM64 / Windows | LuaJIT 2.1 | ARM64 / x86-64 | N/A | Lua stack | Not tested (remote Mac unreachable) |

## 3. Configuration Options

| Option | Default | Effect on Output | Effect on Speed or Memory | Upstream Tests |
|---|---|---|---|---|
| `failwind.evaluate(filename)` | Reads CSS config via `utils.read_file` -> `utils.fix_stupid_treesitter_brace` | Escapes `{` inside `'...'` and `"..."` before tree-sitter CSS parsing | Runs on every line of `init.css` and every imported CSS file | `test/failwind_spec.lua` (16 passing, 1 pre-existing debug assert failure at line 310) |
| `css_functions.hsl(ctx, h, s, l)` | Evaluates CSS `hsl(...)` / `hsla(...)` color values | Converts HSL to `#RRGGBB` hex string | Currently returns 3 raw numbers `r, r, r` when `s == 0` (bug) | Regression test added (RED on upstream) |

## 4. Shipped-Build Impact Truth Table

- `lua/failwind/eval.lua` (`css_functions.hsl`): executed whenever any CSS rule uses `hsl(...)` or `hsla(...)` with zero saturation (grayscale, e.g., `hsl(0, 0%, 50%)`).
- `lua/failwind/utils.lua` (`M.fix_stupid_treesitter_brace`): executed on every startup by `failwind.evaluate` -> `utils.read_file`, and on every `@import` by `import.read`.

## 5. Exactness & Behavioral Contract

- **Regime A (Exact Byte / String Equivalence) for `fix_stupid_treesitter_brace`:** 0 byte differences on all single-line and multi-line inputs (`string` or `string[]`), including empty inputs, lines without `{`, lines with `{` outside quotes, `{` inside single quotes, `{` inside double quotes, mixed nested quotes (`"a'{'b"`, `'a"{"b'`), unclosed quotes, multiple `{` per line, and very long lines.
- **Two references:**
  1. **Previous implementation (compatibility oracle):** unmodified `lua/failwind/utils.lua` (`4c47406`) on `examples/kickstart.css` and synthetic edge-case/long-line fixtures.
  2. **Independent specification reference:** `failwind_base` / `failwind_opt` proved Rattle kernels (`rattle_opt/base/`, `rattle_opt/opt/`) implementing the mathematical 3-state FSM `escape-line-from` in AnTT (`0` axioms).

## 6. Stack & Allocation Budget

- Upstream `fix_stupid_treesitter_brace` executes O(L^2) character-by-character string concatenation (`newline = newline .. line:sub(idx, idx)`) and allocates up to 3 single-character substrings per byte on every line of the CSS file.
- Native backport skips lines without `{` in O(L) C-speed `string.find(line, "{", 1, true)` (zero allocations on ~90%+ of CSS lines) and uses O(L) byte scanning (`string.byte`) with contiguous slice collection (`table.concat`) on lines that contain `{` inside quotes.

## 7. Role of Rattle on Each Target

- **x86-64 Linux:** Proved Rattle kernels (`failwind_base`, `failwind_opt`, `failwind_bridge`, `libfailwind_rattle.so`) formally verify that the `{`-prescan fast path + contiguous slice-copy scanner is byte-for-byte identical to the character-by-character quote FSM (`0` axioms) and serve as a direct LuaJIT `ffi.load` parity oracle and native ceiling.
- **Shipped upstream PRs:** Pure idiomatic Lua in `lua/failwind/eval.lua` (bug fix PR) and `lua/failwind/utils.lua` (optimization PR), zero Rattle files or dependencies.

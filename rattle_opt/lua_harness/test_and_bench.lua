-- LuaJIT FFI parity + pinned benchmark harness for failwind.nvim
-- Compares:
--   1. upstream-shipped (unmodified lua/failwind/utils.lua fix_stupid_treesitter_brace)
--   2. native-backport  (O(L) '{'-prescan + chunked slice scanner in pure Lua)
--   3. rattle-base FFI  (libfailwind_rattle.so: failwind_rattle_escape_line_base)
--   4. rattle-opt FFI   (libfailwind_rattle.so: failwind_rattle_escape_line_opt)

local ffi = require("ffi")

ffi.cdef[[
typedef struct { long tv_sec; long tv_nsec; } timespec_t;
int clock_gettime(int clk_id, timespec_t *tp);

size_t failwind_rattle_escape_line_base(
    const uint8_t *src_ptr, size_t src_len,
    const uint8_t *repl_ptr, size_t repl_len,
    uint8_t *out_ptr, size_t out_len
);

size_t failwind_rattle_escape_line_opt(
    const uint8_t *src_ptr, size_t src_len,
    const uint8_t *repl_ptr, size_t repl_len,
    uint8_t *out_ptr, size_t out_len
);
]]

local ts = ffi.new("timespec_t")
local function now_ns()
  ffi.C.clock_gettime(1, ts)
  return tonumber(ts.tv_sec) * 1e9 + tonumber(ts.tv_nsec)
end

local so_path = arg[1] or "rattle_opt/build/libfailwind_rattle.so"
local mode = arg[2] or "all"
local lib = ffi.load(so_path)

-- Minimal vim.split shim under standalone luajit
if not _G.vim then
  _G.vim = {
    split = function(s, sep)
      local out = {}
      local n = 0
      local start = 1
      while true do
        local pos = s:find(sep, start, true)
        if not pos then
          n = n + 1
          out[n] = s:sub(start)
          break
        end
        n = n + 1
        out[n] = s:sub(start, pos - 1)
        start = pos + #sep
      end
      return out
    end,
  }
end

package.path = "lua/?.lua;lua/?/init.lua;" .. package.path
local upstream_utils = require("failwind.utils")

local OPENING_BRACE_PLACEHOLDER = "FAILWIND_UNICODE_OPENING_BRACE"
local BYTE_SQUOTE = 39
local BYTE_DQUOTE = 34
local BYTE_LBRACE = 123

local function escape_line_braces(line)
  if not line:find("{", 1, true) then
    return line
  end

  local len = #line
  local state = 0
  local chunk_start = 1
  local parts = nil
  local nparts = 0

  for idx = 1, len do
    local b = line:byte(idx)
    if state == 1 then
      if b == BYTE_SQUOTE then
        state = 0
      elseif b == BYTE_LBRACE then
        if not parts then
          parts = {}
        end
        if idx > chunk_start then
          nparts = nparts + 1
          parts[nparts] = line:sub(chunk_start, idx - 1)
        end
        nparts = nparts + 1
        parts[nparts] = OPENING_BRACE_PLACEHOLDER
        chunk_start = idx + 1
      end
    elseif state == 2 then
      if b == BYTE_DQUOTE then
        state = 0
      elseif b == BYTE_LBRACE then
        if not parts then
          parts = {}
        end
        if idx > chunk_start then
          nparts = nparts + 1
          parts[nparts] = line:sub(chunk_start, idx - 1)
        end
        nparts = nparts + 1
        parts[nparts] = OPENING_BRACE_PLACEHOLDER
        chunk_start = idx + 1
      end
    else
      if b == BYTE_SQUOTE then
        state = 1
      elseif b == BYTE_DQUOTE then
        state = 2
      end
    end
  end

  if not parts then
    return line
  end

  if chunk_start <= len then
    nparts = nparts + 1
    parts[nparts] = line:sub(chunk_start, len)
  end

  return table.concat(parts, "", 1, nparts)
end

local function candidate_fix(lines)
  if type(lines) == "string" then
    if not lines:find("{", 1, true) then
      return lines
    end
    lines = vim.split(lines, "\n")
  end

  for i = 1, #lines do
    local line = lines[i]
    if line:find("{", 1, true) then
      lines[i] = escape_line_braces(line)
    end
  end
  return table.concat(lines, "\n")
end

local repl_bytes = ffi.new("uint8_t[?]", #OPENING_BRACE_PLACEHOLDER)
ffi.copy(repl_bytes, OPENING_BRACE_PLACEHOLDER, #OPENING_BRACE_PLACEHOLDER)

local function rattle_escape_line(line, use_opt)
  local slen = #line
  local src = ffi.new("uint8_t[?]", slen > 0 and slen or 1)
  if slen > 0 then
    ffi.copy(src, line, slen)
  end
  local cap = slen * #OPENING_BRACE_PLACEHOLDER + 1
  local out = ffi.new("uint8_t[?]", cap)
  local n
  if use_opt then
    n = tonumber(lib.failwind_rattle_escape_line_opt(src, slen, repl_bytes, #OPENING_BRACE_PLACEHOLDER, out, cap))
  else
    n = tonumber(lib.failwind_rattle_escape_line_base(src, slen, repl_bytes, #OPENING_BRACE_PLACEHOLDER, out, cap))
  end
  return ffi.string(out, n)
end

local function rattle_escape_lines(lines_tbl, use_opt)
  local out = {}
  for i = 1, #lines_tbl do
    out[i] = rattle_escape_line(lines_tbl[i], use_opt)
  end
  return table.concat(out, "\n")
end

local function copy_lines(t)
  local c = {}
  for i = 1, #t do c[i] = t[i] end
  return c
end

local function read_lines(path)
  local f = assert(io.open(path, "r"))
  local text = f:read("*a")
  f:close()
  if text:sub(-1) == "\n" then
    text = text:sub(1, -2)
  end
  return vim.split(text, "\n")
end

local kickstart_lines = read_lines("examples/kickstart.css")

local parity_cases = {
  { name = "empty_line", lines = { "" } },
  { name = "plain_no_brace", lines = { "  color: #ff0000;", "  font-weight: bold;" } },
  { name = "brace_outside_quotes", lines = { "options {", "  :repo('oil') {}", "}" } },
  { name = "brace_in_single_quotes", lines = { "  lua_ls: lua('require(\"lspconfig\").lua_ls.setup {}');" } },
  { name = "brace_in_double_quotes", lines = { '  @winbar "%{v:lua.CustomOilBar()}";' } },
  { name = "mixed_nested_quotes", lines = { '"a\'{b}\'c" \'d"{e}"f\' {g}' } },
  { name = "consecutive_braces_in_quotes", lines = { "'{{{' \"{{{\" {{{" } },
  { name = "unclosed_single_quote", lines = { "x: 'open { brace" } },
  { name = "unclosed_double_quote", lines = { 'x: "open { brace' } },
  { name = "kickstart_css_233_lines", lines = kickstart_lines },
}

print("=== PARITY VERIFICATION ===")
for _, tc in ipairs(parity_cases) do
  local up = upstream_utils.fix_stupid_treesitter_brace(copy_lines(tc.lines))
  local cand = candidate_fix(copy_lines(tc.lines))
  local rb = rattle_escape_lines(tc.lines, false)
  local ro = rattle_escape_lines(tc.lines, true)

  assert(up == cand, string.format("FAIL [%s] up != cand", tc.name))
  assert(up == rb, string.format("FAIL [%s] up != rattle_base", tc.name))
  assert(rb == ro, string.format("FAIL [%s] rattle_base != rattle_opt", tc.name))

  -- Also test string-input form
  local joined = table.concat(tc.lines, "\n")
  assert(upstream_utils.fix_stupid_treesitter_brace(joined) == candidate_fix(joined), "FAIL string form: " .. tc.name)
  print(string.format("  PASS %-32s (lines=%3d, out_bytes=%d)", tc.name, #tc.lines, #up))
end

if mode == "parity" then
  os.exit(0)
end

local function median(t)
  table.sort(t)
  local n = #t
  if n % 2 == 1 then
    return t[(n + 1) / 2]
  end
  return 0.5 * (t[n / 2] + t[n / 2 + 1])
end

-- Build 10x scaled config (2,330 lines) and a long-line Lua callback workload
local scaled_lines = {}
for rep = 1, 10 do
  for i = 1, #kickstart_lines do
    scaled_lines[#scaled_lines + 1] = kickstart_lines[i]
  end
end

local long_line_quoted = '  callback: lua("' .. string.rep("local x = { a = 1, b = 2 }; ", 60) .. '");'
local long_line_plain = '  /* ' .. string.rep("abcdefghijklmnopqrstuvwxyz012345", 50) .. ' */'

local function bench_file(label, lines_src, iters, rounds)
  -- Pre-allocate FFI line buffers for rattle-base vs rattle-opt per-line benchmark
  local nlines = #lines_src
  local bufs = {}
  local max_len = 1
  for i = 1, nlines do
    local s = lines_src[i]
    local l = #s
    if l > max_len then max_len = l end
    local b = ffi.new("uint8_t[?]", l > 0 and l or 1)
    if l > 0 then ffi.copy(b, s, l) end
    bufs[i] = { ptr = b, len = l }
  end
  local out_cap = max_len * #OPENING_BRACE_PLACEHOLDER + 1
  local out_buf = ffi.new("uint8_t[?]", out_cap)

  local function run_rb()
    local total = 0
    for i = 1, nlines do
      local bi = bufs[i]
      total = total + tonumber(lib.failwind_rattle_escape_line_base(bi.ptr, bi.len, repl_bytes, #OPENING_BRACE_PLACEHOLDER, out_buf, out_cap))
    end
    return total
  end

  local function run_ro()
    local total = 0
    for i = 1, nlines do
      local bi = bufs[i]
      total = total + tonumber(lib.failwind_rattle_escape_line_opt(bi.ptr, bi.len, repl_bytes, #OPENING_BRACE_PLACEHOLDER, out_buf, out_cap))
    end
    return total
  end

  -- Warmup
  for _ = 1, 5 do
    upstream_utils.fix_stupid_treesitter_brace(copy_lines(lines_src))
    candidate_fix(copy_lines(lines_src))
    run_rb()
    run_ro()
  end

  local t_up, t_cand, t_rb, t_ro = {}, {}, {}, {}
  local sink = 0
  for r = 1, rounds do
    -- Prepare fresh input copies outside timer so mutation doesn't bias runs
    local up_copies, cand_copies = {}, {}
    for k = 1, iters do
      up_copies[k] = copy_lines(lines_src)
      cand_copies[k] = copy_lines(lines_src)
    end

    local t0 = now_ns()
    for k = 1, iters do sink = sink + #upstream_utils.fix_stupid_treesitter_brace(up_copies[k]) end
    t_up[r] = (now_ns() - t0) / (iters * 1000.0) -- us

    t0 = now_ns()
    for k = 1, iters do sink = sink + #candidate_fix(cand_copies[k]) end
    t_cand[r] = (now_ns() - t0) / (iters * 1000.0) -- us

    t0 = now_ns()
    for _ = 1, iters do sink = sink + run_rb() end
    t_rb[r] = (now_ns() - t0) / (iters * 1000.0) -- us

    t0 = now_ns()
    for _ = 1, iters do sink = sink + run_ro() end
    t_ro[r] = (now_ns() - t0) / (iters * 1000.0) -- us
  end

  local m_up = median(t_up)
  local m_cand = median(t_cand)
  local m_rb = median(t_rb)
  local m_ro = median(t_ro)
  print(string.format(
    "%-24s | lines=%4d | upstream=%8.2f us | backport=%6.2f us (%6.1fx) | rattle_base=%6.2f us | rattle_opt=%6.2f us (%4.2fx) | sink=%d",
    label, nlines, m_up, m_cand, m_up / m_cand, m_rb, m_ro, m_rb / m_ro, sink
  ))
end

print("\n=== PINNED CPU-0 BENCHMARK (25 interleaved rounds, us/call) ===")
bench_file("kickstart_css_233", kickstart_lines, 20, 25)
bench_file("scaled_css_2330", scaled_lines, 5, 25)
bench_file("long_line_quoted_1.7kB", { long_line_quoted }, 50, 25)
bench_file("long_line_plain_1.6kB", { long_line_plain }, 50, 25)

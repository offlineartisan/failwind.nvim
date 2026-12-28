#ifndef FAILWIND_RATTLE_H
#define FAILWIND_RATTLE_H

#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/*
 * Baseline byte-by-byte quote-aware `{` escaping FSM (`failwind_base`).
 * Preconditions:
 *   - repl_len >= 1
 *   - out_len >= src_len * repl_len
 *   - out does not alias src or repl
 * Returns bytes written to out.
 */
size_t failwind_rattle_escape_line_base(
    const uint8_t *src_ptr, size_t src_len,
    const uint8_t *repl_ptr, size_t repl_len,
    uint8_t *out_ptr, size_t out_len
);

/*
 * Optimized `{`-prescan fast path + contiguous chunked slice-copy FSM (`failwind_opt`).
 * Preconditions:
 *   - repl_len >= 1
 *   - out_len >= src_len * repl_len
 *   - out does not alias src or repl
 * Returns bytes written to out (byte-for-byte identical to failwind_rattle_escape_line_base).
 */
size_t failwind_rattle_escape_line_opt(
    const uint8_t *src_ptr, size_t src_len,
    const uint8_t *repl_ptr, size_t repl_len,
    uint8_t *out_ptr, size_t out_len
);

#ifdef __cplusplus
}
#endif

#endif /* FAILWIND_RATTLE_H */

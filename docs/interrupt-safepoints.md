# Safepoints in generated loops (lead-margaret-dal)

Julia delivers SIGINT (Ctrl-C, or a server `interrupt`) only at safepoints. An
allocation-free loop has none, so `(while t)`, `(loop (+ 1 1))` and `(do ...)` could not
be interrupted (see the interrupt investigation, E3).

**Decision: adopted.** `while`, `do`/`do*`, `dotimes`, `dolist` and `loop` (simple and
extended) emit `GC.safepoint()` at the top of each iteration (`_loop_body` in
`src/compiler.jl`). `Lia.LOOP_SAFEPOINTS[] = false` turns it off for code compiled
afterwards (used for the measurement below).

## Cost

Julia 1.13, 100M iterations, best of 3, `defun` compiled and warmed up:

| loop | plain | safepoint |
|---|---|---|
| `while`, LCG step | 382.8 ms | 372.5 ms |
| `dotimes`, LCG step | 383.2 ms | 375.7 ms |
| `do`, LCG step | 383.3 ms | 372.3 ms |
| `loop for ... do`, LCG step | 381.8 ms | 372.0 ms |
| simple `loop` | 383.1 ms | 371.2 ms |
| `dotimes` over an array, 100M float ops | 43.9 ms | 47.2 ms (+7%) |

Loops whose iteration is latency-bound (a dependency chain) show no cost (differences are
noise). The only visible cost is a very short, throughput-bound body, about 7%
(probably less vectorization). Loops that the compiler used to fold into a closed form
(for example a plain sum) are not affected: they still finish at once, and there is
nothing to interrupt.

## Test

`test/interrupt_test.jl` runs `bin/lia -e` with four loops that never allocate, sends
SIGINT and requires the process to end. Without the safepoints all four hang.

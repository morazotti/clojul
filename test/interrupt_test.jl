# Generated loops have a safepoint per iteration, so SIGINT interrupts them even when the
# body neither allocates nor yields (while/loop/do/dotimes/dolist).
using Test

const _LIA_BIN = abspath(joinpath(@__DIR__, "..", "bin", "lia"))

# Runs `lia -e EXPR`, sends SIGINT after `delay` s; true if the process ended within `limit` s.
function _interrupted(expr; delay=6, limit=30)
    p = run(pipeline(addenv(`$_LIA_BIN -e $expr`, "JULIA_NUM_THREADS" => "2"); stdout=devnull, stderr=devnull); wait=false)
    sleep(delay)
    process_running(p) && kill(p, Base.SIGINT)
    t0 = time()
    while process_running(p) && time() - t0 < limit
        sleep(0.1)
    end
    ok = !process_running(p)
    ok || kill(p, Base.SIGKILL)
    ok
end

@testset "interrupt: SIGINT stops allocation-free loops" begin
    Sys.islinux() || return
    for prog in ("(while t)", "(loop (+ 1 1))", "(do ((i 0 (+ i 1))) (nil))",
                 "(let ((x 1)) (dotimes (i 10000000000000) (setf x (mod (+ (* x 5) 1) 1000003))) x)")
        @test _interrupted(prog)
    end
end

# Line editing of the REPL on a terminal (Lia.repl_tty), driven by a real pty.
# Needs python3; without it the tests are skipped.
using Test

const _TTY_DRIVER = joinpath(@__DIR__, "pty_driver.py")
const _TTY_BIN = abspath(joinpath(@__DIR__, "..", "bin", "lia"))
const _PYTHON = Sys.which("python3")

# keys
const _UP, _LEFT, _RIGHT = "\e[A", "\e[D", "\e[C"
const _HOME, _END = "\e[H", "\e[F"
const _CA, _CE, _CK, _CU, _CW, _CD = "\x01", "\x05", "\x0b", "\x15", "\x17", "\x04"

# returns (terminal output without escape sequences, exit code, saved history)
function _tty_run(keys; history="")
    home = mktempdir()
    isempty(history) || write(joinpath(home, ".lia_history"), history)
    raw = read(`$_PYTHON -I $_TTY_DRIVER $home $_TTY_BIN $(join_json(keys))`, String)
    m = match(r"<<EXIT (\w+)>>", raw)
    code = m === nothing || m.captures[1] == "None" ? nothing : parse(Int, m.captures[1])
    clean = replace(raw, r"\e\[[0-9;?]*[A-Za-z]" => "")
    hf = joinpath(home, ".lia_history")
    (clean, code, isfile(hf) ? read(hf, String) : "")
end

_json_str(k) = "\"" * join((c < ' ' || c == '"' || c == '\\' ? "\\u" * string(UInt16(c), base=16, pad=4) : string(c) for c in k)) * "\""
join_json(keys) = "[" * join(_json_str.(keys), ",") * "]"

# results printed by the REPL: lines that are not prompts
_results(out) = [strip(l) for l in split(replace(out, "\r" => ""), "\n")
                 if !isempty(strip(l)) && !occursin("λia> ", l) && !occursin("<<EXIT", l)]

@testset "REPL on a TTY (REPL.LineEdit)" begin
    if _PYTHON === nothing
        @info "python3 ausente: testes de TTY ignorados"
    else
        @testset "evaluates and exits with Ctrl-D (code 0)" begin
            out, code, _ = _tty_run(["(+ 1 2)\r", _CD])
            @test occursin("λia> ", out)
            @test "3" in _results(out)
            @test code == 0
        end

        @testset "left arrow + insertion edits the line" begin
            out, code, _ = _tty_run(["(+ 1 2)", _LEFT, _LEFT, "0", "\r", _CD])
            @test "3" in _results(out)               # the edited line is (+ 1 02)
            @test code == 0
        end

        @testset "Ctrl-A / Ctrl-E" begin
            out, _, _ = _tty_run(["1 2)", _CA, "(+ ", _CE, "\r", _CD])
            @test "3" in _results(out)
        end

        @testset "Home / End" begin
            out, _, _ = _tty_run(["1 2)", _HOME, "(+ ", _END, "\r", _CD])
            @test "3" in _results(out)
        end

        @testset "Ctrl-K, Ctrl-U and Ctrl-W" begin
            out, _, _ = _tty_run(["(+ 1 2) lixo", _CW, "\r", _CD])
            @test "3" in _results(out)               # Ctrl-W deletes words
            out, _, _ = _tty_run(["(+ 1 2) lixo", _LEFT, _LEFT, _LEFT, _LEFT, _LEFT, _CK, "\r", _CD])
            @test "3" in _results(out)               # Ctrl-K deletes to the end
            out, _, _ = _tty_run(["(+ 9 9)", _CU, "(+ 1 2)\r", _CD])
            @test "3" in _results(out)               # Ctrl-U deletes to the start
            @test !("18" in _results(out))
        end

        @testset "up arrow recalls the previous input" begin
            out, _, _ = _tty_run(["(+ 20 22)\r", _UP, "\r", _CD])
            @test Base.count(==("42"), _results(out)) == 2
        end

        @testset "history from previous sessions is navigable" begin
            out, _, _ = _tty_run([_UP, "\r", _CD]; history="(+ 40 2)")
            @test "42" in _results(out)
        end

        @testset "history is saved on exit" begin
            _, _, hist = _tty_run(["(+ 5 5)\r", _CD])
            @test occursin("(+ 5 5)", hist)
        end

        @testset "incomplete input continues and then evaluates" begin
            out, code, _ = _tty_run(["(+ 1\r", "2)\r", _CD])
            @test "3" in _results(out)
            @test code == 0
        end

        @testset "errors do not end the REPL" begin
            out, code, _ = _tty_run(["(foo-indefinido)\r", "(+ 1 2)\r", _CD])
            @test "3" in _results(out)
            @test code == 0
        end

        @testset "Ctrl-C discards the line and carries on" begin
            out, code, _ = _tty_run(["(+ 9 9", "\x03", "(+ 1 2)\r", _CD])
            @test "3" in _results(out)
            @test code == 0
        end

        @testset "Ctrl-C during an eval returns to the prompt" begin
            for slow in ("(sleep 100)", "(dotimes (i 100000000) (make-array 100))",
                         "(while t)", "(loop (+ 1 1))", "(do ((i 0 (+ i 1))) (nil))")
                out, code, _ = _tty_run([slow * "\r", "\x03", "(+ 40 2)\r", _CD])
                @test "42" in _results(out)
                @test code == 0
            end
        end

        @testset "Tab completes \\alpha to α" begin
            out, code, _ = _tty_run(["(let ((\\alpha\t 2)) (* \\alpha\t 3))\r", _CD])
            @test "6" in _results(out)
            @test code == 0
            out, _, _ = _tty_run(["(let ((\\beta\t 5)) (+ \\beta\t 1))\r", _CD])
            @test "6" in _results(out)
        end
    end
end

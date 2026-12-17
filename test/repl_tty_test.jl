# Edição de linha do REPL em terminal (Clojul.repl_tty), dirigida por um pty real.
# Precisa de python3; sem ele os testes são ignorados.
using Test

const _TTY_DRIVER = joinpath(@__DIR__, "pty_driver.py")
const _TTY_BIN = abspath(joinpath(@__DIR__, "..", "bin", "clojul"))
const _PYTHON = Sys.which("python3")

# teclas
const _UP, _LEFT, _RIGHT = "\e[A", "\e[D", "\e[C"
const _HOME, _END = "\e[H", "\e[F"
const _CA, _CE, _CK, _CU, _CW, _CD = "\x01", "\x05", "\x0b", "\x15", "\x17", "\x04"

# devolve (saída do terminal sem sequências de escape, código de saída, histórico gravado)
function _tty_run(keys; history="")
    home = mktempdir()
    isempty(history) || write(joinpath(home, ".clojul_history"), history)
    raw = read(`$_PYTHON -I $_TTY_DRIVER $home $_TTY_BIN $(join_json(keys))`, String)
    m = match(r"<<EXIT (\w+)>>", raw)
    code = m === nothing || m.captures[1] == "None" ? nothing : parse(Int, m.captures[1])
    clean = replace(raw, r"\e\[[0-9;?]*[A-Za-z]" => "")
    hf = joinpath(home, ".clojul_history")
    (clean, code, isfile(hf) ? read(hf, String) : "")
end

_json_str(k) = "\"" * join((c < ' ' || c == '"' || c == '\\' ? "\\u" * string(UInt16(c), base=16, pad=4) : string(c) for c in k)) * "\""
join_json(keys) = "[" * join(_json_str.(keys), ",") * "]"

# resultados impressos pelo REPL: linhas que não são prompt
_results(out) = [strip(l) for l in split(replace(out, "\r" => ""), "\n")
                 if !isempty(strip(l)) && !occursin("clojul> ", l) && !occursin("<<EXIT", l)]

@testset "REPL em TTY (REPL.LineEdit)" begin
    if _PYTHON === nothing
        @info "python3 ausente: testes de TTY ignorados"
    else
        @testset "avalia e sai com Ctrl-D (código 0)" begin
            out, code, _ = _tty_run(["(+ 1 2)\r", _CD])
            @test occursin("clojul> ", out)
            @test "3" in _results(out)
            @test code == 0
        end

        @testset "seta esquerda + inserção edita a linha" begin
            out, code, _ = _tty_run(["(+ 1 2)", _LEFT, _LEFT, "0", "\r", _CD])
            @test "3" in _results(out)               # a linha editada é (+ 1 02)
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

        @testset "Ctrl-K, Ctrl-U e Ctrl-W" begin
            out, _, _ = _tty_run(["(+ 1 2) lixo", _CW, "\r", _CD])
            @test "3" in _results(out)               # Ctrl-W apaga palavras
            out, _, _ = _tty_run(["(+ 1 2) lixo", _LEFT, _LEFT, _LEFT, _LEFT, _LEFT, _CK, "\r", _CD])
            @test "3" in _results(out)               # Ctrl-K apaga até o fim
            out, _, _ = _tty_run(["(+ 9 9)", _CU, "(+ 1 2)\r", _CD])
            @test "3" in _results(out)               # Ctrl-U apaga até o início
            @test !("18" in _results(out))
        end

        @testset "seta para cima recupera a entrada anterior" begin
            out, _, _ = _tty_run(["(+ 20 22)\r", _UP, "\r", _CD])
            @test Base.count(==("42"), _results(out)) == 2
        end

        @testset "histórico de sessões anteriores é navegável" begin
            out, _, _ = _tty_run([_UP, "\r", _CD]; history="(+ 40 2)")
            @test "42" in _results(out)
        end

        @testset "histórico é gravado ao sair" begin
            _, _, hist = _tty_run(["(+ 5 5)\r", _CD])
            @test occursin("(+ 5 5)", hist)
        end

        @testset "entrada incompleta continua e depois avalia" begin
            out, code, _ = _tty_run(["(+ 1\r", "2)\r", _CD])
            @test "3" in _results(out)
            @test code == 0
        end

        @testset "erros não encerram o REPL" begin
            out, code, _ = _tty_run(["(foo-indefinido)\r", "(+ 1 2)\r", _CD])
            @test "3" in _results(out)
            @test code == 0
        end

        @testset "Ctrl-C descarta a linha e segue" begin
            out, code, _ = _tty_run(["(+ 9 9", "\x03", "(+ 1 2)\r", _CD])
            @test "3" in _results(out)
            @test code == 0
        end

        @testset "Tab completa \\alpha em α" begin
            out, code, _ = _tty_run(["(let ((\\alpha\t 2)) (* \\alpha\t 3))\r", _CD])
            @test "6" in _results(out)
            @test code == 0
            out, _, _ = _tty_run(["(let ((\\beta\t 5)) (+ \\beta\t 1))\r", _CD])
            @test "6" in _results(out)
        end
    end
end

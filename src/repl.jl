# REPL e linha de comando.
#
# - repl(in, out)    laço ler-avaliar-imprimir; entrada incompleta continua lendo
# - run_file(path)   executa um arquivo .cljl (ou .cljc/.clj) no namespace corrente
# - main(args)       ponto de entrada de `clojul` (bin/clojul)
#
# O REPL mantém *1, *2, *3 (últimos resultados) e *e (última exceção) como
# vars do namespace corrente. Erros nunca encerram o laço.

"""
    input_complete(text) -> Bool

`false` se `text` termina no meio de uma forma (parênteses, string ou mapa
abertos), ou seja, o REPL deve continuar lendo; erros de leitura reais contam
como completos (serão reportados na avaliação).
"""
function input_complete(text::AbstractString)
    try
        read_all(text)
        true
    catch e
        e isa ReaderError && (startswith(e.msg, "EOF dentro de") || startswith(e.msg, "EOF depois de")) ? false : true
    end
end

function _set_var!(ns::Namespace, name::AbstractString, v)
    Core.eval(ns.mod, Expr(:global, Expr(:(=), Symbol(name), QuoteNode(v))))
    push!(ns.env.globals, Sym(name))
    v
end

function _init_repl_vars!(ns::Namespace)
    for n in ("*1", "*2", "*3", "*e")
        Sym(n) in ns.env.globals || _set_var!(ns, n, nothing)
    end
end

function _push_result!(ns::Namespace, v)
    _init_repl_vars!(ns)
    old1 = Core.eval(ns.mod, Symbol("*1"))
    old2 = Core.eval(ns.mod, Symbol("*2"))
    _set_var!(ns, "*3", old2)
    _set_var!(ns, "*2", old1)
    _set_var!(ns, "*1", v)
end

function _report_error(io::IO, e, where_::AbstractString="")
    msg = e isa ReaderError ?
          string("Erro de leitura: ", e.msg, " (linha ", e.line, ", coluna ", e.col, ")") :
          e isa AnalyzerError ? string("Erro de compilação: ", e.msg) :
          string("Erro: ", sprint(showerror, e))
    Base.println(io, isempty(where_) ? msg : string(where_, ": ", msg))
end

"Avalia o texto (uma ou mais formas) no REPL: imprime cada resultado, guarda *1/*e."
function _repl_eval(text::AbstractString, out::IO, err::IO)
    local forms
    try
        forms = read_all(text)
    catch e
        _report_error(err, e)
        ns = current_ns(); _init_repl_vars!(ns); _set_var!(ns, "*e", e)
        return
    end
    for f in forms
        try
            v = eval_form(f, current_ns())
            _push_result!(current_ns(), v)   # (ns ...) pode ter trocado o ns
            Base.println(out, Base.invokelatest(print_str, v))
        catch e
            e isa InterruptException && rethrow()
            _report_error(err, e)
            ns = current_ns(); _init_repl_vars!(ns); _set_var!(ns, "*e", e)
        end
    end
end

const REPL_PRINT_LENGTH = 100
const HISTORY_FILE = joinpath(homedir(), ".clojul_history")
const HISTORY_SEP = "\n\x01\n"

_load_history() = isfile(HISTORY_FILE) ? filter(!isempty, split(read(HISTORY_FILE, String), HISTORY_SEP)) : String[]

function _save_history(hist)
    try
        write(HISTORY_FILE, join(Base.last(hist, 500), HISTORY_SEP))
    catch e
        e isa InterruptException && rethrow()
        @warn "não foi possível gravar o histórico" HISTORY_FILE exception=e
    end
end

"""
    repl(input=stdin, out=stdout; err=out, prompt=true, history=false)

Laço do REPL. Lê linhas; se a forma está incompleta, continua lendo (prompt
de continuação). `:quit`, `(exit)` ou EOF encerram. Erros são impressos em
`err` e o laço segue. Com `history`, as entradas vão para ~/.clojul_history.
"""
function repl(input::IO=stdin, out::IO=stdout; err::IO=out, prompt::Bool=true, history::Bool=false)
    hist = history ? _load_history() : String[]
    # REPL: *print-length* padrão 100 (scripts e -e seguem nil); restaurado ao sair
    old_default = DEFAULT_PRINT_LENGTH[]
    DEFAULT_PRINT_LENGTH[] = REPL_PRINT_LENGTH
    for ns in values(NAMESPACES)
        _modvar(ns.mod, Symbol("*print-length*")) === nothing &&
            _set_var!(ns, "*print-length*", REPL_PRINT_LENGTH)
    end
    try
        _repl_loop(input, out, err, prompt, history, hist)
    finally
        DEFAULT_PRINT_LENGTH[] = old_default
    end
end

function _repl_loop(input, out, err, prompt, history, hist)
    _init_repl_vars!(current_ns())
    buf = ""
    while true
        if prompt
            nsname = print_str(current_ns().name)
            print(out, isempty(buf) ? string(nsname, "=> ") : string(" "^max(0, length(nsname) - 1), "#_=> "))
            flush(out)
        end
        if eof(input)
            isempty(buf) || _repl_eval(buf, out, err)   # termina no meio de uma forma
            prompt && Base.println(out)
            break
        end
        line = readline(input)
        buf = isempty(buf) ? line : string(buf, "\n", line)
        if isempty(strip(buf))
            buf = ""
            continue
        end
        strip(buf) in (":quit", ":q", "(exit)", "(quit)") && break
        input_complete(buf) || continue
        push!(hist, buf)
        _repl_eval(buf, out, err)
        buf = ""
    end
    history && _save_history(hist)
    nothing
end

"""
    repl_tty(; history=true)

REPL interativo com edição de linha embutida (REPL.LineEdit do stdlib): setas,
Home/End, Ctrl-A/E/K/U/W, histórico com cima/baixo e Ctrl-R. Enter com a forma
incompleta insere uma nova linha no editor. Ctrl-D (linha vazia) sai; Ctrl-C
descarta a linha. Só deve ser usado quando stdin e stdout são terminais.
"""
function repl_tty(; history::Bool=true)
    term = REPL.Terminals.TTYTerminal(get(ENV, "TERM", "dumb"), stdin, stdout, stderr)
    hp = REPL.REPLHistoryProvider(Dict{Symbol,Any}())
    entries = history ? _load_history() : String[]
    prompt = REPL.LineEdit.Prompt(
        () -> string(print_str(current_ns().name), "=> ");
        prompt_prefix="\e[32m", prompt_suffix="\e[0m",
        on_enter=s -> input_complete(REPL.LineEdit.input_string(s)))
    prompt.hist = hp
    hp.mode_mapping[:clojul] = prompt
    prompt.keymap_dict = REPL.LineEdit.keymap(Dict{Any,Any}[
        REPL.LineEdit.history_keymap, REPL.LineEdit.default_keymap, REPL.LineEdit.escape_defaults])
    _remember!(e) = push!(hp.history, REPL.HistEntry(:clojul, REPL.now(REPL.UTC), e, 0))
    foreach(_remember!, entries)
    REPL.history_reset_state(hp)
    interface = REPL.LineEdit.ModalInterface([prompt])
    s = REPL.LineEdit.init_state(term, interface)
    _init_repl_vars!(current_ns())
    while true
        local buf, ok
        try
            buf, ok, _ = REPL.LineEdit.prompt!(term, interface, s)
        catch e
            e isa InterruptException || rethrow()
            Base.println(stdout, "^C")
            continue
        end
        ok || (Base.println(stdout); break)
        text = String(take!(buf))
        isempty(strip(text)) && continue
        strip(text) in (":quit", ":q", "(exit)", "(quit)") && break
        push!(entries, text)
        _remember!(text)
        REPL.history_reset_state(hp)
        _repl_eval(text, stdout, stdout)
    end
    history && _save_history(entries)
    nothing
end

"REPL do `clojul` sem argumentos: com edição de linha em terminal, simples em pipe."
function _interactive_repl()
    if stdin isa Base.TTY && stdout isa Base.TTY
        try
            return repl_tty()
        catch e
            e isa InterruptException && rethrow()
            Base.println(stderr, "clojul: edição de linha indisponível (", sprint(showerror, e), "); usando REPL simples")
        end
    end
    repl(stdin, stdout; history=true)
end

"""
    run_file(path; err=stderr) -> Bool

Executa o arquivo forma a forma no namespace corrente. Em erro, imprime
`arquivo:linha:coluna` (leitura) ou `arquivo:linha` (início da forma) em `err`
e devolve `false`.
"""
function run_file(path::AbstractString; err::IO=stderr)
    isfile(path) || (Base.println(err, "clojul: arquivo não encontrado: ", path); return false)
    r = PosReader(IOBuffer(read(path, String)))
    while true
        while (c = _peek(r)) !== nothing && (isspace(c) || c == ',')
            _next!(r)
        end
        line = r.line
        try
            f = read_form(r; eof_error=false, eof_value=EOF_MARK)
            f === EOF_MARK && return true
            eval_form(f, current_ns())
        catch e
            _report_error(err, e, e isa ReaderError ? string(path, ":", e.line, ":", e.col) :
                                                      string(path, ":", line))
            return false
        end
    end
end

const USAGE = """
uso: clojul [opções] [arquivo.cljl [args...]]
  (sem argumentos)   inicia o REPL
  arquivo.cljl       executa o arquivo
  -e EXPR            avalia EXPR e imprime o resultado
  -i arquivo.cljl    executa o arquivo e entra no REPL
  -h, --help         esta ajuda
"""

"Ponto de entrada de `clojul`; devolve o código de saída."
function main(args::AbstractVector{<:AbstractString}=ARGS)
    if isempty(args)
        _interactive_repl()
        return 0
    end
    a = args[1]
    if a in ("-h", "--help")
        print(USAGE)
        return 0
    elseif a == "-e"
        length(args) >= 2 || (Base.println(stderr, "clojul: -e precisa de uma expressão"); return 2)
        try
            for f in read_all(args[2])
                Base.println(Base.invokelatest(print_str, eval_form(f, current_ns())))
            end
        catch e
            _report_error(stderr, e)
            return 1
        end
        return 0
    elseif a == "-i"
        length(args) >= 2 || (Base.println(stderr, "clojul: -i precisa de um arquivo"); return 2)
        is_legacy_source(args[2]) && Base.println(stderr, "clojul: aviso: extensão .clj é legada; prefira .cljl")
        ok = run_file(args[2])
        _interactive_repl()
        return ok ? 0 : 1
    elseif startswith(a, "-")
        Base.println(stderr, "clojul: opção desconhecida: ", a); print(stderr, USAGE)
        return 2
    end
    is_legacy_source(a) && Base.println(stderr, "clojul: aviso: extensão .clj é legada; prefira .cljl")
    _set_var!(current_ns(), "*command-line-args*", list(args[2:end]...))
    return run_file(a) ? 0 : 1
end

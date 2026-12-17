# REPL e linha de comando.
#
# - repl(in, out)    laço ler-avaliar-imprimir; entrada incompleta continua lendo
# - repl_tty()       REPL com edição de linha e Tab (\alpha<TAB> -> α)
# - main(args)       ponto de entrada de `lia` (bin/lia)
#
# O REPL mantém *1, *2, *3 (últimos resultados) e *e (último erro) como globais
# do módulo do ambiente. Erros nunca encerram o laço.

using REPL

"Ambiente global do REPL e da linha de comando (um módulo `user`)."
const USER_ENV = Ref{CEnv}()
user_env() = isassigned(USER_ENV) ? USER_ENV[] : (USER_ENV[] = new_env(Module(:user)))

"Descarta o ambiente global; o próximo uso cria outro."
reset_env!() = (USER_ENV[] = new_env(Module(:user)))

"""
    input_complete(text) -> Bool

`false` se `text` termina no meio de uma forma (parênteses, string ou comentário
de bloco abertos), ou seja, o REPL deve continuar lendo; erros de leitura reais
contam como completos (serão reportados na avaliação).
"""
function input_complete(text::AbstractString)
    try
        read_all(text)
        true
    catch e
        e isa ReaderError && (startswith(e.msg, "EOF dentro de") || startswith(e.msg, "EOF depois de")) ? false : true
    end
end

_set_var!(env::CEnv, name::Symbol, v) = Core.eval(env.mod, Expr(:global, Expr(:(=), name, QuoteNode(v))))

const _REPL_VARS = (Symbol("*1"), Symbol("*2"), Symbol("*3"), Symbol("*e"))

function _init_repl_vars!(env::CEnv)
    for n in _REPL_VARS
        Base.invokelatest(isdefined, env.mod, n) || _set_var!(env, n, nothing)
    end
end

function _push_result!(env::CEnv, v)
    _init_repl_vars!(env)
    old1 = Base.invokelatest(getglobal, env.mod, _REPL_VARS[1])
    old2 = Base.invokelatest(getglobal, env.mod, _REPL_VARS[2])
    _set_var!(env, _REPL_VARS[3], old2); _set_var!(env, _REPL_VARS[2], old1); _set_var!(env, _REPL_VARS[1], v)
end

function _record_error!(env::CEnv, e)
    _init_repl_vars!(env)
    _set_var!(env, _REPL_VARS[4], e)
end

"Avalia o texto (uma ou mais formas) no REPL: imprime cada resultado, guarda *1/*e."
function _repl_eval(text::AbstractString, out::IO, err::IO, env::CEnv)
    r = PosReader(IOBuffer(text))
    while true
        try
            f = read_form(r; eof_error=false, eof_value=EOF_MARK)
            f === EOF_MARK && return
            v = eval_form(f, env)
            _push_result!(env, v)
            println(out, Base.invokelatest(print_str, v))
        catch e
            e isa InterruptException && rethrow()
            println(err, error_message(e))
            _record_error!(env, e)
            e isa ReaderError && return   # o leitor não se recupera no meio da forma
        end
    end
end

# função, não const: homedir() em tempo de pré-compilação ficaria gravado no pacote
history_file() = joinpath(homedir(), ".lia_history")
const HISTORY_SEP = "\n\x01\n"

_load_history() = isfile(history_file()) ? filter(!isempty, split(read(history_file(), String), HISTORY_SEP)) : String[]

function _save_history(hist)
    try
        write(history_file(), join(Base.last(hist, 500), HISTORY_SEP))
    catch e
        e isa InterruptException && rethrow()
        @warn "não foi possível gravar o histórico" HISTORY_FILE=history_file() exception=e
    end
end

const QUIT_INPUTS = (":quit", ":q", "(exit)", "(quit)")

"""
    repl(input=stdin, out=stdout; err=out, prompt=true, history=false, env=user_env())

Laço do REPL. Lê linhas; se a forma está incompleta, continua lendo (prompt de
continuação). `:quit`, `(exit)` ou EOF encerram. Erros são impressos em `err` e
o laço segue. Com `history`, as entradas vão para ~/.lia_history.
"""
function repl(input::IO=stdin, out::IO=stdout; err::IO=out, prompt::Bool=true,
              history::Bool=false, env::CEnv=user_env())
    hist = history ? _load_history() : String[]
    _init_repl_vars!(env)
    buf = ""
    while true
        if prompt
            print(out, isempty(buf) ? "λia> " : "   ...> ")
            flush(out)
        end
        if eof(input)
            isempty(buf) || _repl_eval(buf, out, err, env)   # termina no meio de uma forma
            prompt && println(out)
            break
        end
        line = readline(input)
        buf = isempty(buf) ? line : string(buf, "\n", line)
        if isempty(strip(buf))
            buf = ""
            continue
        end
        strip(buf) in QUIT_INPUTS && break
        input_complete(buf) || continue
        push!(hist, buf)
        _repl_eval(buf, out, err, env)
        buf = ""
    end
    history && _save_history(hist)
    nothing
end

# ---- Tab: \alpha<TAB> -> α --------------------------------------------------

"""
    latex_completions(before) -> (candidatos, parcial)

Completa o token `\\...` que termina em `before` (o texto antes do cursor) com
`REPL.REPLCompletions.latex_symbols` (`\\alpha` -> `α`) e `emoji_symbols`
(`\\:smile:`). Sem token com barra invertida, devolve `([], "")`. Com nome
exato, um candidato (o símbolo); com prefixo, os nomes que o completam.
"""
function latex_completions(before::AbstractString)
    m = match(r"\\[^\s()\[\]{}\"'`,;\\]*$", before)
    m === nothing && return String[], ""
    tok = String(m.match)
    haskey(REPL.REPLCompletions.latex_symbols, tok) && return [REPL.REPLCompletions.latex_symbols[tok]], tok
    haskey(REPL.REPLCompletions.emoji_symbols, tok) && return [REPL.REPLCompletions.emoji_symbols[tok]], tok
    cands = String[]
    for tbl in (REPL.REPLCompletions.latex_symbols, REPL.REPLCompletions.emoji_symbols)
        for k in keys(tbl)
            startswith(k, tok) && push!(cands, k)
        end
    end
    sort!(cands), tok
end

"Provedor de completion do REPL: só símbolos LaTeX/emoji (`\\alpha<TAB>`)."
struct LiaCompletions <: REPL.LineEdit.CompletionProvider end

function REPL.LineEdit.complete_line(::LiaCompletions, s::REPL.LineEdit.PromptState; hint::Bool=false)
    full = REPL.LineEdit.input_string(s)
    before = String(codeunits(full)[1:position(s)])
    cands, tok = latex_completions(before)
    cands, tok, !isempty(cands)
end
REPL.LineEdit.complete_line(c::LiaCompletions, s::REPL.LineEdit.PromptState, ::Module; hint::Bool=false) =
    REPL.LineEdit.complete_line(c, s; hint)

"""
    repl_tty(; history=true, env=user_env())

REPL interativo com edição de linha (REPL.LineEdit do stdlib): setas, Home/End,
Ctrl-A/E/K/U/W, histórico com cima/baixo e Ctrl-R, e Tab completando `\\alpha`
em `α`. Enter com a forma incompleta insere uma nova linha. Ctrl-D (linha vazia)
sai; Ctrl-C descarta a linha. Só deve ser usado quando stdin e stdout são terminais.
"""
function repl_tty(; history::Bool=true, env::CEnv=user_env())
    term = REPL.Terminals.TTYTerminal(get(ENV, "TERM", "dumb"), stdin, stdout, stderr)
    hp = REPL.REPLHistoryProvider(Dict{Symbol,Any}())
    entries = history ? _load_history() : String[]
    prompt = REPL.LineEdit.Prompt("λia> ";
        prompt_prefix="\e[32m", prompt_suffix="\e[0m",
        complete=LiaCompletions(),
        on_enter=s -> input_complete(REPL.LineEdit.input_string(s)))
    prompt.hist = hp
    hp.mode_mapping[:lia] = prompt
    prompt.keymap_dict = REPL.LineEdit.keymap(Dict{Any,Any}[
        REPL.LineEdit.history_keymap, REPL.LineEdit.default_keymap, REPL.LineEdit.escape_defaults])
    _remember!(e) = push!(hp.history, REPL.HistEntry(:lia, REPL.now(REPL.UTC), e, 0))
    foreach(_remember!, entries)
    REPL.history_reset_state(hp)
    interface = REPL.LineEdit.ModalInterface([prompt])
    s = REPL.LineEdit.init_state(term, interface)
    _init_repl_vars!(env)
    while true
        local buf, ok
        try
            buf, ok, _ = REPL.LineEdit.prompt!(term, interface, s)
        catch e
            e isa InterruptException || rethrow()
            println(stdout, "^C")
            continue
        end
        ok || (println(stdout); break)
        text = String(take!(buf))
        isempty(strip(text)) && continue
        strip(text) in QUIT_INPUTS && break
        push!(entries, text)
        _remember!(text)
        REPL.history_reset_state(hp)
        _repl_eval(text, stdout, stdout, env)
    end
    history && _save_history(entries)
    nothing
end

"REPL de `lia` sem argumentos: com edição de linha em terminal, simples em pipe."
function _interactive_repl()
    if stdin isa Base.TTY && stdout isa Base.TTY
        try
            return repl_tty()
        catch e
            e isa InterruptException && rethrow()
            println(stderr, "lia: edição de linha indisponível (", sprint(showerror, e), "); usando REPL simples")
        end
    end
    repl(stdin, stdout; history=true)
end

const USAGE = """
uso: lia [opções] [arquivo.lisp [args...]]
  (sem argumentos)   inicia o REPL (Tab completa \\alpha em α)
  arquivo.lisp       executa o arquivo
  -e EXPR            avalia EXPR e imprime o resultado
  -i arquivo.lisp    executa o arquivo e entra no REPL
  compile arq.lisp [-o saida.jl]
                     gera módulos .jl (um por .lisp; (load ...) vira include)
  -h, --help         esta ajuda
"""

"Ponto de entrada de `lia`; devolve o código de saída."
function main(args::AbstractVector{<:AbstractString}=ARGS)
    isempty(args) && (_interactive_repl(); return 0)
    a = args[1]
    a == "compile" && return compile_main(args[2:end])
    env = user_env()
    if a in ("-h", "--help")
        print(USAGE)
        return 0
    elseif a == "-e"
        length(args) >= 2 || (println(stderr, "lia: -e precisa de uma expressão"); return 2)
        try
            r = PosReader(IOBuffer(args[2]))
            while (f = read_form(r; eof_error=false, eof_value=EOF_MARK)) !== EOF_MARK
                println(Base.invokelatest(print_str, eval_form(f, env)))
            end
        catch e
            e isa InterruptException && rethrow()
            println(stderr, error_message(e))
            return 1
        end
        return 0
    elseif a == "-i"
        length(args) >= 2 || (println(stderr, "lia: -i precisa de um arquivo"); return 2)
        ok = load_file(args[2], env)
        _interactive_repl()
        return ok ? 0 : 1
    elseif startswith(a, "-")
        println(stderr, "lia: opção desconhecida: ", a); print(stderr, USAGE)
        return 2
    end
    _set_var!(env, Symbol("*command-line-args*"), String.(args[2:end]))
    return load_file(a, env) ? 0 : 1
end

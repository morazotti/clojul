# Loader: carrega arquivos-fonte uma forma de topo por vez.
#
# Cada forma é lida, macroexpandida/compilada e avaliada antes de a seguinte ser
# compilada: um `defmacro`/`defun` só existe para a forma seguinte depois de
# avaliado (World Age; ver `eval_form`).
#
# Extensão do código-fonte: `.lisp`.

const SOURCE_EXTS = (".lisp",)

"""
    find_source(base; dirs=["."]) -> Union{String,Nothing}

Procura `base` (caminho relativo, com ou sem a extensão `.lisp`) em `dirs`.
"""
function find_source(base::AbstractString; dirs=["."])
    for d in dirs
        p = joinpath(d, base)
        isfile(p) && splitext(p)[2] in SOURCE_EXTS && return p
        for ext in SOURCE_EXTS
            isfile(p * ext) && return p * ext
        end
    end
    nothing
end

"Descreve um erro de leitura, compilação ou execução para o usuário."
function error_message(e)
    e isa ReaderError ? string("Erro de leitura: ", e.msg, " (linha ", e.line, ", coluna ", e.col, ")") :
    e isa CompileError ? string("Erro de compilação: ", e.msg) :
    string("Erro: ", sprint(showerror, e))
end

"""
    load_string(src, env=new_env()) -> valor

Lê e avalia `src` forma a forma em `env`; devolve o valor da última forma. A
leitura é incremental: um erro de leitura depois de uma forma boa não desfaz
a avaliação dela.
"""
function load_string(src::AbstractString, env::CEnv=new_env())
    r = PosReader(IOBuffer(src))
    v = nothing
    while true
        f = read_form(r; eof_error=false, eof_value=EOF_MARK)
        f === EOF_MARK && return v
        v = eval_form(f, env)
    end
end

# Arquivos em carga (mais interno por último), como caminhos reais: base do
# `(load ...)` relativo e detecção de ciclo.
const LOADING = String[]

"Erro em um arquivo: onde (`arq:linha[:coluna]`) e a exceção original."
struct FileError <: Exception
    where_::String
    inner::Any
end

# Executa `path` forma a forma em `env`; erros saem como `FileError`.
function _run_file(path::AbstractString, env::CEnv)
    real = realpath(path)
    push!(LOADING, real)
    try
        r = PosReader(IOBuffer(read(path, String)))
        while true
            line = r.line
            try
                _skip_ws!(r)   # a linha da forma é a do primeiro token, não a de um comentário
                line = r.line
                f = read_form(r; eof_error=false, eof_value=EOF_MARK)
                f === EOF_MARK && return nothing
                eval_form(f, env)
            catch e
                e isa InterruptException && rethrow()
                throw(FileError(e isa ReaderError ? string(path, ":", e.line, ":", e.col) : string(path, ":", line), e))
            end
        end
    finally
        pop!(LOADING)
    end
end

"""
    load_file(path, env=new_env(); err=stderr) -> Bool

Executa o arquivo forma a forma em `env`. Em erro, imprime `arquivo:linha:coluna`
(leitura) ou `arquivo:linha` (início da forma) em `err`, para e devolve `false`.
"""
function load_file(path::AbstractString, env::CEnv=new_env(); err::IO=stderr)
    isfile(path) || (println(err, "lia: arquivo não encontrado: ", path); return false)
    try
        _run_file(path, env)
        true
    catch e
        e isa FileError || rethrow()
        println(err, e.where_, ": ", error_message(e.inner))
        false
    end
end

# `(load "arq")`: avalia outro .lisp em `env`; o caminho é relativo ao arquivo
# em carga (ou ao diretório de trabalho, sem arquivo corrente).
function include_lisp(env::CEnv, name)
    name isa AbstractString || throw(CompileError("load: esperava um caminho (string), veio $(print_str(name))"))
    dir = isempty(LOADING) ? pwd() : dirname(LOADING[end])
    path = find_source(name; dirs=[dir])
    path === nothing && throw(CompileError("load: arquivo não encontrado: $name (procurado em $dir)"))
    real = realpath(path)
    if real in LOADING
        chain = join([basename(p) for p in LOADING[findfirst(==(real), LOADING):end]], " -> ")
        throw(CompileError("load: ciclo de inclusão: $chain -> $(basename(real))"))
    end
    try
        _run_file(path, env)
    catch e
        e isa FileError && throw(CompileError(string(e.where_, ": ", error_message(e.inner))))
        rethrow()
    end
    true
end

@special "load" a e (_arity("load", a, 1); Expr(:call, _R(@__MODULE__, :include_lisp), e, compile_form(a[1], e)))

# `(compile-form 'f)`: devolve o Expr Julia que `f` geraria em `env`, sem avaliá-lo.
# Um `'f` literal vai embrulhado em `Ref`: o lowering do Julia transformaria o
# Expr(:list) de um QuoteNode em vetor ao passá-lo como argumento de chamada.
_compile_form_value(env::CEnv, form) = compile_form(form isa Ref ? form[] : form, env)

@special "compile-form" a e begin
    _arity("compile-form", a, 1)
    arg = a[1]
    q = arg isa Expr && arg.head === :quote ? arg.args[1] :
        _islist(arg) && _head(arg) === :quote && length(arg.args) == 2 ? arg.args[2] : missing
    if q !== missing
        Expr(:call, _R(@__MODULE__, :_compile_form_value), e, Ref{Any}(q))
    else
        Expr(:call, _R(@__MODULE__, :_compile_form_value), e, compile_form(arg, e))
    end
end

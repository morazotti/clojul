# AOT: `lia compile SRC [-o OUT.jl]` gera um módulo .jl por arquivo .lisp.
#
# Cada forma de topo é compilada em ordem e avaliada também num env de trabalho
# (as formas seguintes dependem de defmacro/defun; World Age). A saída contém só
# os Expr já emitidos: sem reader nem compilador em tempo de execução, e o core
# entra por `import_core!`. `(load "arq")` de topo vira `include` do .jl de `arq`,
# compilado antes (ordem de dependência); um `(load ...)` fora do topo continua
# sendo resolvido em tempo de execução (`include_lisp`).
#
# Invalidação: o cabeçalho de cada .jl guarda o hash dos .lisp de que depende; se
# nada mudou, nada é lido nem compilado. Senão o grafo é recompilado (o env de
# trabalho precisa das macros) e só se regrava o .jl cujo texto mudou.

"Resultado de `compile_lisp`: o .jl de entrada e quais .jl foram gravados ou mantidos."
struct AotResult
    out::String
    written::Vector{String}
    unchanged::Vector{String}
end

mutable struct AotCtx
    env::CEnv
    root::String                 # diretório do .lisp de entrada
    outdir::String               # diretório do .jl de entrada
    stack::Vector{String}        # .lisp em compilação (ciclo)
    done::Dict{String,String}    # .lisp -> .jl, já compilados
    deps::Dict{String,Vector{String}}  # .lisp -> .lisp de que depende (transitivo, com ele mesmo)
    res::AotResult
    inline::Bool                 # sem .jl: o corpo das dependências é copiado em vez de incluído
    bodies::Dict{String,Vector{String}}  # .lisp -> formas emitidas (só no modo inline)
end

_fingerprint(path) = (s = read(path); string(hash(s), ":", length(s)))

# Código que reconstrói, em tempo de execução, o dado `v` de um literal citado
# (as formas `Expr(:list, ...)` não sobrevivem a show/include). Como no
# interpretador, onde o Julia entrega um literal citado `Expr(:list, ...)` como
# `Vector{Any}`, a lista vira `Any[...]`.
function _reify(v)
    _islist(v) && return Expr(:ref, :Any, map(_reify, v.args)...)
    v isa Expr && return Expr(:call, _R(Core, :Expr), QuoteNode(v.head), map(_reify, v.args)...)
    v isa QuoteNode && return Expr(:call, _R(Core, :QuoteNode), _reify(v.value))
    v isa Symbol && return QuoteNode(v)
    v isa AbstractVector && return Expr(:vect, map(_reify, v)...)
    v
end

# Troca, no Expr emitido, o que `show` não reproduz: literais citados com forma
# dentro, o CEnv e o Module do env de trabalho (viram o do módulo carregado).
function _portable(x, mod::Module)
    x === mod && return :(@__MODULE__)
    x isa CEnv && return Expr(:call, _R(@__MODULE__, :CEnv), :(@__MODULE__), Expr(:call, :(Dict{Symbol,Any})),
                              Expr(:call, :(Set{Symbol})), Expr(:call, :(Set{Symbol})),
                              Expr(:call, :(Dict{Symbol,Any})), Expr(:call, :(Dict{Symbol,Int})))
    if x isa QuoteNode
        v = x.value
        return v isa Union{Expr,QuoteNode,AbstractVector} ? _reify(v) : x
    end
    x isa Expr || return x
    Expr(x.head, map(a -> _portable(a, mod), x.args)...)
end

_is_load(f) =_islist(f) && length(f.args) == 2 && f.args[1] === :load && f.args[2] isa AbstractString

# Onde vai o .jl de `real` (um .lisp): espelha o caminho relativo à entrada.
function _out_path(ctx::AotCtx, real::String)
    rel = relpath(real, ctx.root)
    startswith(rel, "..") && throw(CompileError("compile: $real está fora de $(ctx.root); só se compila o que fica sob o diretório do arquivo de entrada"))
    joinpath(ctx.outdir, splitext(rel)[1] * ".jl")
end

function _compile_file!(ctx::AotCtx, path::String, out::String)
    real = realpath(path)
    haskey(ctx.done, real) && return ctx.done[real]
    if real in ctx.stack
        chain = join([basename(p) for p in ctx.stack[findfirst(==(real), ctx.stack):end]], " -> ")
        throw(CompileError("load: ciclo de inclusão: $chain -> $(basename(real))"))
    end
    push!(ctx.stack, real)
    srcs = String[real]
    body = String[]
    try
        r = PosReader(IOBuffer(read(path, String)))
        while true
            line = r.line
            try
                _skip_ws!(r)
                line = r.line
                f = read_form(r; eof_error=false, eof_value=EOF_MARK)
                f === EOF_MARK && break
                if _is_load(f)
                    dir = dirname(real)
                    dep = find_source(f.args[2]; dirs=[dir])
                    dep === nothing && throw(CompileError("load: arquivo não encontrado: $(f.args[2]) (procurado em $dir)"))
                    depout = _compile_file!(ctx, dep, _out_path(ctx, realpath(dep)))
                    append!(srcs, ctx.deps[realpath(dep)])
                    if ctx.inline
                        append!(body, ctx.bodies[realpath(dep)])
                    else
                        rel = relpath(depout, dirname(out))
                        push!(body, string(Expr(:call, _R(Base, :include), :(@__MODULE__),
                                                Expr(:call, :joinpath, :(@__DIR__), rel))))
                    end
                else
                    ex = compile_form(f, ctx.env)
                    Base.invokelatest(Core.eval, ctx.env.mod, ex)
                    push!(body, string(Base.remove_linenums!(_portable(ex, ctx.env.mod))))
                end
            catch e
                e isa InterruptException && rethrow()
                e isa FileError && rethrow()
                throw(FileError(e isa ReaderError ? string(path, ":", e.line, ":", e.col) : string(path, ":", line), e))
            end
        end
    finally
        pop!(ctx.stack)
    end
    srcs = unique(srcs)
    ctx.deps[real] = srcs
    if ctx.inline
        ctx.bodies[real] = body
        ctx.done[real] = out
        return out
    end
    outs = unique([ctx.done[s] for s in srcs if haskey(ctx.done, s) && s != real])
    io = IOBuffer()
    println(io, "# Gerado por `lia compile`; não edite.")
    for s in srcs
        println(io, "# lia-src ", _fingerprint(s), " ", s)
    end
    for o in outs
        println(io, "# lia-out ", o)
    end
    println(io, "import Lia")
    println(io, "Lia.import_core!(@__MODULE__)")
    for b in body
        println(io, b)
    end
    text = String(take!(io))
    mkpath(dirname(out))
    if isfile(out) && read(out, String) == text
        push!(ctx.res.unchanged, out)
    else
        write(out, text)
        push!(ctx.res.written, out)
    end
    ctx.done[real] = out
    out
end

# O .jl de entrada está em dia? (cabeçalho: hash dos .lisp e existência dos .jl de que depende)
function _up_to_date(out::AbstractString)
    isfile(out) || return false
    nsrc = 0
    for l in eachline(out)
        startswith(l, "# ") || break
        if startswith(l, "# lia-src ")
            m = match(r"^# lia-src (\S+) (.*)$", l)
            (m === nothing || !isfile(m[2]) || _fingerprint(m[2]) != m[1]) && return false
            nsrc += 1
        elseif startswith(l, "# lia-out ")
            isfile(l[11:end]) || return false
        end
    end
    nsrc > 0
end

"""
    compile_lisp(src; out=<src com .jl>) -> AotResult

Compila `src` e os arquivos que ele carrega por `(load ...)` para módulos .jl
(um por .lisp; `out` para o de entrada, os demais espelham o caminho relativo
a `src` sob o diretório de `out`). Em dia, não faz nada.
"""
function compile_lisp(src::AbstractString; out::AbstractString=splitext(src)[1] * ".jl")
    isfile(src) || throw(CompileError("compile: arquivo não encontrado: $src"))
    out = abspath(out)
    res = AotResult(out, String[], String[])
    if _up_to_date(out)
        push!(res.unchanged, out)
        return res
    end
    real = realpath(src)
    ctx = AotCtx(new_env(), dirname(real), dirname(out), String[], Dict{String,String}(),
                 Dict{String,Vector{String}}(), res, false, Dict{String,Vector{String}}())
    _compile_file!(ctx, String(src), out)
    res
end

"""
    compile_inline(src) -> (exprs, srcs)

Como `compile_lisp`, mas sem gravar .jl (com `mod`, o ambiente de trabalho é
esse módulo, que fica com as definições já avaliadas): devolve as formas emitidas de `src`
(com as dos arquivos que ele carrega por `(load ...)` copiadas no lugar) e os
.lisp de que dependem, na ordem de execução.
"""
function compile_inline(src::AbstractString, mod::Union{Module,Nothing}=nothing)
    isfile(src) || throw(CompileError("compile: arquivo não encontrado: $src"))
    real = realpath(src)
    res = AotResult("", String[], String[])
    ctx = AotCtx(mod === nothing ? new_env() : new_env(mod), dirname(real), dirname(real), String[], Dict{String,String}(),
                 Dict{String,Vector{String}}(), res, true, Dict{String,Vector{String}}())
    _compile_file!(ctx, String(src), real)
    exprs = Any[]
    for b in ctx.bodies[real]
        p = Meta.parseall(b)
        append!(exprs, a for a in p.args if !(a isa LineNumberNode))
    end
    exprs, ctx.deps[real]
end

"`lia compile SRC [-o OUT.jl]`; devolve o código de saída."
function compile_main(args::AbstractVector{<:AbstractString})
    src = nothing
    out = nothing
    i = 1
    while i <= length(args)
        a = args[i]
        if a == "-o"
            i == length(args) && (println(stderr, "lia: -o precisa de um arquivo"); return 2)
            out = args[i += 1]
        elseif startswith(a, "-") || src !== nothing
            println(stderr, "lia compile: argumento inesperado: ", a); return 2
        else
            src = a
        end
        i += 1
    end
    src === nothing && (println(stderr, "uso: lia compile ARQUIVO.lisp [-o SAIDA.jl]"); return 2)
    try
        res = out === nothing ? compile_lisp(src) : compile_lisp(src; out)
        for f in res.written
            println("compilado ", f)
        end
        isempty(res.written) && println("em dia ", res.out)
        return 0
    catch e
        e isa InterruptException && rethrow()
        if e isa FileError
            println(stderr, e.where_, ": ", error_message(e.inner))
        else
            println(stderr, error_message(e))
        end
        return 1
    end
end

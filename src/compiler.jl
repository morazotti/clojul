# compiler: forma lida (reader) -> Expr do Julia, direto, sem AST intermediário.
#
# Lisp-1, escopo léxico (o do Julia). Variáveis do usuário mantêm o nome no Expr
# (kebab -> snake, sem sufixo #N); só as temporárias do compilador usam gensym,
# com nome legível. Macros não são higiênicas (como em CL).
#
# Formas: quote quasiquote if progn when unless and or not cond let let* lambda
# defun defstruct defmacro defvar defparameter setf setq dotimes dolist apply -> ->>
# make-hash-table gethash (:k mapa [default]). Fora da v1: escopo dinâmico,
# restarts, values.

struct CompileError <: Exception
    msg::String
end
Base.showerror(io::IO, e::CompileError) = print(io, "CompileError: ", e.msg)

"Símbolo sem definição no módulo de avaliação (ou em `Mod:nome`)."
struct UndefinedSymbolError <: Exception
    name::Symbol
    scope::Union{Module,Nothing}
end
function Base.showerror(io::IO, e::UndefinedSymbolError)
    print(io, "UndefinedSymbolError: símbolo indefinido: ", e.name)
    e.scope === nothing || print(io, " (em ", e.scope, ")")
end

# nil e false são falsos; todo o resto é verdadeiro.
truthy(x) = x !== nothing && x !== false
# nil é a lista vazia em dolist e ,@
_seq(x) = x === nothing ? () : x

"""
Ambiente de compilação: módulo onde as definições são avaliadas, macros
definidas (`defmacro`), globais declarados (`defvar`/`defparameter`) e os
nomes léxicos visíveis.
"""
struct CEnv
    mod::Module
    macros::Dict{Symbol,Any}
    globals::Set{Symbol}
    locals::Set{Symbol}
    ftypes::Dict{Symbol,Any}   # (declaim (ftype ...)): nome -> (tipos dos params, retorno)
    opts::Dict{Symbol,Int}     # (declaim (optimize ...)): qualidade -> valor
end
function new_env(mod::Module=Module())
    import_core!(mod)
    CEnv(mod, Dict{Symbol,Any}(), Set{Symbol}(), Set{Symbol}(), Dict{Symbol,Any}(), Dict{Symbol,Int}())
end
_bind(env::CEnv, names) = CEnv(env.mod, env.macros, env.globals, union(env.locals, names), env.ftypes, env.opts)

# ---- utilitários ------------------------------------------------------------

const _R = GlobalRef
_truthy_ref = _R(@__MODULE__, :truthy)

_islist(x) = x isa Expr && x.head === :list
_head(x) = _islist(x) && !isempty(x.args) ? x.args[1] : nothing
_gensym(name) = gensym(name)

# Operadores do CL com nome diferente no Julia.
const OP_ALIASES = Dict{Symbol,Symbol}(:(=) => :(==), Symbol("/=") => :(!=),
    :eq => :(===), :eql => :(===), :equal => :(==), :expt => :^)

const BOOL_FNS = Set{Symbol}([:<, :>, :<=, :>=, :(==), :(!=), :(===), :(!==), :isa, :!,
    :isempty, :isnothing, :in, :isequal, :isdefined, :haskey])

_is_bool_expr(x::Bool) = true
_is_bool_expr(x::Expr) =
    (x.head === :call && (x.args[1] in BOOL_FNS || x.args[1] == _truthy_ref)) ||
    (x.head in (:&&, :||) && all(_is_bool_expr, x.args))
_is_bool_expr(x) = false

# expr em posição de teste: Bool direto quando já é Bool, senão truthy(expr).
_test(x) = _is_bool_expr(x) ? x : Expr(:call, _truthy_ref, x)

_block(xs::Vector) = Expr(:block, xs...)

function _mentions(form, names)
    form isa Symbol && return form in names
    form isa Expr && return any(a -> _mentions(a, names), form.args)
    form isa AbstractVector && return any(a -> _mentions(a, names), form)
    form isa AbstractDict && return any(p -> _mentions(p.first, names) || _mentions(p.second, names), form)
    false
end

# ---- símbolos ---------------------------------------------------------------

# a.b.c (ponto no meio) vira acesso qualificado a.b.c; `.+` e `..` ficam como estão.
function _sym(s::Symbol)
    s === :t && return true
    str = String(s)
    if length(str) > 1 && !startswith(str, ".") && !endswith(str, ".") &&
       !startswith(str, "@") && occursin('.', str) && !occursin("..", str)
        parts = split(str, '.')
        all(p -> !isempty(p) && !isdigit(first(p)), parts) || return kebab_to_snake(s)
        ex = kebab_to_snake(Symbol(parts[1]))
        for p in parts[2:end]
            ex = Expr(:., ex, QuoteNode(kebab_to_snake(Symbol(p))))
        end
        return ex
    end
    kebab_to_snake(s)
end

# ---- núcleo -----------------------------------------------------------------

"""
    compile_form(form, env) -> Expr

Compila uma forma lida para um Expr do Julia. `defmacro` e as macros
usadas durante a compilação rodam em `env.mod`.
"""
compile_form(x::Symbol, env::CEnv) = _sym(x)
compile_form(x::QuoteNode, env::CEnv) = x
compile_form(x::Union{Number,AbstractString,AbstractChar,Bool,Nothing}, env::CEnv) = x
compile_form(x::AbstractVector, env::CEnv) = Expr(:vect, (compile_form(e, env) for e in x)...)
function compile_form(x::AbstractMatrix, env::CEnv)
    rows = [Expr(:row, (compile_form(x[i, j], env) for j in axes(x, 2))...) for i in axes(x, 1)]
    Expr(:vcat, rows...)
end
function compile_form(x::AbstractArray, env::CEnv)
    # N-dimensional: constrói com reshape do vetor em ordem de coluna
    Expr(:call, _R(Base, :reshape), Expr(:vect, (compile_form(e, env) for e in vec(x))...), size(x))
end
function compile_form(x::AbstractDict, env::CEnv)
    isempty(x) && return Expr(:call, _R(Base, :Dict))
    Expr(:call, _R(Base, :Dict),
         (Expr(:call, :(=>), compile_form(k, env), compile_form(v, env)) for (k, v) in x)...)
end
compile_form(x, env::CEnv) = x  # valores já avaliados (ex.: vindos de macros)

function compile_form(x::Expr, env::CEnv)
    h = x.head
    h === :list && return _compile_list(x, env)
    h === :quote && return QuoteNode(x.args[1])
    h === :quasiquote && return _qq(x.args[1], 1, env)
    h === :unquote && throw(CompileError("unquote fora de quasiquote"))
    h === :unquote_splice && throw(CompileError(",@ fora de quasiquote"))
    if h === :.
        a = x.args[1]
        b = x.args[2]
        return Expr(:., compile_form(a, env), b isa QuoteNode ? QuoteNode(kebab_to_snake(b.value)) : compile_form(b, env))
    end
    Expr(h, (compile_form(a, env) for a in x.args)...)
end

function _compile_list(x::Expr, env::CEnv)
    isempty(x.args) && return nothing
    f, args = x.args[1], x.args[2:end]
    if f isa Symbol
        kebab_to_snake(f) in env.locals || begin
            haskey(env.macros, f) && return compile_form(_expand(f, args, env), env)
            sf = get(SPECIAL, f, nothing)
            sf === nothing || return sf(args, env)
            startswith(String(f), "@") && return _macrocall(f, args, env)
        end
    elseif f isa QuoteNode
        return _keyword_get(f, args, env)
    elseif f === :(::)
        length(args) == 2 && return Expr(:(::), compile_form(args[1], env), julia_type(args[2]))
        return Expr(:(::), (compile_form(a, env) for a in args)...)
    end
    fc = compile_form(f, env)
    fc isa Symbol && (fc = get(OP_ALIASES, fc, fc))
    _call(fc, args, env, f)
end

# Funções do core que leem as próprias keywords como argumentos posicionais
# (reduce, make-array...): ali `:k` continua sendo um valor. `sort` já aceita
# kwargs do Julia (`stable-sort` também).
const _CORE_KEYWORD_FNS = (:sort, :stable_sort)

# Funções genéricas (defgeneric/defmethod) por módulo: os argumentos delas são
# posicionais (`(g :a 1)` com um especializador `(eql :a)`), então não viram kwargs.
const _GENERICS = Set{Tuple{Module,Symbol}}()

# Chamada `(f a b :k v ...)`: os pares `:k v` no fim viram `f(a, b; k=v)`.
# O sufixo começa na primeira keyword e só vale se todo o resto são pares
# keyword/valor; senão as keywords seguem como valores posicionais (`(f x :a)`).
# Para passar uma keyword como valor de um kwarg, ela fica na posição do valor
# (`(sort v :by :a)`); como argumento posicional, `'a` ou uma keyword sem par.
function _call(fc, args, env::CEnv, f)
    i = findfirst(a -> a isa QuoteNode, args)
    if i !== nothing && iseven(length(args) - i + 1) &&
       all(j -> args[j] isa QuoteNode, i:2:length(args)) && !_core_keyword_fn(f, env)
        kws = [Expr(:kw, kebab_to_snake(args[j].value), compile_form(args[j+1], env))
               for j in i:2:length(args)]
        return Expr(:call, fc, Expr(:parameters, kws...),
                    (compile_form(a, env) for a in args[1:i-1])...)
    end
    Expr(:call, fc, (compile_form(a, env) for a in args)...)
end

_core_keyword_fn(f, env) = f isa Symbol && !(kebab_to_snake(f) in env.locals) &&
    ((env.mod, kebab_to_snake(f)) in _GENERICS ||
     !(kebab_to_snake(f) in _CORE_KEYWORD_FNS) && kebab_to_snake(f) in Prelude.core_names())

function _expand(name::Symbol, args, env::CEnv)
    try
        Base.invokelatest(env.macros[name], args...)
    catch e
        e isa MethodError && e.f === env.macros[name] &&
            throw(CompileError("número de argumentos errado para a macro $name"))
        rethrow()
    end
end

"""Expande a macro de topo de `form` até não ser mais uma chamada de macro."""
function macroexpand_form(form, env::CEnv)
    while _islist(form) && _head(form) isa Symbol && haskey(env.macros, _head(form)) &&
          !(kebab_to_snake(_head(form)) in env.locals)
        form = _expand(_head(form), form.args[2:end], env)
    end
    form
end

_macrocall(f, args, env) =
    Expr(:macrocall, f, LineNumberNode(0, :lia), (compile_form(a, env) for a in args)...)

function _keyword_get(k::QuoteNode, args, env)
    1 <= length(args) <= 2 || throw(CompileError("(:$(k.value) mapa [default]): 1 ou 2 argumentos"))
    d = length(args) == 2 ? compile_form(args[2], env) : nothing
    Expr(:call, _R(Base, :get), compile_form(args[1], env), k, d)
end

# ---- corpo, parâmetros ------------------------------------------------------

_body(forms, env) = isempty(forms) ? nothing : Expr(:block, (compile_form(f, env) for f in forms)...)

# Parâmetro de lambda-list -> (Expr do parâmetro, nome introduzido)
function _param(p, env, decls=Dict{Symbol,Any}())
    if p isa Symbol
        T = get(decls, kebab_to_snake(p), nothing)
        return T === nothing ? _sym(p) : Expr(:(::), kebab_to_snake(p), T), kebab_to_snake(p)
    elseif _islist(p) && _head(p) === :(::)
        n = p.args[2]
        n isa Symbol || throw(CompileError("parâmetro inválido: $(print_str(p))"))
        return Expr(:(::), kebab_to_snake(n), julia_type(p.args[3])), kebab_to_snake(n)
    end
    throw(CompileError("parâmetro inválido: $(print_str(p))"))
end

# (a b &optional (c 1) &rest r &key (k 2)) -> (lista de params Julia, nomes)
function _lambda_list(ll, env, decls=Dict{Symbol,Any}())
    _islist(ll) || throw(CompileError("lista de parâmetros esperada, veio $(print_str(ll))"))
    params, kws, names = Any[], Any[], Symbol[]
    mode = :req
    for p in ll.args
        if p === Symbol("&optional"); mode = :opt; continue
        elseif p === Symbol("&rest"); mode = :rest; continue
        elseif p === Symbol("&key"); mode = :key; continue
        end
        if mode === :req
            e, n = _param(p, env, decls)
            push!(params, e); push!(names, n)
        elseif mode === :rest
            e, n = _param(p, env)
            push!(params, Expr(:..., e)); push!(names, n)
        else
            sym, init = p isa Symbol ? (p, nothing) :
                (_islist(p) && length(p.args) in (1, 2)) ? (p.args[1], length(p.args) == 2 ? p.args[2] : nothing) :
                throw(CompileError("parâmetro $(mode) inválido: $(print_str(p))"))
            e, n = _param(sym, env, decls)
            push!(names, n)
            kw = Expr(:kw, e, compile_form(init, env))
            push!(mode === :opt ? params : kws, kw)
        end
    end
    length(unique(names)) == length(names) ||
        throw(CompileError("parâmetro repetido em $(print_str(ll))"))
    nrest = count(p -> p === Symbol("&rest"), ll.args)
    nrest <= 1 || throw(CompileError("&rest repetido em $(print_str(ll))"))
    if nrest == 1
        i = findfirst(p -> p === Symbol("&rest"), ll.args)
        i == length(ll.args) - 1 ||
            throw(CompileError("&rest deve ser seguido de exatamente um parâmetro, o último: $(print_str(ll))"))
    end
    isempty(kws) || pushfirst!(params, Expr(:parameters, kws...))
    params, names
end

function _lambda(ll, body, env)
    decls, body = parse_declarations(body)
    params, names = _lambda_list(ll, env, decls)
    Expr(:function, Expr(:tuple, params...), _body_or_nil(body, _bind(env, names)))
end
_body_or_nil(forms, env) = isempty(forms) ? Expr(:block, nothing) : _body(forms, env)

# ---- formas especiais -------------------------------------------------------

const SPECIAL = Dict{Symbol,Function}()
macro special(name, args, env, body)
    :(SPECIAL[Symbol($name)] = ($(esc(args)), $(esc(env))) -> $(esc(body)))
end

function _arity(name, args, lo, hi=lo)
    lo <= length(args) <= hi ||
        throw(CompileError("($name ...): esperava $(lo == hi ? lo : "$lo a $hi") argumentos, veio $(length(args))"))
end

@special "quote" a e (_arity("quote", a, 1); QuoteNode(a[1]))
@special "quasiquote" a e (_arity("quasiquote", a, 1); _qq(a[1], 1, e))

@special "if" a e begin
    _arity("if", a, 2, 3)
    Expr(:if, _test(compile_form(a[1], e)), compile_form(a[2], e),
         length(a) == 3 ? compile_form(a[3], e) : nothing)
end
@special "progn" a e Expr(:block, nothing, (compile_form(x, e) for x in a)...)
@special "when" a e (_arity("when", a, 1, typemax(Int));
    Expr(:if, _test(compile_form(a[1], e)), _body_or_nil(a[2:end], e), nothing))
@special "unless" a e (_arity("unless", a, 1, typemax(Int));
    Expr(:if, _test(compile_form(a[1], e)), nothing, _body_or_nil(a[2:end], e)))
@special "not" a e (_arity("not", a, 1); Expr(:call, :!, _test(compile_form(a[1], e))))

function _and(xs, env)
    isempty(xs) && return true
    c = compile_form(xs[1], env)
    length(xs) == 1 && return c
    rest = _and(xs[2:end], env)
    _is_bool_expr(c) && return Expr(:if, c, rest, c)
    t = _gensym("and_val")
    Expr(:let, Expr(:block, Expr(:(=), t, c)), Expr(:block, Expr(:if, _test(t), rest, t)))
end
function _or(xs, env)
    isempty(xs) && return nothing
    c = compile_form(xs[1], env)
    length(xs) == 1 && return c
    rest = _or(xs[2:end], env)
    _is_bool_expr(c) && return Expr(:if, c, c, rest)
    t = _gensym("or_val")
    Expr(:let, Expr(:block, Expr(:(=), t, c)), Expr(:block, Expr(:if, _test(t), t, rest)))
end
@special "and" a e _and(a, e)
@special "or" a e _or(a, e)

function _cond(clauses, env)
    isempty(clauses) && return nothing
    cl = clauses[1]
    _islist(cl) && !isempty(cl.args) || throw(CompileError("cláusula de cond inválida: $(print_str(cl))"))
    test, body = cl.args[1], cl.args[2:end]
    (test === :t || test === true) && return _body_or_nil(body, env)
    c = compile_form(test, env)
    rest = _cond(clauses[2:end], env)
    if isempty(body)  # (cond (x) ...) devolve o valor do teste
        t = _gensym("cond_val")
        return Expr(:let, Expr(:block, Expr(:(=), t, c)),
                    Expr(:block, Expr(:if, _test(t), t, rest)))
    end
    Expr(:if, _test(c), _body_or_nil(body, env), rest)
end
@special "cond" a e _cond(a, e)

# nome com a declaração de tipo, se houver: x ou x::T
_typed(n, decls) = haskey(decls, n) ? Expr(:(::), n, decls[n]) : n

# bindings de let: x | (x) | (x init)
function _let_bindings(bs, who)
    _islist(bs) || throw(CompileError("($who ...): lista de bindings esperada"))
    map(bs.args) do b
        b isa Symbol && return (b, nothing)
        _islist(b) && length(b.args) in (1, 2) && b.args[1] isa Symbol ||
            throw(CompileError("($who ...): binding inválido $(print_str(b))"))
        (b.args[1], length(b.args) == 2 ? b.args[2] : nothing)
    end
end

@special "let*" a e begin
    _arity("let*", a, 1, typemax(Int))
    bs = _let_bindings(a[1], "let*")
    decls, body = parse_declarations(a[2:end])
    env = e
    assigns = Any[]
    for (n, init) in bs
        push!(assigns, Expr(:(=), _typed(kebab_to_snake(n), decls), compile_form(init, env)))
        env = _bind(env, [kebab_to_snake(n)])
    end
    Expr(:let, Expr(:block, assigns...), _body_or_nil(body, env))
end

# let é paralelo (como em CL): se um init menciona um nome ligado antes no mesmo
# let, os valores passam por temporárias.
@special "let" a e begin
    _arity("let", a, 1, typemax(Int))
    bs = _let_bindings(a[1], "let")
    decls, body = parse_declarations(a[2:end])
    names = [kebab_to_snake(n) for (n, _) in bs]
    inits = [compile_form(i, e) for (_, i) in bs]
    benv = _bind(e, names)
    body = _body_or_nil(body, benv)
    clash = any(i -> _mentions(bs[i][2], Set(first.(bs[1:i-1]))), 2:length(bs))
    if clash
        tmps = [_gensym(String(n)) for n in names]
        inner = Expr(:let, Expr(:block, (Expr(:(=), _typed(n, decls), t) for (n, t) in zip(names, tmps))...), body)
        Expr(:let, Expr(:block, (Expr(:(=), t, i) for (t, i) in zip(tmps, inits))...), Expr(:block, inner))
    else
        Expr(:let, Expr(:block, (Expr(:(=), _typed(n, decls), i) for (n, i) in zip(names, inits))...), body)
    end
end

# (safety 0) desliga as asserções de tipo (the e retorno de ftype)
_checks(e) = get(e.opts, :safety, 1) > 0

@special "the" a e begin
    _arity("the", a, 2)
    T = julia_type(a[1])
    v = compile_form(a[2], e)
    _checks(e) ? Expr(:(::), v, T) : v
end
@special "declare" a e throw(CompileError("declare só vale no início do corpo de defun/lambda/let"))

@special "lambda" a e (_arity("lambda", a, 1, typemax(Int)); _lambda(a[1], a[2:end], e))

_strip_doc(body) = length(body) > 1 && body[1] isa AbstractString ? body[2:end] : body

@special "defun" a e begin
    _arity("defun", a, 2, typemax(Int))
    name = a[1]
    name isa Symbol || throw(CompileError("defun: nome inválido $(print_str(name))"))
    decls, body = parse_declarations(_strip_doc(a[3:end]))
    ll = a[2]
    ret = nothing
    if haskey(e.ftypes, kebab_to_snake(name))
        argts, ret = e.ftypes[kebab_to_snake(name)]
        decls = merge(_ftype_decls(ll, argts), decls)   # declare vence o ftype
    end
    params, names = _lambda_list(ll, e, decls)
    push!(e.globals, kebab_to_snake(name))
    b = _body_or_nil(body, _bind(e, names))
    ret !== nothing && _checks(e) && (b = Expr(:block, Expr(:(::), b, ret)))
    Expr(:function, Expr(:call, kebab_to_snake(name), params...), b)
end

# Especializador de defmethod: tipo CL (fixnum, (vector double-float)), t→Any,
# nil→Nothing; nome de usuário em minúsculas vira CamelCase (circle→Circle).
function _specializer(s)
    s === nothing && return :Nothing
    if s isa Symbol && _type_key(s) === nothing && s !== :t && !isuppercase(first(String(s)))
        return Symbol(join(uppercasefirst.(split(String(kebab_to_snake(s)), '_'))))
    end
    julia_type(s)
end

# Despacho por valor, (eql v): o Julia só despacha por tipo, então cada método
# eql registra o corpo numa tabela (função, assinatura) → (valores → corpo) e
# define um despachante f(x::typeof(v), ...) que consulta a tabela e, sem
# achar, cai por `invoke` no método geral (o da mesma assinatura com Any no
# lugar dos eql). O custo é um Dict.get por chamada nos métodos eql.
const _EQL_TABLE = Dict{Any,Dict{Any,Any}}()

_eql_set!(f, sig, vals, impl) = (get!(Dict{Any,Any}, _EQL_TABLE, (f, sig))[vals] = impl; nothing)

@inline function _eql_lookup(f, sig, vals)
    t = get(_EQL_TABLE, (f, sig), nothing)
    t === nothing ? nothing : get(t, vals, nothing)
end

_is_eql_spec(p) = _islist(p) && length(p.args) == 2 && _islist(p.args[2]) && _head(p.args[2]) === :eql

# (defgeneric area (shape) [docstring]): declara a função genérica; opcional
@special "defgeneric" a e begin
    _arity("defgeneric", a, 2, typemax(Int))
    name = a[1]
    name isa Symbol || throw(CompileError("defgeneric: nome inválido $(print_str(name))"))
    _islist(a[2]) || throw(CompileError("defgeneric: lista de parâmetros esperada"))
    push!(e.globals, kebab_to_snake(name))
    push!(_GENERICS, (e.mod, kebab_to_snake(name)))
    Expr(:block, Expr(:function, kebab_to_snake(name)), QuoteNode(name))
end

# (defmethod area ((s circle) (k fixnum) other) ...): obrigatórios especializados
@special "defmethod" a e begin
    _arity("defmethod", a, 2, typemax(Int))
    name = a[1]
    name isa Symbol || throw(CompileError("defmethod: nome inválido $(print_str(name))"))
    a[2] isa Symbol && startswith(String(a[2]), ":") &&
        throw(CompileError("defmethod: qualificadores (:before/:after/:around) não suportados"))
    ll = a[2]
    _islist(ll) || throw(CompileError("defmethod: lista de parâmetros esperada, veio $(print_str(ll))"))
    spec = Dict{Symbol,Any}()
    plain = Any[]
    req = true
    eqls = Tuple{Int,Any}[]   # (posição, valor) dos especializadores eql
    for p in ll.args
        p isa Symbol && startswith(String(p), "&") && (req = false)
        if req && _is_eql_spec(p)
            ev = p.args[2]
            length(ev.args) == 2 ||
                throw(CompileError("defmethod: (eql v) espera um valor, veio $(print_str(ev))"))
            p.args[1] isa Symbol || throw(CompileError("defmethod: parâmetro especializado inválido $(print_str(p))"))
            push!(eqls, (length(plain) + 1, Core.eval(e.mod, compile_form(ev.args[2], e))))
            push!(plain, p.args[1])
        elseif req && _islist(p) && _head(p) !== :(::)
            length(p.args) == 2 && p.args[1] isa Symbol ||
                throw(CompileError("defmethod: parâmetro especializado inválido $(print_str(p))"))
            spec[kebab_to_snake(p.args[1])] = _specializer(p.args[2])
            push!(plain, p.args[1])
        else
            push!(plain, p)
        end
    end
    decls, body = parse_declarations(_strip_doc(a[3:end]))
    decls = merge(decls, spec)   # o especializador vence o declare
    params, names = _lambda_list(Expr(:list, plain...), e, decls)
    push!(e.globals, kebab_to_snake(name))
    fname = kebab_to_snake(name)
    push!(_GENERICS, (e.mod, fname))
    isempty(eqls) &&
        return Expr(:function, Expr(:call, fname, params...), _body_or_nil(body, _bind(e, names)))
    any(p -> p isa Symbol && startswith(String(p), "&"), ll.args) &&
        throw(CompileError("defmethod: (eql v) não combina com &optional/&key/&rest"))
    impl = Expr(:function, Expr(:tuple, params...), _body_or_nil(body, _bind(e, names)))
    # params[i] é `x` ou `x::T`; o despachante usa nomes novos e o mesmo tipo
    ptype(q) = q isa Expr && q.head === :(::) ? q.args[end] : :Any
    pos = Dict(eqls)
    args = [gensym("a") for _ in params]
    dparams = [haskey(pos, i) ? Expr(:(::), args[i], typeof(pos[i])) : Expr(:(::), args[i], ptype(params[i]))
               for i in eachindex(params)]
    general = Expr(:curly, _R(Base, :Tuple), (haskey(pos, i) ? :Any : ptype(params[i]) for i in eachindex(params))...)
    key = Expr(:tuple, (QuoteNode(v) for (_, v) in eqls)...)
    vals = Expr(:tuple, (args[i] for (i, _) in eqls)...)
    sigkey = Expr(:tuple, (haskey(pos, i) ? typeof(pos[i]) : ptype(params[i]) for i in eachindex(params))...)
    f = gensym("f")
    Expr(:block,
        Expr(:function, fname),
        Expr(:call, _R(@__MODULE__, :_eql_set!), fname, sigkey, key, impl),
        Expr(:function, Expr(:call, fname, dparams...),
            Expr(:block,
                Expr(:(=), f, Expr(:call, _R(@__MODULE__, :_eql_lookup), fname, sigkey, vals)),
                Expr(:if, Expr(:call, :(===), f, :nothing),
                    Expr(:call, _R(Base, :invoke), fname, general, args...),
                    Expr(:call, f, args...)))),
        QuoteNode(name))
end

# tipos do ftype nos parâmetros obrigatórios, em ordem (param => tipo)
function _ftype_decls(ll, argts)
    d = Dict{Symbol,Any}()
    _islist(ll) || return d
    for (p, T) in zip(ll.args, argts)
        p isa Symbol && startswith(String(p), "&") && break
        p isa Symbol && (d[kebab_to_snake(p)] = T)
    end
    d
end

function _declaim_ftype(rest, e)
    for f in rest[2:end]
        f isa Symbol || throw(CompileError("declaim: nome inválido em ftype: $(print_str(f))"))
    end
    spec = rest[1]
    _islist(spec) && _head(spec) === :function && length(spec.args) == 3 && _islist(spec.args[2]) ||
        throw(CompileError("declaim: ftype espera (function (tipos...) retorno), veio $(print_str(spec))"))
    argts = Any[]
    for t in spec.args[2].args
        t isa Symbol && startswith(String(t), "&") && break
        push!(argts, julia_type(t))
    end
    r = spec.args[3]
    ret = (r === Symbol("*") || r === :t || r === true) ? nothing : julia_type(r)
    for f in rest[2:end]
        e.ftypes[kebab_to_snake(f)] = (argts, ret)
    end
end

# (declaim (ftype ...)) (declaim (optimize (safety 0))): valem para os defun seguintes
@special "declaim" a e begin
    for d in a
        _islist(d) && !isempty(d.args) && d.args[1] isa Symbol ||
            throw(CompileError("declaim: declaração inválida $(print_str(d))"))
        h, rest = d.args[1], d.args[2:end]
        if h === :ftype
            isempty(rest) && throw(CompileError("declaim: (ftype ...) sem tipo"))
            _declaim_ftype(rest, e)
        elseif h === :optimize
            for q in rest
                name, v = q isa Symbol ? (q, 1) :
                    _islist(q) && length(q.args) == 2 && q.args[1] isa Symbol && q.args[2] isa Integer ?
                    (q.args[1], q.args[2]) :
                    throw(CompileError("declaim: optimize inválido $(print_str(q))"))
                e.opts[name] = v
            end
        end   # demais declaims (inline, special, ...) são aceitos e ignorados
    end
    nothing
end

# (defstruct nome-ou-(nome opções...) [doc] slot...), slot = nome | (nome [default] :type T :read-only b)
# Opções: (:mutable t), (:conc-name prefixo|nil). Gera struct, make-NOME (chaves
# :slot valor, ou &key do Julia), NOME-p e acessores NOME-SLOT. :include não é suportado.
# O Julia não redefine uma struct com outra forma na mesma sessão: erro claro.
_camel(s::Symbol) = Symbol(join(uppercasefirst.(split(String(kebab_to_snake(s)), "_"))))

function _kwpairs(f, args)
    iseven(length(args)) || throw(ArgumentError("$(f): argumentos de chave em número ímpar"))
    pairs = Pair{Symbol,Any}[]
    for i in 1:2:length(args)
        k = args[i]
        k isa Symbol || throw(ArgumentError("$(f): chave esperada, veio $(repr(k))"))
        push!(pairs, kebab_to_snake(k) => args[i+1])
    end
    pairs
end

@special "defstruct" a e begin
    _arity("defstruct", a, 1, typemax(Int))
    spec = a[1]
    name = _islist(spec) ? _head(spec) : spec
    name isa Symbol || throw(CompileError("defstruct: nome inválido $(print_str(name))"))
    mutable, conc = false, string(name, "-")
    for o in (_islist(spec) ? spec.args[2:end] : [])
        oname, oargs = _islist(o) ? (_head(o), o.args[2:end]) : (o, [])
        if oname === QuoteNode(:mutable)
            mutable = isempty(oargs) || truthy(oargs[1] === :t ? true : oargs[1])
        elseif oname === QuoteNode(Symbol("conc-name"))
            conc = isempty(oargs) || oargs[1] === nothing ? "" : String(oargs[1])
        else
            throw(CompileError("defstruct: opção não suportada $(print_str(o))"))
        end
    end
    slots = a[2:end]
    !isempty(slots) && slots[1] isa AbstractString && (slots = slots[2:end])
    T = _camel(name)
    fields, types, defaults, ro = Symbol[], Any[], Any[], Bool[]
    for s in slots
        sname, rest = s isa Symbol ? (s, []) : _islist(s) && _head(s) isa Symbol ? (_head(s), s.args[2:end]) :
            throw(CompileError("defstruct: slot inválido $(print_str(s))"))
        init = isodd(length(rest)) ? popfirst!(rest) : nothing
        opts = Dict(rest[i] => rest[i+1] for i in 1:2:length(rest))
        for k in keys(opts)
            k in (QuoteNode(:type), QuoteNode(Symbol("read-only"))) ||
                throw(CompileError("defstruct: opção de slot não suportada $(k)"))
        end
        push!(fields, kebab_to_snake(sname))
        push!(types, haskey(opts, QuoteNode(:type)) ? julia_type(opts[QuoteNode(:type)]) : :Any)
        push!(defaults, init)
        push!(ro, truthy(get(opts, QuoteNode(Symbol("read-only")), nothing)))
    end
    length(unique(fields)) == length(fields) || throw(CompileError("defstruct: slots repetidos"))
    # a struct pode se referir a si mesma nos tipos dos campos? não: só tipos já definidos.
    sig = (mutable, fields, types, ro)
    old = get(STRUCT_SIGS, (e.mod, T), nothing)
    old === nothing || old == sig || throw(CompileError(
        "defstruct: $(name) já foi definida com outra forma; o Julia não redefine uma struct na mesma sessão (reinicie o REPL)"))
    STRUCT_SIGS[(e.mod, T)] = sig
    STRUCT_TYPES[kebab_to_snake(name)] = T
    snake = kebab_to_snake(name)
    fdecl = [mutable && r ? Expr(:const, Expr(:(::), f, t)) : Expr(:(::), f, t) for (f, t, r) in zip(fields, types, ro)]
    sdef = Expr(:struct, mutable, T, Expr(:block, fdecl...))
    kws = [Expr(:kw, f, compile_form(d, e)) for (f, d) in zip(fields, defaults)]
    make = Symbol("make_", snake)
    defs = Any[
        Expr(:(=), Expr(:call, make, Expr(:parameters, kws...)), Expr(:call, T, fields...)),
        Expr(:(=), Expr(:call, make, Expr(:(::), :args, Expr(:curly, :Vararg, :Any))),
             Expr(:call, make, Expr(:parameters, Expr(:..., Expr(:call, _R(@__MODULE__, :_kwpairs), QuoteNode(make), :args))))),
        Expr(:(=), Expr(:call, Symbol(snake, "_p"), :x), Expr(:call, :isa, :x, T)),
    ]
    for f in fields
        acc = kebab_to_snake(Symbol(conc, replace(String(f), "_" => "-")))
        STRUCT_ACCESSORS[acc] = (f, mutable && !ro[findfirst(==(f), fields)])
        push!(defs, Expr(:(=), Expr(:call, acc, :x), Expr(:., :x, QuoteNode(f))))
    end
    Expr(:block, sdef, defs..., QuoteNode(name))
end

@special "defmacro" a e begin
    _arity("defmacro", a, 2, typemax(Int))
    name = a[1]
    name isa Symbol || throw(CompileError("defmacro: nome inválido $(print_str(name))"))
    fn = Core.eval(e.mod, _lambda(a[2], _strip_doc(a[3:end]), e))
    e.macros[name] = fn
    QuoteNode(name)
end

function _defglobal(a, e, who, always)
    _arity(who, a, 1, 3)
    n = a[1]
    n isa Symbol || throw(CompileError("$who: nome inválido $(print_str(n))"))
    s = kebab_to_snake(n)
    push!(e.globals, s)
    init = length(a) >= 2 ? compile_form(a[2], e) : nothing
    def = Expr(:global, Expr(:(=), s, init))
    always && return Expr(:block, def, QuoteNode(n))
    Expr(:block, Expr(:if, Expr(:call, :!, Expr(:call, _R(Base, :isdefined), Expr(:macrocall, Symbol("@__MODULE__"), nothing), QuoteNode(s))), def), QuoteNode(n))
end
@special "defvar" a e _defglobal(a, e, "defvar", false)
@special "defparameter" a e _defglobal(a, e, "defparameter", true)

# setf pragmático: variável, aref, gethash, campo (Mod:campo) ou getindex-like.
function _setf1(place, val, e)
    v = compile_form(val, e)
    if place isa Symbol
        s = kebab_to_snake(place)
        asg = Expr(:(=), s, v)
        return s in e.globals && !(s in e.locals) ? Expr(:block, Expr(:global, s), asg) : asg
    elseif _islist(place) && _head(place) isa Symbol
        h, args = place.args[1], place.args[2:end]
        if h === :aref
            isempty(args) && throw(CompileError("(setf (aref ...)): faltam argumentos"))
            return Expr(:(=), Expr(:ref, (compile_form(x, e) for x in args)...), v)
        elseif haskey(STRUCT_ACCESSORS, kebab_to_snake(h)) && length(args) == 1
            field, mut = STRUCT_ACCESSORS[kebab_to_snake(h)]
            mut || throw(CompileError("setf: $(h) é de uma struct imutável (use (:mutable t) em defstruct)"))
            return Expr(:(=), Expr(:., compile_form(args[1], e), QuoteNode(field)), v)
        elseif h === :gethash
            _arity("gethash", args, 2, 3)
            return Expr(:(=), Expr(:ref, compile_form(args[2], e), compile_form(args[1], e)), v)
        end
    elseif place isa Expr && place.head === :.
        return Expr(:(=), compile_form(place, e), v)
    end
    throw(CompileError("setf: place inválido $(print_str(place))"))
end
function _setf(a, e)
    (isempty(a) || isodd(length(a))) && throw(CompileError("setf: esperava pares place/valor"))
    forms = [_setf1(a[i], a[i+1], e) for i in 1:2:length(a)]
    length(forms) == 1 ? forms[1] : Expr(:block, forms...)
end
@special "setf" a e _setf(a, e)
@special "setq" a e _setf(a, e)

# (julia-type espec): o tipo Julia de um especificador CL, como valor.
# (julia-type (vector double-float)) => Vector{Float64}
@special "julia-type" a e begin
    _arity("julia-type", a, 1)
    julia_type(a[1])
end

# ---- carregar módulos Julia -------------------------------------------------

"Erro ao carregar um módulo Julia (ausente, nome inválido)."
struct ModuleLoadError <: Exception
    name::Symbol
end
function Base.showerror(io::IO, e::ModuleLoadError)
    print(io, "ModuleLoadError: módulo Julia não encontrado: ", e.name,
          " (instale o pacote ou confira o nome)")
end

# Mod ou A.B -> Expr de caminho de módulo (sem kebab->snake: nomes de módulo são literais).
function _modpath(name, form)
    name isa Symbol || throw(CompileError("$form: nome de módulo esperado, veio $(print_str(name))"))
    parts = split(String(name), '.')
    all(!isempty, parts) || throw(CompileError("$form: nome de módulo inválido: $name"))
    Symbol.(parts)
end

# Carrega `path` em `mod` via `import`; devolve o módulo.
function _load_julia(mod::Module, path::Vector{Symbol}, name::Symbol)
    try
        Core.eval(mod, Expr(:import, Expr(:., path...)))
    catch e
        (e isa ArgumentError || e isa LoadError || e isa UndefVarError) && throw(ModuleLoadError(name))
        rethrow()
    end
    m = foldl((acc, p) -> Base.invokelatest(getfield, acc, p), path[2:end]; init=Base.invokelatest(getfield, mod, path[1]))
    m isa Module || throw(ModuleLoadError(name))
    m
end

function _using_julia(mod::Module, path::Vector{Symbol}, name::Symbol, names)
    _load_julia(mod, path, name)
    Core.eval(mod, isempty(names) ? Expr(:using, Expr(:., path...)) :
        Expr(:using, Expr(:(:), Expr(:., path...), (Expr(:., n) for n in names)...)))
    nothing
end

function _import_julia(mod::Module, path::Vector{Symbol}, name::Symbol, alias)
    m = _load_julia(mod, path, name)
    alias === nothing || Core.eval(mod, Expr(:(=), alias, m))
    m
end

# (using Mod) / (using Mod (a b)): traz os nomes exportados (ou só os listados) ao env.
@special "using" a e begin
    _arity("using", a, 1, 2)
    path = _modpath(a[1], "using")
    names = Symbol[]
    if length(a) == 2
        _islist(a[2]) || throw(CompileError("using: lista de nomes esperada, veio $(print_str(a[2]))"))
        all(x -> x isa Symbol, a[2].args) || throw(CompileError("using: nomes devem ser símbolos"))
        names = Symbol[kebab_to_snake(x) for x in a[2].args]
    end
    Expr(:call, _R(@__MODULE__, :_using_julia), e.mod, path, QuoteNode(a[1]), names)
end

# (import-julia Mod) / (import-julia Mod :as la): (la:norm v) resolve para Mod.norm.
@special "import-julia" a e begin
    _arity("import-julia", a, 1, 3)
    path = _modpath(a[1], "import-julia")
    alias = nothing
    if length(a) > 1
        length(a) == 3 && (a[2] === :as || a[2] == QuoteNode(:as)) && a[3] isa Symbol ||
            throw(CompileError("import-julia: esperava (import-julia Mod :as alias)"))
        alias = kebab_to_snake(a[3])
    end
    Expr(:call, _R(@__MODULE__, :_import_julia), e.mod, path, QuoteNode(a[1]), QuoteNode(alias))
end

@special "dotimes" a e begin
    _arity("dotimes", a, 1, typemax(Int))
    spec = a[1]
    _islist(spec) && length(spec.args) in (2, 3) && spec.args[1] isa Symbol ||
        throw(CompileError("dotimes: (var n) esperado"))
    v = kebab_to_snake(spec.args[1])
    Expr(:for, Expr(:(=), v, Expr(:call, :(:), 0, Expr(:call, :-, compile_form(spec.args[2], e), 1))),
         _body_or_nil(a[2:end], _bind(e, [v])))
end
@special "dolist" a e begin
    _arity("dolist", a, 1, typemax(Int))
    spec = a[1]
    _islist(spec) && length(spec.args) in (2, 3) && spec.args[1] isa Symbol ||
        throw(CompileError("dolist: (var seq) esperado"))
    v = kebab_to_snake(spec.args[1])
    Expr(:for, Expr(:(=), v, Expr(:call, _R(@__MODULE__, :_seq), compile_form(spec.args[2], e))), _body_or_nil(a[2:end], _bind(e, [v])))
end

@special "apply" a e begin
    _arity("apply", a, 2, typemax(Int))
    fc = compile_form(a[1], e)
    fc isa Symbol && (fc = get(OP_ALIASES, fc, fc))
    Expr(:call, fc, (compile_form(x, e) for x in a[2:end-1])..., Expr(:..., compile_form(a[end], e)))
end

# broadcasting: (mapv f a b) e (map 'vector f a b) -> f.(a, b) (Expr(:., f, tuple));
# operadores viram Expr(:., :+, tuple), e chamadas aninhadas fundem no Julia.
# Semântica do Julia: tamanhos incompatíveis -> DimensionMismatch.
function _broadcast(name, a, e)
    _arity(name, a, 2, typemax(Int))
    fc = compile_form(a[1], e)
    fc isa Symbol && (fc = get(OP_ALIASES, fc, fc))
    Expr(:., fc, Expr(:tuple, (compile_form(x, e) for x in a[2:end])...))
end
@special "mapv" a e _broadcast("mapv", a, e)
@special "map" a e begin
    rt = isempty(a) ? nothing : a[1]
    if rt isa Expr && rt.head === :quote
        rt.args[1] === :vector && length(a) >= 3 || throw(CompileError(
            "map: só (map 'vector f coll...) é suportado, veio $(print_str(rt))"))
        _broadcast("map", a[2:end], e)
    else  # (map f coll): o map do Julia
        Expr(:call, :map, (compile_form(x, e) for x in a)...)
    end
end

@special "make-hash-table" a e Expr(:call, _R(Base, :Dict))
@special "gethash" a e begin
    _arity("gethash", a, 2, 3)
    Expr(:call, _R(Base, :get), compile_form(a[2], e), compile_form(a[1], e),
         length(a) == 3 ? compile_form(a[3], e) : nothing)
end

# threading: (-> x (f a) g) = (g (f x a)); ->> põe x no fim.
function _thread(a, last::Bool)
    isempty(a) && throw(CompileError("$(last ? "->>" : "->"): falta a expressão inicial"))
    acc = a[1]
    for step in a[2:end]
        acc = if _islist(step) && !isempty(step.args)
            last ? Expr(:list, step.args..., acc) : Expr(:list, step.args[1], acc, step.args[2:end]...)
        else
            Expr(:list, step, acc)
        end
    end
    acc
end
@special "->" a e compile_form(_thread(a, false), e)
@special "->>" a e compile_form(_thread(a, true), e)

# ---- quasiquote -------------------------------------------------------------

# Constrói o código que, em tempo de execução, monta a forma com os unquotes
# avaliados. `depth` conta quasiquotes aninhados.
function _qq(x, depth, env)
    if x isa Expr
        if x.head === :unquote
            depth == 1 && return compile_form(x.args[1], env)
            return Expr(:call, _R(Core, :Expr), QuoteNode(:unquote), _qq(x.args[1], depth - 1, env))
        elseif x.head === :quasiquote
            return Expr(:call, _R(Core, :Expr), QuoteNode(:quasiquote), _qq(x.args[1], depth + 1, env))
        end
        return Expr(:call, _R(Core, :Expr), QuoteNode(x.head), _qq_items(x.args, depth, env)...)
    elseif x isa Symbol
        return QuoteNode(x)
    elseif x isa AbstractVector
        return Expr(:ref, _R(Core, :Any), _qq_items(x, depth, env)...)
    elseif x isa QuoteNode
        return QuoteNode(x)
    elseif x isa AbstractDict || x isa AbstractArray
        return QuoteNode(x)
    end
    x
end
function _qq_items(items, depth, env)
    map(items) do it
        if it isa Expr && it.head === :unquote_splice && depth == 1
            Expr(:..., Expr(:call, _R(@__MODULE__, :_seq), compile_form(it.args[1], env)))
        else
            _qq(it, depth, env)
        end
    end
end

# ---- API --------------------------------------------------------------------

"""
    eval_form(form, env=new_env()) -> valor

Compila e avalia uma forma de topo em `env.mod`. Uma forma por vez: cada
`defmacro`/`defun` precisa estar avaliado antes de a forma seguinte ser compilada
(World Age).
"""
function eval_form(form, env::CEnv=new_env())
    ex = compile_form(form, env)
    try
        Base.invokelatest(Core.eval, env.mod, ex)
    catch e
        e isa UndefVarError || rethrow()
        throw(UndefinedSymbolError(e.var, e.scope isa Module ? e.scope : nothing))
    end
end

"Avalia todas as formas de `src`, uma por vez; devolve o valor da última."
function eval_string(src::AbstractString, env::CEnv=new_env())
    r = nothing
    for f in read_all(src)
        r = eval_form(f, env)
    end
    r
end

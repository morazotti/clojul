# analyzer: forma lida -> AST tipado, com escopo léxico e resolução de símbolos.
#
# Formas especiais: def, fn, let, if, do, quote, loop, recur.
# `recur` só é aceito em tail position (de fn ou loop). Macros e destructuring
# ficam fora deste passo.

struct AnalyzerError <: Exception
    msg::String
end
Base.showerror(io::IO, e::AnalyzerError) = print(io, "AnalyzerError: ", e.msg)

# ---- Nós de AST -------------------------------------------------------------

abstract type Node end

# Variável local; `id` é único por analyze, para distinguir sombreamentos.
struct Binding
    name::Sym
    id::Int
end

struct Const <: Node; value::Any; end
struct LocalRef <: Node; binding::Binding; end
struct VarRef <: Node; sym::Sym; end
struct Def <: Node
    sym::Sym
    init::Union{Nothing,Node}
    doc::Union{Nothing,String}
end
struct SetVar <: Node; sym::Sym; value::Node; end
struct If <: Node; test::Node; then::Node; else_::Node; end
struct Do <: Node; body::Vector{Node}; end
struct Let <: Node
    bindings::Vector{Tuple{Binding,Node}}
    body::Node
end
struct Loop <: Node
    bindings::Vector{Tuple{Binding,Node}}
    body::Node
end
struct Recur <: Node; args::Vector{Node}; end
struct FnMethod
    params::Vector{Binding}      # parâmetros fixos
    rest::Union{Nothing,Binding} # parâmetro varargs (depois de &)
    body::Node
end
struct Fn <: Node
    name::Union{Nothing,Binding}
    methods::Vector{FnMethod}
end
struct Invoke <: Node
    f::Node
    args::Vector{Node}
end
struct VectorNode <: Node; items::Vector{Node}; end
struct MapNode <: Node
    keys::Vector{Node}
    vals::Vector{Node}
end
struct SetNode <: Node; items::Vector{Node}; end

# ---- Ambiente ---------------------------------------------------------------

# `globals` é compartilhado (def o preenche); `locals` e `recur_arity` são
# imutáveis por escopo. `recur_arity` é a aridade do alvo de recur mais interno.
# `macros` (nome -> função que recebe as formas não avaliadas), `mod` (onde
# defmacro avalia o corpo; criado sob demanda) e `ns` (nome do namespace, usado
# por syntax-quote) são compartilhados entre os escopos.
struct Env
    globals::Set{Sym}
    locals::Dict{Sym,Binding}
    recur_arity::Union{Nothing,Int}
    counter::Ref{Int}
    macros::Dict{Sym,Any}
    mod::Ref{Union{Nothing,Module}}
    ns::Sym
end

Env(globals=Sym[]; ns::Sym=Sym("user")) =
    Env(Set{Sym}(globals), Dict{Sym,Binding}(), nothing, Ref(0), Dict{Sym,Any}(),
        Ref{Union{Nothing,Module}}(nothing), ns)

_rebuild(env::Env, locals, recur_arity) =
    Env(env.globals, locals, recur_arity, env.counter, env.macros, env.mod, env.ns)

function _with(env::Env, bs::Vector{Binding}; recur_arity=env.recur_arity)
    locals = copy(env.locals)
    for b in bs
        locals[b.name] = b
    end
    _rebuild(env, locals, recur_arity)
end

_newbinding(env::Env, s::Sym) = Binding(s, (env.counter[] += 1))

const SPECIAL_FORMS = Set(Sym.(["def", "fn", "let", "if", "do", "quote", "loop", "recur", "defmacro", "syntax-quote", "set!"]))

# ---- API --------------------------------------------------------------------

"""
    analyze(form, env=Env(); tail=false) -> Node

Analisa uma forma lida. `recur` fora de tail position e símbolos não
resolvidos lançam `AnalyzerError`.
"""
analyze(form, env::Env=Env(); tail::Bool=false) = _an(form, env, tail)

# Em posição não-tail, recur é inválido: o alvo some do ambiente.
_nt(env::Env) = env.recur_arity === nothing ? env :
    _rebuild(env, env.locals, nothing)

_an(x::WithMeta, env, tail) = _an(x.form, env, tail)
_an(x::Union{Number,AbstractString,Char,Bool,Nothing,Keyword}, env, tail) = Const(x)

function _an(s::Sym, env, tail)
    s in SPECIAL_FORMS && throw(AnalyzerError("não é possível usar a forma especial '$(print_str(s))' como valor"))
    if s.ns === nothing && haskey(env.locals, s)
        return LocalRef(env.locals[s])
    end
    s in env.globals && return VarRef(s)
    # ns/x do próprio namespace (vindo de syntax-quote) é o global x
    if s.ns !== nothing && s.ns == env.ns.name
        plain = Sym(s.name)
        plain in env.globals && return VarRef(plain)
    end
    throw(AnalyzerError("não foi possível resolver o símbolo: $(print_str(s))"))
end

_an(v::PVector, env, tail) = VectorNode(Node[_an(x, _nt(env), false) for x in v])
_an(s::PSet, env, tail) = SetNode(Node[_an(x, _nt(env), false) for x in s])
function _an(m::PMap, env, tail)
    e = _nt(env)
    MapNode(Node[_an(k, e, false) for k in m.ks], Node[_an(m.d[k], e, false) for k in m.ks])
end

function _an(l::PList, env, tail)
    isempty(l) && return Const(l)
    items = l.items
    head = items[1] isa WithMeta ? items[1].form : items[1]
    # ns/macro do próprio namespace (vindo de syntax-quote) é a macro simples
    if head isa Sym && head.ns !== nothing && head.ns == env.ns.name &&
       haskey(env.macros, Sym(head.name))
        head = Sym(head.name)
    end
    if head isa Sym && head.ns === nothing && !(haskey(env.locals, head))
        n = head.name
        n == "quote" && return _an_quote(l)
        n == "if" && return _an_if(l, env, tail)
        n == "do" && return _an_do(l, env, tail)
        n == "let" && return _an_let(l, env, tail)
        n == "loop" && return _an_loop(l, env, tail)
        n == "recur" && return _an_recur(l, env, tail)
        n == "fn" && return _an_fn(l, env)
        n == "def" && return _an_def(l, env)
        n == "defmacro" && return _an_defmacro(l, env)
        n == "set!" && return _an_set(l, env)
        n == "syntax-quote" && return _an_syntax_quote(l, env)
        haskey(env.macros, head) && return _an(_expand_macro(env.macros[head], l), env, tail)
    end
    e = _nt(env)
    Invoke(_an(head, e, false), Node[_an(x, e, false) for x in items[2:end]])
end

# Macros são funções chamadas na compilação com as formas não avaliadas.
# invokelatest: a função foi definida (eval) depois do início da chamada atual.
_expand_macro(f, l::PList) = Base.invokelatest(f, l.items[2:end]...)

function _macro_head(form, env)
    form isa PList && !isempty(form) && form.items[1] isa Sym || return nothing
    h = form.items[1]
    # ns/macro do próprio namespace (vindo de syntax-quote) é a macro simples
    h.ns !== nothing && h.ns == env.ns.name && (h = Sym(h.name))
    h.ns === nothing && !haskey(env.locals, h) && !(h in SPECIAL_FORMS) &&
        haskey(env.macros, h) ? env.macros[h] : nothing
end

"""
    macroexpand_1(form, env) -> forma

Expande `form` uma vez se for uma chamada de macro; senão a devolve.
"""
function macroexpand_1(form, env::Env=Env())
    f = _macro_head(form, env)
    f === nothing ? form : _expand_macro(f, form)
end

"Expande `form` repetidamente até a cabeça deixar de ser macro."
function macroexpand(form, env::Env=Env())
    while true
        f = _macro_head(form, env)
        f === nothing && return form
        form = _expand_macro(f, form)
    end
end

# ---- Formas especiais -------------------------------------------------------

function _an_quote(l)
    length(l) == 2 || throw(AnalyzerError("quote espera exatamente 1 argumento, recebeu $(length(l) - 1)"))
    x = l.items[2]
    Const(x isa WithMeta ? x.form : x)
end

function _an_if(l, env, tail)
    n = length(l)
    (n == 3 || n == 4) ||
        throw(AnalyzerError("if espera 2 ou 3 argumentos (test then [else]), recebeu $(n - 1)"))
    else_node = n == 4 ? _an(l.items[4], env, tail) : Const(nothing)
    If(_an(l.items[2], _nt(env), false), _an(l.items[3], env, tail), else_node)
end

function _an_do(l, env, tail)
    body = l.items[2:end]
    isempty(body) && return Const(nothing)
    nodes = Node[_an(x, _nt(env), false) for x in body[1:end-1]]
    push!(nodes, _an(body[end], env, tail))
    Do(nodes)
end

# Corpo implícito (do ...) de let/loop/fn.
_body(forms, env, tail) = length(forms) == 1 ? _an(forms[1], env, tail) :
    _an_do(PList(Any[Sym("do"); forms...]), env, tail)

function _analyze_bindings(form, env, what)
    form isa WithMeta && (form = form.form)
    form isa PVector || throw(AnalyzerError("$what espera um vetor de bindings"))
    iseven(length(form)) || throw(AnalyzerError("$what espera um número par de formas nos bindings"))
    bs = Tuple{Binding,Node}[]
    cur = env
    for i in 1:2:length(form)
        s = form.items[i]
        s isa WithMeta && (s = s.form)
        s isa Sym && s.ns === nothing ||
            throw(AnalyzerError("binding de $what deve ser um símbolo simples (destructuring não suportado): $(print_str(s))"))
        init = _an(form.items[i+1], _nt(cur), false)
        b = _newbinding(env, s)
        push!(bs, (b, init))
        cur = _with(cur, [b])
    end
    bs, cur
end

function _an_let(l, env, tail)
    length(l) >= 2 || throw(AnalyzerError("let espera um vetor de bindings"))
    bs, cur = _analyze_bindings(l.items[2], env, "let")
    body = l.items[3:end]
    Let(bs, isempty(body) ? Const(nothing) : _body(body, cur, tail))
end

function _an_loop(l, env, tail)
    length(l) >= 2 || throw(AnalyzerError("loop espera um vetor de bindings"))
    bs, cur = _analyze_bindings(l.items[2], env, "loop")
    inner = _with(cur, Binding[]; recur_arity=length(bs))
    body = l.items[3:end]
    Loop(bs, isempty(body) ? Const(nothing) : _body(body, inner, true))
end

function _an_recur(l, env, tail)
    tail || throw(AnalyzerError("recur só pode ser usado em tail position"))
    env.recur_arity === nothing && throw(AnalyzerError("recur fora de loop ou fn"))
    nargs = length(l) - 1
    nargs == env.recur_arity ||
        throw(AnalyzerError("recur esperava $(env.recur_arity) argumentos, recebeu $nargs"))
    e = _nt(env)
    Recur(Node[_an(x, e, false) for x in l.items[2:end]])
end

function _an_fn(l, env)
    items = l.items[2:end]
    name = nothing
    if !isempty(items) && items[1] isa Sym
        s = items[1]
        s.ns === nothing || throw(AnalyzerError("nome de fn deve ser um símbolo simples"))
        name = _newbinding(env, s)
        items = items[2:end]
    end
    isempty(items) && throw(AnalyzerError("fn espera um vetor de parâmetros"))
    fenv = name === nothing ? env : _with(env, [name])
    fenv = _rebuild(fenv, fenv.locals, nothing)
    first = items[1] isa WithMeta ? items[1].form : items[1]
    clauses = first isa PVector ? [items] :
        [c isa PList ? c.items : throw(AnalyzerError("cada aridade de fn deve ser uma lista (params corpo...)")) for c in items]
    methods = FnMethod[_an_method(c, fenv) for c in clauses]
    _check_arities(methods)
    Fn(name, methods)
end

function _an_method(c, env)
    isempty(c) && throw(AnalyzerError("aridade de fn sem vetor de parâmetros"))
    ps = c[1] isa WithMeta ? c[1].form : c[1]
    ps isa PVector || throw(AnalyzerError("fn espera um vetor de parâmetros, recebeu $(print_str(ps))"))
    fixed = Binding[]
    rest = nothing
    i = 1
    while i <= length(ps)
        p = ps.items[i]
        p isa WithMeta && (p = p.form)
        p isa Sym && p.ns === nothing ||
            throw(AnalyzerError("parâmetro deve ser um símbolo simples (destructuring não suportado): $(print_str(p))"))
        if p.name == "&"
            i + 1 == length(ps) ||
                throw(AnalyzerError("& deve ser seguido de exatamente um parâmetro"))
            r = ps.items[i+1]
            r isa WithMeta && (r = r.form)
            (r isa Sym && r.ns === nothing && r.name != "&") ||
                throw(AnalyzerError("parâmetro varargs deve ser um símbolo simples"))
            rest = _newbinding(env, r)
            break
        end
        push!(fixed, _newbinding(env, p))
        i += 1
    end
    all = rest === nothing ? fixed : [fixed; rest]
    inner = _with(env, all; recur_arity=length(all))
    FnMethod(fixed, rest, _body(c[2:end], inner, true))
end

function _check_arities(ms)
    seen = Set{Int}()
    nvar = 0
    maxfixed = 0
    varfixed = nothing
    for m in ms
        n = length(m.params)
        if m.rest === nothing
            n in seen && throw(AnalyzerError("não pode haver duas aridades fn com $n parâmetros"))
            push!(seen, n)
            maxfixed = max(maxfixed, n)
        else
            nvar += 1
            varfixed = n
        end
    end
    nvar <= 1 || throw(AnalyzerError("fn só pode ter uma aridade variádica"))
    varfixed === nothing || maxfixed <= varfixed ||
        throw(AnalyzerError("aridade fixa não pode ter mais parâmetros que a variádica"))
end

function _an_def(l, env)
    n = length(l)
    (2 <= n <= 4) || throw(AnalyzerError("def espera nome, [doc] e valor opcional"))
    s = l.items[2]
    s isa WithMeta && (s = s.form)
    s isa Sym && s.ns === nothing ||
        throw(AnalyzerError("o primeiro argumento de def deve ser um símbolo simples"))
    doc = nothing
    if n == 4
        l.items[3] isa AbstractString ||
            throw(AnalyzerError("def com 3 argumentos espera docstring antes do valor"))
        doc = String(l.items[3])
    end
    push!(env.globals, s)  # permite referência recursiva no valor
    delete!(env.macros, s) # um def do mesmo nome substitui a macro
    init = n >= 3 ? _an(l.items[end], _nt(env), false) : nothing
    Def(s, init, doc)
end

# (set! var valor): atribui a uma var global já definida; devolve o valor.
function _an_set(l, env)
    length(l) == 3 || throw(AnalyzerError("set! espera um símbolo e um valor"))
    s = l.items[2]
    s isa WithMeta && (s = s.form)
    s isa Sym || throw(AnalyzerError("o primeiro argumento de set! deve ser um símbolo"))
    haskey(env.locals, s) &&
        throw(AnalyzerError("não é possível fazer set! de binding local: $(print_str(s))"))
    s.ns !== nothing && s.ns == env.ns.name && (s = Sym(s.name))
    s in env.globals || throw(AnalyzerError("não foi possível resolver o símbolo: $(print_str(s))"))
    SetVar(s, _an(l.items[3], _nt(env), false))
end

# ---- Macros e syntax-quote --------------------------------------------------

# (defmacro nome [doc] [params] corpo...) ou com várias aridades. O corpo vira
# um fn avaliado já no módulo do ambiente; a função é registrada em env.macros
# e também definida como var.
function _an_defmacro(l, env)
    length(l) >= 3 || throw(AnalyzerError("defmacro espera nome e corpo"))
    s = l.items[2]
    s isa WithMeta && (s = s.form)
    s isa Sym && s.ns === nothing ||
        throw(AnalyzerError("o nome de defmacro deve ser um símbolo simples"))
    rest = l.items[3:end]
    doc = nothing
    if rest[1] isa AbstractString && length(rest) > 1
        doc = String(rest[1]); rest = rest[2:end]
    end
    push!(env.globals, s)
    fnnode = _an_fn(PList(Any[Sym("fn"); rest...]), _nt(env))
    mod = env.mod[] === nothing ? (env.mod[] = new_namespace()) : env.mod[]
    f = Core.eval(mod, emit(fnnode))
    env.macros[s] = f
    Def(s, Const(f), doc)
end

const _gensym_counter = Ref(0)

# Fragmentos de coleção montados em tempo de execução pelo syntax-quote.
_sq_one(x) = Any[x]
_sq_splice(::Nothing) = Any[]
_sq_splice(c) = Any[x for x in c]
_sq_flat(frags...) = Any[x for f in frags for x in f]
_sq_list(frags...) = PList(_sq_flat(frags...))
_sq_vector(frags...) = PVector(_sq_flat(frags...))
_sq_set(frags...) = hashset(_sq_flat(frags...)...)
_sq_map(frags...) = hashmap(_sq_flat(frags...)...)

function _an_syntax_quote(l, env)
    length(l) == 2 || throw(AnalyzerError("syntax-quote espera exatamente 1 argumento"))
    _sq(l.items[2], env, Dict{String,Sym}())
end

const _UNQUOTE = Sym("clojure.core", "unquote")
const _UNQUOTE_SPLICING = Sym("clojure.core", "unquote-splicing")

_is_call(x, s::Sym) = x isa PList && length(x) == 2 && x.items[1] == s

# Símbolo dentro de syntax-quote: x# vira gensym (um por syntax-quote), formas
# especiais e & ficam como estão, o resto é qualificado com o namespace.
function _sq_sym(s::Sym, env, gens)
    if s.ns === nothing && length(s.name) > 1 && endswith(s.name, "#")
        return get!(gens, s.name) do
            Sym(string(s.name[1:end-1], "__", (_gensym_counter[] += 1), "__auto__"))
        end
    end
    (s.ns !== nothing || s in SPECIAL_FORMS || s.name == "&") && return s
    Sym(env.ns.name, s.name)
end

function _sq_elems(items, env, gens)
    frags = Node[]
    for x in items
        x isa WithMeta && (x = x.form)
        if _is_call(x, _UNQUOTE_SPLICING)
            push!(frags, Invoke(Const(_sq_splice), Node[_an(x.items[2], _nt(env), false)]))
        else
            push!(frags, Invoke(Const(_sq_one), Node[_sq(x, env, gens)]))
        end
    end
    frags
end

function _sq(x, env, gens)
    x isa WithMeta && (x = x.form)
    _is_call(x, _UNQUOTE) && return _an(x.items[2], _nt(env), false)
    _is_call(x, _UNQUOTE_SPLICING) && throw(AnalyzerError("~@ fora de uma lista"))
    x isa Sym && return Const(_sq_sym(x, env, gens))
    x isa PList && return isempty(x) ? Const(x) : Invoke(Const(_sq_list), _sq_elems(x.items, env, gens))
    x isa PVector && return Invoke(Const(_sq_vector), _sq_elems(x.items, env, gens))
    x isa PSet && return Invoke(Const(_sq_set), _sq_elems(x.ks, env, gens))
    if x isa PMap
        kvs = Any[]
        for k in x.ks
            push!(kvs, k, x.d[k])
        end
        return Invoke(Const(_sq_map), _sq_elems(kvs, env, gens))
    end
    Const(x)
end

# emitter: AST -> Expr do Julia (não texto), pronto para `eval`.
#
# - loop/recur vira `while true` com variáveis mutáveis; cada iteração rebinda
#   os nomes num `let` novo, então closures capturam o valor da iteração.
# - fn vira função local (uma definição por aridade); varargs viram `r...`.
# - Valores e funções de runtime são interpolados direto no Expr.

# Só nil e false são falsos.
truthy(x) = x !== nothing && x !== false

_rest_seq(t::Tuple) = isempty(t) ? nothing : PList(Any[t...])

_lsym(b::Binding) = Symbol(b.name.name, "#", b.id)
_gsym(s::Sym) = Symbol(print_str(s))

const _emit_counter = Ref(0)
_tmp(prefix) = Symbol(prefix, "#t", (_emit_counter[] += 1))

# Contexto de tail: como "terminar" o alvo de recur mais interno.
#   finish(v)  -> Expr que entrega o valor v (return ou atribuição + break)
#   tmps       -> variáveis mutáveis do laço (alvo de recur)
mutable struct Target
    finish::Function
    tmps::Vector{Symbol}
    used::Bool
end

"""
    emit(node) -> Expr

Converte um nó do analyzer em Expr do Julia.
"""
emit(n::Node) = _emit(n, nothing)

_emit(n::Const, tail) = _done(_const(n.value), tail)
_emit(n::LocalRef, tail) = _done(_lsym(n.binding), tail)
_emit(n::VarRef, tail) = _done(_gsym(n.sym), tail)

_const(x::Union{Number,AbstractString,Bool,Char,Nothing}) = x
_const(x) = QuoteNode(x)

# Em tail dentro de um laço/fn, o valor precisa ser entregue; fora, é o próprio valor.
_done(v, tail::Union{Nothing,Target}) = tail === nothing ? v : tail.finish(v)

function _emit(n::Def, tail)
    s = _gsym(n.sym)
    decl = n.init === nothing ? Expr(:global, s) :
        Expr(:global, Expr(:(=), s, _emit(n.init, nothing)))
    _done(Expr(:block, decl, QuoteNode(n.sym)), tail)
end

function _emit(n::SetVar, tail)
    v = _tmp("set")
    s = _gsym(n.sym)
    _done(Expr(:block, Expr(:(=), v, _emit(n.value, nothing)),
               Expr(:global, Expr(:(=), s, v)), v), tail)
end

function _emit(n::If, tail)
    test = Expr(:call, truthy, _emit(n.test, nothing))
    Expr(:if, test, _emit(n.then, tail), _emit(n.else_, tail))
end

function _emit(n::Do, tail)
    stmts = Any[_emit(x, nothing) for x in n.body[1:end-1]]
    push!(stmts, _emit(n.body[end], tail))
    Expr(:block, stmts...)
end

function _emit(n::Let, tail)
    binds = [Expr(:(=), _lsym(b), _emit(i, nothing)) for (b, i) in n.bindings]
    body = _emit(n.body, tail)
    isempty(binds) ? Expr(:let, Expr(:block), body) :
        Expr(:let, length(binds) == 1 ? binds[1] : Expr(:block, binds...), body)
end

function _emit(n::Recur, tail)
    tail isa Target || error("recur sem alvo (analyzer deveria ter rejeitado)")
    tail.used = true
    args = Any[_emit(a, nothing) for a in n.args]
    isempty(args) && return Expr(:continue)
    Expr(:block,
         Expr(:(=), Expr(:tuple, tail.tmps...), Expr(:tuple, args...)),
         Expr(:continue))
end

_emit(n::VectorNode, tail) = _done(Expr(:call, vector, [_emit(x, nothing) for x in n.items]...), tail)
_emit(n::SetNode, tail) = _done(Expr(:call, hashset, [_emit(x, nothing) for x in n.items]...), tail)
function _emit(n::MapNode, tail)
    kvs = Any[]
    for (k, v) in zip(n.keys, n.vals)
        push!(kvs, _emit(k, nothing), _emit(v, nothing))
    end
    _done(Expr(:call, hashmap, kvs...), tail)
end

_emit(n::Invoke, tail) =
    _done(Expr(:call, _emit(n.f, nothing), [_emit(a, nothing) for a in n.args]...), tail)

# Corpo com alvo de recur. `binds` são as variáveis do corpo e `tmps` as variáveis
# mutáveis do laço (já com os valores iniciais). Devolve (código, usa_laço): com
# recur o código é um `while true`, que termina via `finish`; sem, é o corpo direto.
function _with_target(body::Node, binds, finish, tmps)
    tgt = Target(finish, tmps, false)
    inner = _emit(body, tgt)
    tgt.used || return _emit(body, nothing), false
    shadow = Expr(:block, [Expr(:(=), _lsym(b), t) for (b, t) in zip(binds, tmps)]...)
    Expr(:while, true, Expr(:let, shadow, inner)), true
end

_copy_to_tmps(binds, tmps) = Any[Expr(:(=), t, _lsym(b)) for (b, t) in zip(binds, tmps)]

function _emit(n::Loop, tail)
    binds = Binding[b for (b, _) in n.bindings]
    tmps = [_tmp(b.name.name) for b in binds]
    res = _tmp("res")
    # inits sequenciais: o init de um binding pode ver os anteriores
    inits = Expr(:block, [Expr(:(=), _lsym(b), _emit(i, nothing)) for (b, i) in n.bindings]...)
    code, used = _with_target(n.body, binds,
                              v -> Expr(:block, Expr(:(=), res, v), Expr(:break)), tmps)
    body = used ? Expr(:block, Expr(:local, res), _copy_to_tmps(binds, tmps)..., code, res) : code
    _done(Expr(:let, inits, body), tail)
end

function _emit_method(fname::Symbol, m::FnMethod)
    allb = m.rest === nothing ? m.params : [m.params; m.rest]
    argsyms = Any[_lsym(p) for p in m.params]
    pre = Any[]
    if m.rest !== nothing
        r = _tmp("rest")
        push!(argsyms, Expr(:..., r))
        push!(pre, Expr(:(=), _lsym(m.rest), Expr(:call, _rest_seq, r)))
    end
    tmps = [_tmp(b.name.name) for b in allb]
    code, used = _with_target(m.body, allb, v -> Expr(:return, v), tmps)
    used && append!(pre, _copy_to_tmps(allb, tmps))
    Expr(:function, Expr(:call, fname, argsyms...), Expr(:block, pre..., code))
end

function _emit(n::Fn, tail)
    fname = n.name === nothing ? _tmp("fn") : _lsym(n.name)
    defs = Any[_emit_method(fname, m) for m in n.methods]
    _done(Expr(:let, Expr(:block), Expr(:block, Expr(:local, fname), defs..., fname)), tail)
end

# ---- eval -------------------------------------------------------------------

"Módulo vazio (sem Base) para avaliar código Clojure."
new_namespace(name::Symbol=:user) = Module(name, false)

"""
    eval_form(form, mod=new_namespace(), env=Env()) -> valor

Analisa, emite e avalia uma forma lida em `mod`. Globais definidos por `def`
em `mod` são reconhecidos pelo analyzer via `env`.
"""
function eval_form(form, mod::Module=new_namespace(), env::Env=Env())
    env.mod[] === nothing && (env.mod[] = mod)
    Core.eval(mod, emit(analyze(form, env)))
end

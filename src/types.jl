# CL type specifiers -> Julia types (Expr/Symbol), and declarations
# (declare (type T x...)). Used by the, declare, x::T and by the compiler.
#
# Closed table of CL names; capitalized symbols (Int, Vector, Float64) and
# Mod:Type pass through; (Vector T) becomes Vector{T}. An unknown specifier
# produces a warning (not an error) and becomes Any.

const TYPE_TABLE = Dict{Symbol,Any}(
    :t => :Any, :null => :Nothing, :fixnum => :Int, :integer => :Integer,
    :bignum => :BigInt, :real => :Real, :number => :Number, :rational => :Rational,
    :ratio => :Rational, :float => :AbstractFloat, :double_float => :Float64,
    :single_float => :Float32, :short_float => :Float32, :long_float => :Float64,
    :string => :String, :character => :Char, :symbol => :Symbol, :keyword => :Symbol,
    :boolean => :Bool, :complex => :Complex, :function => :Function,
    :hash_table => :Dict, :vector => :Vector, :array => :Array,
    :simple_vector => :(Vector{Any}), :unsigned_byte => :UInt)

# Declarations that are not type declarations: accepted and ignored.
const NON_TYPE_DECLS = Set{Symbol}([:ignore, :ignorable, :optimize, :special, :inline,
    :notinline, :ftype, :dynamic_extent, :declaration])

_type_warn(spec) = (@warn "unknown type specifier: $(print_str(spec)); using Any"; :Any)

# CL type names (kebab) -> table key.
_type_key(s::Symbol) = (k = kebab_to_snake(s); haskey(TYPE_TABLE, k) ? k : nothing)

_is_dim(x) = x === Symbol("*") || x isa Integer

"""
    julia_type(spec) -> Symbol | Expr

Translates a CL type specifier into a Julia type (as an Expr).
"""
function julia_type(spec)
    if spec isa Symbol
        k = _type_key(spec)
        k === nothing || return TYPE_TABLE[k]
        haskey(STRUCT_TYPES, kebab_to_snake(spec)) && return STRUCT_TYPES[kebab_to_snake(spec)]
        str = String(spec)
        isuppercase(first(str)) && return kebab_to_snake(spec)
        return _type_warn(spec)
    elseif spec === nothing
        return :Nothing
    elseif spec === true || spec === :t
        return :Any
    elseif spec isa Expr && spec.head === :.   # Mod:Tipo
        return Expr(:., spec.args[1], spec.args[2])
    elseif _islist(spec) && !isempty(spec.args) && spec.args[1] isa Symbol
        h, args = spec.args[1], spec.args[2:end]
        k = _type_key(h)
        if k === :vector && length(args) in (1, 2)
            return Expr(:curly, :Vector, julia_type(args[1]))
        elseif k === :array || h === Symbol("simple-array")
            isempty(args) && return :Array
            et = args[1] === Symbol("*") ? :Any : julia_type(args[1])
            dims = length(args) < 2 || args[2] === Symbol("*") ? nothing :
                   args[2] isa Integer ? args[2] :
                   _islist(args[2]) && all(_is_dim, args[2].args) ? length(args[2].args) :
                   (return _type_warn(spec))
            dims === nothing && return Expr(:curly, :Array, et)
            return dims == 1 ? Expr(:curly, :Vector, et) : dims == 2 ? Expr(:curly, :Matrix, et) :
                   Expr(:curly, :Array, et, dims)
        elseif k === :complex && length(args) == 1
            return Expr(:curly, :Complex, julia_type(args[1]))
        elseif k === :integer && length(args) in (1, 2)   # (integer lo hi)
            return :Integer
        elseif h === :or && !isempty(args)
            return Expr(:curly, :Union, map(julia_type, args)...)
        elseif k === nothing && isuppercase(first(String(h)))   # (Vector Float64)
            return Expr(:curly, kebab_to_snake(h), map(julia_type, args)...)
        end
    end
    _type_warn(spec)
end

"""
    parse_declarations(forms) -> (decls::Dict{Symbol,Any}, rest)

Splits the leading `(declare ...)` forms off `forms`. `decls` maps the (snake_case) name
of each variable to the Julia type declared by `(type T x...)` or `(T x...)`.
"""
function parse_declarations(forms)
    decls = Dict{Symbol,Any}()
    i = 1
    while i <= length(forms) && _islist(forms[i]) && _head(forms[i]) === :declare
        for d in forms[i].args[2:end]
            _islist(d) && !isempty(d.args) && d.args[1] isa Symbol ||
                throw(CompileError("declare: invalid declaration $(print_str(d))"))
            h, rest = d.args[1], d.args[2:end]
            kebab_to_snake(h) in NON_TYPE_DECLS && continue
            if h === :type
                isempty(rest) && throw(CompileError("declare: (type T var...) without a type"))
                T, vars = julia_type(rest[1]), rest[2:end]
            else
                T, vars = julia_type(h), rest
            end
            for v in vars
                v isa Symbol || throw(CompileError("declare: invalid variable $(print_str(v))"))
                decls[kebab_to_snake(v)] = T
            end
        end
        i += 1
    end
    decls, forms[i:end]
end

# ---- defstruct: registry of the defined types and accessors -------------------

# Lisp name (snake) -> Julia type name (CamelCase); used by julia_type
# to accept (x::ponto) / (the ponto x) in addition to Ponto.
const STRUCT_TYPES = Dict{Symbol,Symbol}()
# accessor (snake) -> (field, mutable?); used by setf.
const STRUCT_ACCESSORS = Dict{Symbol,Tuple{Symbol,Bool}}()
# (module, type) -> signature, to reject an incompatible redefinition.
const STRUCT_SIGS = Dict{Tuple{Module,Symbol},Any}()

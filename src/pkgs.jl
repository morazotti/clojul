# Package management for the user's environment (lia--add, lia--rm, ...).
#
# The forms call these functions, never Pkg directly. They run on the user's
# environment (`user_env_dir()`), never on Lia's own: the active project is
# switched for the duration of the call and always restored.

const PKG_ID = Base.PkgId(Base.UUID("44cfe95a-1eb2-52ea-b672-e2afdf69b78f"), "Pkg")

# Pkg is a stdlib: loaded on demand, so Lia's Project.toml does not depend on it.
_pkg() = Base.require(PKG_ID)

"Runs `f(Pkg)` with the user's environment active; restores the previous project even on error."
function with_user_env(f)
    dir = user_env_dir()
    Pkg = _pkg()
    prev = Base.active_project()
    try
        Base.invokelatest(Pkg.activate, dir; io=devnull)
        Base.invokelatest(f, Pkg)
    finally
        if prev === nothing
            Base.invokelatest(Pkg.activate; io=devnull)
        else
            Base.invokelatest(Pkg.activate, prev; io=devnull)
        end
    end
end

_pkg_names(names) = String[n isa Symbol ? String(n) : String(n) for n in names]

# Lia's own dependencies win over the user's environment: warn when a package is one of them.
function _warn_lia_owns(names)
    deps = try
        get(Base.parsed_toml(joinpath(pkgdir(@__MODULE__), "Project.toml")), "deps", Dict())
    catch
        Dict()
    end
    for n in names
        haskey(deps, n) &&
            @warn "$n is also a dependency of Lia: Lia's version wins when it is loaded"
    end
end

function _spec(Pkg, name; url=nothing, rev=nothing, version=nothing, path=nothing)
    kw = Pair{Symbol,Any}[]
    name === nothing || push!(kw, :name => name)
    url === nothing || push!(kw, :url => String(url))
    rev === nothing || push!(kw, :rev => String(rev))
    path === nothing || push!(kw, :path => String(path))
    version === nothing || push!(kw, :version => String(version))
    Base.invokelatest(Pkg.PackageSpec; kw...)
end

"`lia--add`: adds packages (by name, or by :url/:rev/:version/:path) to the user's environment."
function pkg_add(names...; url=nothing, rev=nothing, version=nothing, path=nothing)
    ns = _pkg_names(names)
    isempty(ns) && url === nothing && path === nothing &&
        throw(ArgumentError("lia--add: package name expected"))
    (length(ns) > 1 && any(!isnothing, (url, rev, version, path))) &&
        throw(ArgumentError("lia--add: :url/:rev/:version/:path need a single package"))
    _warn_lia_owns(ns)
    with_user_env() do Pkg
        specs = isempty(ns) ? [_spec(Pkg, nothing; url, rev, version, path)] :
                [_spec(Pkg, n; url, rev, version, path) for n in ns]
        Base.invokelatest(Pkg.add, specs)
    end
    nothing
end

"`lia--rm`: removes packages from the user's environment."
function pkg_rm(names...)
    ns = _pkg_names(names)
    isempty(ns) && throw(ArgumentError("lia--rm: package name expected"))
    with_user_env(Pkg -> Base.invokelatest(Pkg.rm, ns))
    nothing
end

"`lia--status`: lists the packages of the user's environment only."
function pkg_status()
    with_user_env(Pkg -> Base.invokelatest(Pkg.status))
    nothing
end

"`lia--update`: updates all packages of the user's environment, or only the given ones."
function pkg_update(names...)
    ns = _pkg_names(names)
    with_user_env(Pkg -> Base.invokelatest(Pkg.update, ns))
    nothing
end

"`lia--instantiate`: installs what the user's Manifest.toml asks for."
function pkg_instantiate()
    with_user_env(Pkg -> Base.invokelatest(Pkg.instantiate))
    nothing
end

"`lia--resolve`: resolves the user's environment."
function pkg_resolve()
    with_user_env(Pkg -> Base.invokelatest(Pkg.resolve))
    nothing
end

"`lia--env`: prints and returns the directory of the user's environment."
function pkg_env()
    dir = user_env_dir()
    println(dir)
    dir
end

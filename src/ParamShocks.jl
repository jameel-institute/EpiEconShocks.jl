export ParameterShock

using NamedArrays

"""
    ParameterShock(parameter, selection, scale)

A multiplicative shock to a variable in `model.data`: the selected elements are
multiplied by `scale` (a GEMPACK shock of x% is `scale = 1 + x/100`).

# Fields
- `parameter::String`: name of the variable in `model.data`, e.g. `"γ_qintva"`, `"txs"`.
- `selection`: which elements to shock. Either
  - a `Tuple` with one entry per dimension of the variable, each entry a name,
    a vector of names, or `:` for the whole dimension, e.g. `(["manufac"], ["gbr"], :)`
    for `txs[comm, source, destination]`; or
  - the short form for 1- and 2-dimensional variables: `nothing` (all rows), a
    name, or a vector of row names. Columns are then the regions named in
    `scale` (if a `NamedArray`), otherwise all regions.
- `scale`: a number (same factor for every selected element), or an array with one
  entry per selected element. A `NamedArray` is matched to the selection by name;
  a plain array is matched by position (a plain vector runs along the first dimension).

Shocks are applied in order and multiply each other where they overlap.

# Examples
```julia
# UK manufacturing productivity doubles (GEMPACK: shock aoall("manufac","gbr") = 100)
ParameterShock("γ_qintva", (["manufac"], ["gbr"]), 2.0)

# Export tax power on UK manufactures sent to ROW up 10%
ParameterShock("txs", (["manufac"], ["gbr"], ["row"]), 1.1)

# UK population down 1%
ParameterShock("pop", (["gbr"],), 0.99)

# Short form, still supported for 1- and 2-dimensional variables
ParameterShock("qe", ["skilled labour", "unskilled labour"], 0.9)
```
"""
struct ParameterShock
    parameter::String
    selection::Union{Nothing, String, Vector{String}, Tuple}
    scale::Union{Real, AbstractArray}

    function ParameterShock(parameter, selection, scale)
        if any(scale .< 0.0)
            throw(ArgumentError("All values of scale must be >= 0.0, got $scale"))
        end
        if isa(selection, Vector{String}) && !isa(scale, Real) &&
           mod(length(scale), length(selection)) > 0
            throw(ArgumentError("`scale` must be a scalar or a multiple of `length(selection)`"))
        end
        new(parameter, selection, scale)
    end
end
export shock_gtap, ParameterShock, compare_gtaps

import GlobalTradeAnalysisProjectModelV7 as GTAP
using HeaderArrayFile
using NamedArrays

"""
    _apply_shocks!(data, fixed, shocks::Vector{ParameterShock})

Apply shocks in place to a copy of the model's `data` and closure `fixed`. For each
shock, check exogeneity (and the balance of any swap), update `fixed` for swaps,
then multiply the selected elements by the shock's `scale`.
"""
function _apply_shocks!(data, fixed, shocks::Vector{ParameterShock})
    used = vcat([shock.parameter for shock in shocks],
                [shock.swap_with[1] for shock in shocks if !isnothing(shock.swap_with)])
    repeated = unique(filter(p -> count(==(p), used) > 1, used))
    isempty(repeated) ||
        throw(ArgumentError("Each variable can appear only once per run (as a shocked variable or a swap partner); repeated: $(join(repeated, ", "))"))

    # One vector of names per dimension, from a selection tuple
    names_per_dim(t, sel, var) = begin
        length(sel) == ndims(t) ||
            throw(ArgumentError("`$var` has $(ndims(t)) dimensions but the selection has $(length(sel)) entries"))
        ntuple(d -> sel[d] isa Colon ? names(t, d) : sel[d] isa String ? [sel[d]] : collect(sel[d]), ndims(t))
    end

    # Selected elements that exist in the model (NaN marks elements removed from it)
    existing(var, sel) = begin
        haskey(data, var) || throw(ArgumentError("`$var` is not in the model data"))
        t = data[var]
        if t isa Real
            sel == () || throw(ArgumentError("`$var` has no dimensions: use selection ()"))
            return [()]
        end
        elems = sel isa Tuple ? vec(collect(Iterators.product(names_per_dim(t, sel, var)...))) : collect(sel)
        all(e -> length(e) == ndims(t), elems) ||
            throw(ArgumentError("Every element listed for `$var` needs $(ndims(t)) names"))
        filter(e -> !isnan(t[e...]), elems)
    end

    is_exogenous(var, e) = begin
        f = get(fixed, var, false)
        f isa Bool ? f : f[e...]
    end

    set_exogenous!(var, e, value) = begin
        t = data[var]
        if t isa Real
            fixed[var] = value
        else
            haskey(fixed, var) || (fixed[var] = NamedArray(falses(size(t)), Tuple(names(t))))
            fixed[var][e...] = value
        end
    end

    for shock in shocks
        var = shock.parameter
        targets = existing(var, shock.selection)

        if isnothing(shock.swap_with)
            all(e -> is_exogenous(var, e), targets) ||
                throw(ArgumentError("Some selected elements of `$var` are endogenous: give `swap_with` to make them exogenous"))
        else
            partner, partner_sel = shock.swap_with
            freed = existing(partner, partner_sel)
            any(e -> is_exogenous(var, e), targets) &&
                throw(ArgumentError("Some selected elements of `$var` are already exogenous: shock them without `swap_with`"))
            all(e -> is_exogenous(partner, e), freed) ||
                throw(ArgumentError("Some selected elements of `$partner` are already endogenous, so they cannot be swapped in"))
            length(targets) == length(freed) ||
                throw(ArgumentError("Unbalanced swap: $(length(targets)) elements of `$var` made exogenous but $(length(freed)) elements of `$partner` made endogenous"))
            foreach(e -> set_exogenous!(var, e, true), targets)
            foreach(e -> set_exogenous!(partner, e, false), freed)
        end

        target = data[var]
        scale = shock.scale
        if target isa Real
            scale isa Real ||
                throw(ArgumentError("`$var` has no dimensions: `scale` must be a number"))
            data[var] = target * scale
            continue
        end

        idx = names_per_dim(target, shock.selection, var)
        if scale isa NamedArray
            ndims(scale) == ndims(target) ||
                throw(ArgumentError("`scale` for `$var` needs $(ndims(target)) dimensions, got $(ndims(scale))"))
            for d in 1:ndims(target)
                Set(names(scale, d)) == Set(idx[d]) ||
                    throw(ArgumentError("`scale` names in dimension $d do not match the selection for `$var`: expected $(idx[d]), got $(names(scale, d))"))
            end
            scale = Array(scale[idx...])
        end
        target[idx...] .= target[idx...] .* scale
    end
end

"""
    shock_gtap(model::GTAP.model_container_struct, shocks::Vector{ParameterShock})

Apply parameter shocks to a GTAP economic model and compute a new equilibrium.

This function applies a vector of parameter shocks to a deep copy of the input model,
runs the GTAP model to compute the new equilibrium response, and returns the modified
model. The original model is left unchanged.

# Arguments
- `model::GTAP.model_container_struct`: A GTAP model container with initialized
    data, sets, and parameters
- `shocks::Vector{ParameterShock}`: Vector of parameter shocks to apply. Each shock
    scales a specified parameter value by a given scale factor.

# Returns
`GTAP.model_container_struct`: A modified copy of the input model containing:
- Updated data arrays reflecting the applied shocks
- Solved equilibrium values for endogenous variables (e.g., model.data["y"] for income)
- Original sets and parameters

To extract economic outcomes from the result, use `compare_gtaps(original_model, result_model)`
to get GDP changes, equivalent variation, and other comparisons.

# Example

```julia
# Apply a 50% reduction to skilled and unskilled labor
shocks = [ParameterShock("qe", ["skilled labor", "unskilled labor"], 0.5)]
shocked_model = shock_gtap(model, shocks)

# Compare with original to get economic outcomes
outcomes = compare_gtaps(model, shocked_model)
```
"""
function shock_gtap(model::GTAP.model_container_struct,
        shocks::Vector{ParameterShock}
)::GTAP.model_container_struct
    # make a copy of the model data; this will be modified in place later

    mod_copy = deepcopy(model)

    regions = mod_copy.sets["reg"]

    # prepare storage for results
    # NOTE: no real reason to use NamedArray other than user convenience IMO
    y = NamedArray(zeros(length(regions), 1), (regions, [1]))
    ev = NamedArray(zeros(length(regions), 1), (regions, [1]))

    # Apply all shocks to mod_copy data
    _apply_shocks!(mod_copy.data, mod_copy.fixed, shocks)

    # get new equilibrium - operates on mod copy
    GTAP.run_model!(mod_copy)

    return mod_copy
end

"""
    compare_gtaps(initial::GTAP.model_container_struct, current::GTAP.model_container_struct)

Compare baseline and shocked GTAP models to extract economic outcomes.

Computes changes in economic indicators between two model states by calculating:
1. Absolute income/GDP by region in the current (shocked) model
2. Equivalent variation (welfare change relative to baseline) by region
3. Proportional change in GDP by region between baseline and current equilibrium

# Arguments
- `initial::GTAP.model_container_struct`: Baseline model (typically the original or baseline equilibrium)
- `current::GTAP.model_container_struct`: Shocked or alternative model (typically the result of `shock_gtap`)

# Returns
A named tuple `(y, ev, delta_gdp)` containing:
- `y::NamedArray`: Absolute income/GDP by region in the current model
- `ev::NamedArray`: Equivalent variation (change in expenditure function) by region, measuring
    welfare change relative to the initial equilibrium
- `delta_gdp::NamedArray`: Proportional change in GDP by region, calculated as
    `(GDP_current / GDP_initial) - 1.0`

# Details
- `delta_gdp` is a proportional measure and can have negative values.
- All results are indexed by region names from the model's region set.

# Example

```julia
# Create a shocked model
labour_shock = ParameterShock("qe", ["skilled labour", "unskilled labour"], 0.9)
shocked_model = shock_gtap(baseline_model, [labour_shock])

# Compare to extract outcomes
outcomes = compare_gtaps(baseline_model, shocked_model)
println("GDP change by region: \", outcomes.delta_gdp)
println("Welfare change by region: \", outcomes.ev)
```
"""
function compare_gtaps(initial::GTAP.model_container_struct, current::GTAP.model_container_struct)
    regions = current.sets["reg"]

    # Prepare storage for results
    y = NamedArray(zeros(length(regions), 1), (regions, [1]))
    ev = NamedArray(zeros(length(regions), 1), (regions, [1]))

    # Save absolute income/GDP in current model
    y .= current.data["y"]  # GDP/income

    # Compare initial gdp with new equilibrium
    qgdp1 = GTAP.calculate_gdp(sets = current.sets, data0 = initial.data,
        data1 = current.data)
    qgdp0 = GTAP.calculate_gdp(sets = current.sets, data0 = initial.data,
        data1 = initial.data)
    delta_gdp = qgdp1 ./ qgdp0 .- 1.0

    # So-called equivalent variation (welfare change)
    ev .= GTAP.calculate_expenditure(
        sets = current.sets,
        data0 = initial.data,
        data1 = current.data,
        parameters = current.parameters
    ) .- initial.data["y"]

    return (y = y, ev = ev, delta_gdp = delta_gdp)
end

using LinearAlgebra: mul!

abstract type AbstractTimeIntegrationMethod end

"""
    RungeKuttaMethod(A, b, c=vec(sum(A, dims=2)))

Represent a Runge-Kutta method with Butcher coefficients `A`, `b`, and `c`.
If `c` is not provided, the usual "row sum" requirement of consistency with
autonomous problems is applied.

# Fields

- `A`: Stage-coefficient matrix.
- `b`: Final-update weights.
- `c`: Stage abscissae.

# Arguments

- `A`: Square matrix of stage coefficients.
- `b`: Final-update weights, one per stage.
- `c=vec(sum(A, dims=2))`: Stage abscissae, one per stage. The default uses row
  sums of `A`.

# Examples

```jldoctest
julia> rk = RungeKuttaMethod([0.0 0.0; 1.0 0.0], [0.5, 0.5]);

julia> rk.c
2-element Vector{Float64}:
 0.0
 1.0
```
"""
struct RungeKuttaMethod{T, MatT <: AbstractMatrix{T}, VecT <: AbstractVector{T}} <:
    AbstractTimeIntegrationMethod
    A::MatT
    b::VecT
    c::VecT
end

function RungeKuttaMethod(
        A::AbstractMatrix, b::AbstractVector,
        c::AbstractVector = vec(sum(A, dims = 2))
    )
    T = promote_type(eltype(A), eltype(b), eltype(c))
    _A = T.(A)
    _b = T.(b)
    _c = T.(c)
    return RungeKuttaMethod(_A, _b, _c)
end

Base.eltype(rk::RungeKuttaMethod{T}) where {T} = T

function Base.show(io::IO, rk::RungeKuttaMethod)
    print(io, "RungeKuttaMethod{", eltype(rk), "}")
    return if get(io, :compact, false)
        print(io, "(")
        show(io, rk.A)
        print(io, ", ")
        show(io, rk.b)
        print(io, ", ")
        show(io, rk.c)
        print(io, ")")
    else
        print(io, " with\nA: ")
        show(io, MIME"text/plain"(), rk.A)
        print(io, "\nb: ")
        show(io, MIME"text/plain"(), rk.b)
        print(io, "\nc: ")
        show(io, MIME"text/plain"(), rk.c)
        print(io, "\n")
    end
end

"""
    elementary_weight(t::RootedTree, rk::RungeKuttaMethod)
    elementary_weight(t::RootedTree, A::AbstractMatrix, b::AbstractVector, c::AbstractVector)

Compute the elementary weight Φ(`t`) of the [`RungeKuttaMethod`](@ref) `rk`
with Butcher coefficients `A, b, c` for a rooted tree `t`.

# Arguments

- `t::RootedTree`: Rooted tree whose weight is evaluated.
- `rk::RungeKuttaMethod`: Runge-Kutta coefficients used for the evaluation.
- `A`, `b`, `c`: Alternative coefficient arguments used by the compatibility
  method; they are passed to [`RungeKuttaMethod`](@ref).

# Returns

- `Number`: Elementary weight of `t` for the supplied method.

Reference: Section 312 of
- Butcher, John Charles.
  Numerical methods for ordinary differential equations.
  John Wiley & Sons, 2008.
"""
function elementary_weight(t::RootedTree, rk::RungeKuttaMethod)
    return dot(rk.b, derivative_weight(t, rk))
end

# TODO: Deprecate also this method?
function elementary_weight(
        t::RootedTree, A::AbstractMatrix, b::AbstractVector,
        c::AbstractVector
    )
    return elementary_weight(t, RungeKuttaMethod(A, b, c))
end

"""
    derivative_weight(t::RootedTree, rk::RungeKuttaMethod)

Compute the derivative weight (ΦᵢD)(`t`) of the [`RungeKuttaMethod`](@ref) `rk`
with Butcher coefficients `A, b, c` for the rooted tree `t`.

# Arguments

- `t::RootedTree`: Rooted tree whose derivative weight is evaluated.
- `rk::RungeKuttaMethod`: Runge-Kutta coefficients used for the evaluation.

# Returns

- `AbstractVector`: Derivative weight for each stage of `rk`.

Reference: Section 312 of
- Butcher, John Charles.
  Numerical methods for ordinary differential equations.
  John Wiley & Sons, 2008.
"""
function derivative_weight(t::RootedTree, rk::RungeKuttaMethod)
    return _generic_derivative_weight(t, rk)
end

function _generic_derivative_weight(t::RootedTree, rk::RungeKuttaMethod)
    A = rk.A
    c = rk.c

    # Initialize `result` with the identity element of pointwise multiplication `.*`
    result = zero(c) .+ one(eltype(c))

    # Iterate over all subtrees and update the `result` using recursion
    for subtree in SubtreeIterator(t)
        tmp = A * _generic_derivative_weight(subtree, rk)
        result = result .* tmp
    end

    return result
end

const DenseWeightNumber = Union{Float32, Float64, Rational{Int}}

function derivative_weight(
        t::RootedTree, rk::RungeKuttaMethod{T, Matrix{T}, Vector{T}}
    ) where {T <: DenseWeightNumber}
    stages = length(rk.c)
    size(rk.A) == (stages, stages) ||
        return _generic_derivative_weight(t, rk)
    return dense_derivative_weight(t, rk, stages)
end

weight_matrix(rk::RungeKuttaMethod, subtree) = rk.A

function dense_derivative_weight(t, method, stages)
    T = eltype(method)
    result = Vector{T}(undef, stages)
    order(t) <= 1 && return fill!(result, one(T))
    scratch = Matrix{T}(undef, stages, order(t))
    return dense_derivative_weight!(result, scratch, 2, t, method)
end

function dense_derivative_weight!(result, scratch, column, t, method)
    fill!(result, one(eltype(result)))
    for subtree in SubtreeIterator(t)
        child = view(scratch, :, column)
        dense_derivative_weight!(child, scratch, column + 1, subtree, method)
        tmp = view(scratch, :, 1)
        mul!(tmp, weight_matrix(method, subtree), child)
        result .*= tmp
    end
    return result
end

# TODO: Deprecations introduced in v2
@deprecate derivative_weight(t::RootedTree, A, b, c) derivative_weight(
    t,
    RungeKuttaMethod(
        A,
        b,
        c
    )
)

"""
    residual_order_condition(t::RootedTree, rk::RungeKuttaMethod)

The residual of the order condition
  `(Φ(t) - 1/γ(t)) / σ(t)`
with [`elementary_weight`](@ref) `Φ(t)`, [`density`](@ref) `γ(t)`, and
[`symmetry`](@ref) `σ(t)` of the [`RungeKuttaMethod`](@ref) `rk` with Butcher
coefficients `A, b, c` for the rooted tree `t`.

# Arguments

- `t::RootedTree`: Rooted tree whose order condition is evaluated.
- `rk::RungeKuttaMethod`: Runge-Kutta coefficients used for the evaluation.

# Returns

- `Number`: Residual of the order condition for `t`.

Reference: Section 315 of
- Butcher, John Charles.
  Numerical methods for ordinary differential equations.
  John Wiley & Sons, 2008.
"""
function residual_order_condition(t::RootedTree, rk::RungeKuttaMethod)
    ew = elementary_weight(t, rk)
    T = typeof(ew)
    invγ = 1 // γ(t)
    invσ = 1 // σ(t)

    return (ew - invγ) * invσ
end

# TODO: Deprecations introduced in v2
@deprecate residual_order_condition(t::RootedTree, A, b, c) residual_order_condition(
    t,
    RungeKuttaMethod(
        A,
        b,
        c
    )
)

"""
    AdditiveRungeKuttaMethod(rks)
    AdditiveRungeKuttaMethod(As, bs, cs=map(A -> vec(sum(A, dims=2)), As))

Represent an additive Runge-Kutta method with collections of Butcher
coefficients `As`, `bs`, and `cs`. Alternatively, you can pass a collection of
[`RungeKuttaMethod`](@ref)s to the constructor.
If the `cs` are not provided, the usual "row sum" requirement of consistency
with autonomous problems is applied.

# Fields

- `rks`: The Runge-Kutta method for each additive component.

# Arguments

- `rks`: A collection of [`RungeKuttaMethod`](@ref)s. Coefficients are promoted
  to a shared element type.
- `As`: A collection of stage-coefficient matrices.
- `bs`: A collection of final-update-weight vectors.
- `cs=map(A -> vec(sum(A, dims=2)), As)`: A collection of stage-abscissa
  vectors; defaults to the row sums of the corresponding matrices.

An additive Runge-Kutta method applied to the ODE problem
```math
  u'(t) = \\sum_\\nu f^\\nu(t, u(t))
```
has the form
```math
\\begin{aligned}
  y^i &= u^n + \\Delta t \\sum_\\nu \\sum_j a^\\nu_{i,j} f^\\nu(t^n + c_j \\Delta t, y^j), \\\\
  u^{n+1} &= u^n + \\Delta t \\sum_\\nu \\sum_i b^\\nu_{i} f^\\nu(t^n + c_i \\Delta t, y^i).
\\end{aligned}
```

In particular, additive Runge-Kutta methods are a superset of partitioned RK
methods, which are applied to partitioned problems of the form
```math
  (u^1)'(t) = f^1(t, u^1, u^2),
  \\quad
  (u^2)'(t) = f^2(t, u^1, u^2).
```

# Examples

```jldoctest
julia> ark = AdditiveRungeKuttaMethod(
           [[0.0;;], [1.0;;]], [[1.0], [1.0]]);

julia> length(ark.rks)
2
```

# References

- A. L. Araujo, A. Murua, and J. M. Sanz-Serna.
  "Symplectic Methods Based on Decompositions".
  SIAM Journal on Numerical Analysis 34.5 (1997): 1926-1947.
  [DOI: 10.1137/S0036142995292128](https://doi.org/10.1137/S0036142995292128)
"""
struct AdditiveRungeKuttaMethod{T, RKs <: AbstractVector{<:RungeKuttaMethod{T}}} <:
    AbstractTimeIntegrationMethod
    rks::RKs
end

function AdditiveRungeKuttaMethod(rks) # if not all RK methods use the same eltype
    T = mapreduce(eltype, promote_type, rks)
    As = map(rk -> T.(rk.A), rks)
    bs = map(rk -> T.(rk.b), rks)
    cs = map(rk -> T.(rk.c), rks)
    return AdditiveRungeKuttaMethod(As, bs, cs)
end

function AdditiveRungeKuttaMethod(As, bs, cs = map(A -> vec(sum(A, dims = 2)), As))
    rks = map(RungeKuttaMethod, As, bs, cs)
    return AdditiveRungeKuttaMethod(rks)
end

Base.eltype(ark::AdditiveRungeKuttaMethod{T}) where {T} = T

function Base.show(io::IO, ark::AdditiveRungeKuttaMethod)
    print(io, "AdditiveRungeKuttaMethod{", eltype(ark), "} with methods\n")
    for (idx, rk) in enumerate(ark.rks)
        print(io, idx, ". ")
        show(io, rk)
    end
    return
end

# Colored trees are used for order conditions of additive Runge-Kutta methods.
# The function `color_to_index` maps a color to a one-based index of ARK
# coefficients.
# This is considered to be an internal interface but stable across minor/patch
# releases.
color_to_index(color::Integer) = Int(color)
color_to_index(color::Bool) = 1 + color

"""
    elementary_weight(t::ColoredRootedTree, ark::AdditiveRungeKuttaMethod)

Compute the elementary weight Φ(`t`) of the [`AdditiveRungeKuttaMethod`](@ref)
`ark` for a colored rooted tree `t`.

# Arguments

- `t::ColoredRootedTree`: Colored rooted tree whose weight is evaluated.
- `ark::AdditiveRungeKuttaMethod`: Additive Runge-Kutta coefficients used for
  the evaluation.

# Returns

- `Number`: Elementary weight of `t` for `ark`.

# References

- A. L. Araujo, A. Murua, and J. M. Sanz-Serna.
  "Symplectic Methods Based on Decompositions".
  SIAM Journal on Numerical Analysis 34.5 (1997): 1926–1947.
  [DOI: 10.1137/S0036142995292128](https://doi.org/10.1137/S0036142995292128)
- Butcher, John Charles.
  Numerical methods for ordinary differential equations.
  John Wiley & Sons, 2008.
  Section 312
"""
function elementary_weight(t::ColoredRootedTree, ark::AdditiveRungeKuttaMethod)
    # TODO: Check number of RK methods in `ark`?
    if isempty(t)
        return one(eltype(first(ark.rks).c))
    else
        color = first(t.color_sequence)
        dot(ark.rks[color_to_index(color)].b, derivative_weight(t, ark))
    end
end

"""
    derivative_weight(t::ColoredRootedTree, ark::AdditiveRungeKuttaMethod)

Compute the derivative weight (ΦᵢD)(`t`) of the [`AdditiveRungeKuttaMethod`](@ref)
`ark` for the colored rooted tree `t`.

# Arguments

- `t::ColoredRootedTree`: Colored rooted tree whose derivative weight is
  evaluated.
- `ark::AdditiveRungeKuttaMethod`: Additive Runge-Kutta coefficients used for
  the evaluation.

# Returns

- `AbstractVector`: Derivative weight for each stage of `ark`.

# References

- A. L. Araujo, A. Murua, and J. M. Sanz-Serna.
  "Symplectic Methods Based on Decompositions".
  SIAM Journal on Numerical Analysis 34.5 (1997): 1926–1947.
  [DOI: 10.1137/S0036142995292128](https://doi.org/10.1137/S0036142995292128)
- Butcher, John Charles.
  Numerical methods for ordinary differential equations.
  John Wiley & Sons, 2008.
  Section 312
"""
function derivative_weight(t::ColoredRootedTree, ark::AdditiveRungeKuttaMethod)
    return _generic_derivative_weight(t, ark)
end

function _generic_derivative_weight(t::ColoredRootedTree, ark::AdditiveRungeKuttaMethod)
    # Initialize `result` with the identity element of pointwise multiplication `.*`
    c = first(ark.rks).c
    result = zero(c) .+ one(eltype(c))

    # Iterate over all subtrees and update the `result` using recursion
    for subtree in SubtreeIterator(t)
        A = ark.rks[color_to_index(first(subtree.color_sequence))].A
        tmp = A * _generic_derivative_weight(subtree, ark)
        result = result .* tmp
    end

    return result
end

function derivative_weight(
        t::ColoredRootedTree,
        ark::AdditiveRungeKuttaMethod{T, Vector{RungeKuttaMethod{T, Matrix{T}, Vector{T}}}}
    ) where {T <: DenseWeightNumber}
    stages = length(first(ark.rks).c)
    all(rk -> size(rk.A) == (stages, stages), ark.rks) ||
        return _generic_derivative_weight(t, ark)
    return dense_derivative_weight(t, ark, stages)
end

function weight_matrix(ark::AdditiveRungeKuttaMethod, subtree)
    return ark.rks[color_to_index(first(subtree.color_sequence))].A
end

"""
    residual_order_condition(t::ColoredRootedTree, ark::AdditiveRungeKuttaMethod)

The residual of the order condition
  `(Φ(t) - 1/γ(t)) / σ(t)`
with [`elementary_weight`](@ref) `Φ(t)`, [`density`](@ref) `γ(t)`, and
[`symmetry`](@ref) `σ(t)` of the [`AdditiveRungeKuttaMethod`](@ref) `ark`
for the colored rooted tree `t`.

# Arguments

- `t::ColoredRootedTree`: Colored rooted tree whose order condition is evaluated.
- `ark::AdditiveRungeKuttaMethod`: Additive Runge-Kutta coefficients used for
  the evaluation.

# Returns

- `Number`: Residual of the order condition for `t`.

# References

- A. L. Araujo, A. Murua, and J. M. Sanz-Serna.
  "Symplectic Methods Based on Decompositions".
  SIAM Journal on Numerical Analysis 34.5 (1997): 1926–1947.
  [DOI: 10.1137/S0036142995292128](https://doi.org/10.1137/S0036142995292128)
- Butcher, John Charles.
  Numerical methods for ordinary differential equations.
  John Wiley & Sons, 2008.
  Section 312
"""
function residual_order_condition(t::ColoredRootedTree, ark::AdditiveRungeKuttaMethod)
    ew = elementary_weight(t, ark)
    T = typeof(ew)

    return (ew - one(T) / γ(t)) / σ(t)
end

"""
    RosenbrockMethod(γ, A, b, c=vec(sum(A, dims=2)))

Represent a Rosenbrock (or Rosenbrock-Wanner, ROW) method with
coefficients `γ`, `A`, `b`, and `c`.
If `c` is not provided, the usual "row sum" requirement of consistency with
autonomous problems is applied.

# Fields

- `γ`: Rosenbrock coupling matrix.
- `A`: Stage-coefficient matrix.
- `b`: Final-update weights.
- `c`: Stage abscissae.

# Arguments

- `γ`: Rosenbrock coupling matrix.
- `A`: Square stage-coefficient matrix.
- `b`: Final-update weights, one per stage.
- `c=vec(sum(A, dims=2))`: Stage abscissae, one per stage. The default uses row
  sums of `A`.

# Examples

```jldoctest
julia> ros = RosenbrockMethod([1.0;;], [0.0;;], [1.0]);

julia> ros.c
1-element Vector{Float64}:
 0.0
```

# Reference

- Ernst Hairer, Gerhard Wanner.
  Solving ordinary differential equations II: Stiff and differential-algebraic problems.
  Springer, 2010.
  Section IV.7
"""
struct RosenbrockMethod{T, MatT <: AbstractMatrix{T}, VecT <: AbstractVector{T}} <:
    AbstractTimeIntegrationMethod
    γ::MatT
    A::MatT
    b::VecT
    c::VecT
end

function RosenbrockMethod(
        γ::AbstractMatrix, A::AbstractMatrix,
        b::AbstractVector,
        c::AbstractVector = vec(sum(A, dims = 2))
    )
    T = promote_type(eltype(γ), eltype(A), eltype(b), eltype(c))
    _γ = T.(γ)
    _A = T.(A)
    _b = T.(b)
    _c = T.(c)
    return RosenbrockMethod(_γ, _A, _b, _c)
end

Base.eltype(ros::RosenbrockMethod{T}) where {T} = T

function Base.show(io::IO, ros::RosenbrockMethod)
    print(io, "RosenbrockMethod{", eltype(ros), "}")
    return if get(io, :compact, false)
        print(io, "(")
        show(io, ros.γ)
        print(io, ", ")
        show(io, ros.A)
        print(io, ", ")
        show(io, ros.b)
        print(io, ", ")
        show(io, ros.c)
        print(io, ")")
    else
        print(io, " with\nγ: ")
        show(io, MIME"text/plain"(), ros.γ)
        print(io, "\nA: ")
        show(io, MIME"text/plain"(), ros.A)
        print(io, "\nb: ")
        show(io, MIME"text/plain"(), ros.b)
        print(io, "\nc: ")
        show(io, MIME"text/plain"(), ros.c)
        print(io, "\n")
    end
end

"""
    elementary_weight(t::RootedTree, ros::RosenbrockMethod)

Compute the elementary weight Φ(`t`) of the [`RosenbrockMethod`](@ref) `ros`
for a rooted tree `t`.

# Arguments

- `t::RootedTree`: Rooted tree whose weight is evaluated.
- `ros::RosenbrockMethod`: Rosenbrock coefficients used for the evaluation.

# Returns

- `Number`: Elementary weight of `t` for `ros`.
"""
function elementary_weight(t::RootedTree, ros::RosenbrockMethod)
    return dot(ros.b, derivative_weight(t, ros))
end

"""
    derivative_weight(t::RootedTree, ros::RosenbrockMethod)

Compute the derivative weight (ΦᵢD)(`t`) of the [`RosenbrockMethod`](@ref) `ros`
for the rooted tree `t`.

# Arguments

- `t::RootedTree`: Rooted tree whose derivative weight is evaluated.
- `ros::RosenbrockMethod`: Rosenbrock coefficients used for the evaluation.

# Returns

- `AbstractVector`: Derivative weight for each stage of `ros`.
"""
function derivative_weight(t::RootedTree, ros::RosenbrockMethod)
    γ = ros.γ
    A = ros.A
    c = ros.c

    # Initialize `result` with the identity element of pointwise multiplication `.*`
    result = zero(c) .+ one(eltype(c))

    # Count the number of subtrees to decide which matrix to use for multiplications
    num_subtrees = 0
    for subtree in SubtreeIterator(t)
        num_subtrees += 1
    end
    if num_subtrees == 1
        matrix = A + γ
    else
        matrix = A
    end

    # Iterate over all subtrees and update the `result` using recursion
    for subtree in SubtreeIterator(t)
        tmp = matrix * derivative_weight(subtree, ros)
        result = result .* tmp
    end

    return result
end

"""
    residual_order_condition(t::RootedTree, ros::RosenbrockMethod)

The residual of the order condition
  `(Φ(t) - 1/γ(t)) / σ(t)`
with [`elementary_weight`](@ref) `Φ(t)`, [`density`](@ref) `γ(t)`, and
[`symmetry`](@ref) `σ(t)` of the [`RosenbrockMethod`](@ref) `ros`
for the rooted tree `t`.

# Arguments

- `t::RootedTree`: Rooted tree whose order condition is evaluated.
- `ros::RosenbrockMethod`: Rosenbrock coefficients used for the evaluation.

# Returns

- `Number`: Residual of the order condition for `t`.

# Reference

- Ernst Hairer, Gerhard Wanner.
  Solving ordinary differential equations II: Stiff and differential-algebraic problems.
  Springer, 2010.
  Section IV.7
"""
function residual_order_condition(t::RootedTree, ros::RosenbrockMethod)
    ew = elementary_weight(t, ros)
    T = typeof(ew)

    return (ew - one(T) / γ(t)) / σ(t)
end

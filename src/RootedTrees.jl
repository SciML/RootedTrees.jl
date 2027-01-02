"""
    RootedTrees

Construct rooted and colored rooted trees, enumerate their combinatorial
structures, and evaluate order conditions for time-integration methods.
"""
module RootedTrees

using LinearAlgebra: dot, mul!

using LaTeXStrings: LaTeXStrings, latexstring

using Latexify: Latexify
using PrecompileTools: @compile_workload, @setup_workload
using Preferences: @set_preferences!, @load_preference
using RecipesBase: RecipesBase

export RootedTree, rootedtree, rootedtree!, RootedTreeIterator,
    ColoredRootedTree, BicoloredRootedTree, BicoloredRootedTreeIterator

export butcher_representation, elementary_differential_latexstring,
    elementary_weight_latexstring, elementary_differential

export α, β, γ, density, σ, symmetry, order, root_color

export butcher_product!

export residual_order_condition, elementary_weight, derivative_weight

export count_trees

export subtrees, SubtreeIterator

export partition_forest,
    PartitionForestIterator,
    partition_skeleton,
    all_partitions, PartitionIterator

export all_splittings, SplittingIterator

export RungeKuttaMethod, AdditiveRungeKuttaMethod, RosenbrockMethod
export ARKTreeIterator, NPRKTreeIterator, is_multi_colored, is_color_branching,
    elementary_weight_nprk2, residual_nprk2

abstract type AbstractRootedTree end

"""
    RootedTree(level_sequence, is_canonical::Bool=false)

Represent a rooted tree using its level sequence.

# Fields

- `level_sequence`: Integer level of every node in depth-first order. The first
  entry is the root level; every later entry must be larger than the root level
  and at most one greater than its predecessor.
- `iscanonical`: Whether `level_sequence` is already in the package's canonical
  ordering. Call [`rootedtree`](@ref) when this invariant is not known.

# Arguments

- `level_sequence`: An integer vector that stores the tree representation.
- `is_canonical=false`: Whether the caller guarantees canonical ordering.

!!! warning
    This is a low-overhead and unsafe constructor. Please consider calling
    [`rootedtree`](@ref) instead.

# Examples

```jldoctest
julia> t = rootedtree([1, 2, 2]);

julia> t.level_sequence
3-element Vector{Int64}:
 1
 2
 2
```

# References

- Terry Beyer and Sandra Mitchell Hedetniemi.
  "Constant time generation of rooted trees".
  SIAM Journal on Computing 9.4 (1980): 706-712.
  [DOI: 10.1137/0209055](https://doi.org/10.1137/0209055)
"""
struct RootedTree{T <: Integer, V <: AbstractVector{T}} <: AbstractRootedTree
    level_sequence::V
    iscanonical::Bool

    function RootedTree(
            level_sequence::V,
            iscanonical::Bool = false
        ) where {
            T <: Integer,
            V <: AbstractVector{T},
        }
        return new{T, V}(level_sequence, iscanonical)
    end
end

"""
    rootedtree(level_sequence)

Construct a canonical [`RootedTree`](@ref) object from a `level_sequence`, i.e.,
a vector of integers representing the levels of each node of the tree.

# Arguments

- `level_sequence`: An integer vector satisfying the rooted-tree level-sequence
  rules. The input is not mutated.

# Returns

- `RootedTree`: Canonical rooted tree backed by a copy of `level_sequence`.

# Throws

- `ArgumentError`: If `level_sequence` is not a valid rooted-tree level
  sequence.

# Examples

```jldoctest
julia> rootedtree([1, 2, 3, 2]) |> butcher_representation
"[[τ]τ]"
```

# References

- Terry Beyer and Sandra Mitchell Hedetniemi.
  "Constant time generation of rooted trees".
  SIAM Journal on Computing 9.4 (1980): 706-712.
  [DOI: 10.1137/0209055](https://doi.org/10.1137/0209055)
"""
function rootedtree(level_sequence::AbstractVector)
    if !(level_sequence_is_valid(level_sequence))
        throw(ArgumentError("The level sequence $level_sequence does not represent a rooted tree."))
    end

    return canonical_representation(RootedTree(level_sequence))
end

# check whether the level sequence represents a rooted tree
@inline function level_sequence_is_valid(level_sequence)
    if isempty(level_sequence)
        return true
    end

    root = first(level_sequence)
    prev = root
    for level in view(
            level_sequence,
            (firstindex(level_sequence) + 1):lastindex(level_sequence)
        )
        if (level <= root) || (level > prev + 1)
            return false
        end
        prev = level
    end

    return true
end

"""
    rootedtree!(level_sequence)

Construct a canonical [`RootedTree`](@ref) object from a `level_sequence` which
may be modified in this process. See also [`rootedtree`](@ref).

# Arguments

- `level_sequence`: A mutable integer vector satisfying the rooted-tree
  level-sequence rules. Its contents may be reordered in place.

# Returns

- `RootedTree`: Canonical rooted tree backed by `level_sequence`.

!!! warning
    This may modify the `level_sequence` and further modifications of the
    `level_sequence` may invalidate the rooted tree returned by this function.
    Please consider calling [`rootedtree`](@ref) instead.

# References

- Terry Beyer and Sandra Mitchell Hedetniemi.
  "Constant time generation of rooted trees".
  SIAM Journal on Computing 9.4 (1980): 706-712.
  [DOI: 10.1137/0209055](https://doi.org/10.1137/0209055)
"""
function rootedtree!(level_sequence::AbstractVector)
    return canonical_representation!(RootedTree(level_sequence))
end

iscanonical(t::RootedTree) = t.iscanonical

Base.copy(t::RootedTree) = RootedTree(copy(t.level_sequence), t.iscanonical)
Base.similar(t::RootedTree) = RootedTree(similar(t.level_sequence), true)
Base.isempty(t::RootedTree) = isempty(t.level_sequence)
Base.empty(t::RootedTree) = RootedTree(empty(t.level_sequence), iscanonical(t))

@inline function Base.copy!(t_dst::RootedTree, t_src::RootedTree)
    copy!(t_dst.level_sequence, t_src.level_sequence)
    return t_dst
end

"""
    unsafe_deleteat!(t::AbstractRootedTree, i)

Delete the node `i` from the rooted tree `t`. This is an unsafe operation
since the rooted tree will not necessarily be in canonical representation
afterwards, even if the corresponding flag of `t` is set. Use with caution!

!!! warning "Internal interface"
    This function is considered to be an internal implementation detail and
    will not necessarily be stable.
"""
@inline function unsafe_deleteat!(t::RootedTree, i)
    deleteat!(t.level_sequence, i)
    return t
end

"""
    unsafe_resize!(t::AbstractRootedTree, n::Integer)

Resize the rooted tree `t` to `n` nodes. This is an unsafe operation
since the rooted tree will not necessarily be in canonical representation
afterwards, even if the corresponding flag of `t` is set. Use with caution!

!!! warning "Internal interface"
    This function is considered to be an internal implementation detail and
    will not necessarily be stable.
"""
@inline function unsafe_resize!(t::RootedTree, n::Integer)
    resize!(t.level_sequence, n)
    return t
end

"""
    unsafe_copyto!(t_dst::AbstractRootedTree, dst_offset,
                   t_src::AbstractRootedTree, src_offset, N)

Copy `N` nodes from `t_src` starting at offset `src_offset` to `t_dst`
starting at offset `dst_offset`. The types of the rooted trees must match.
For example, you cannot copy a [`ColoredRootedTree`](@ref) to a
[`RootedTree`](@ref).

This is an unsafe operation since the rooted tree `t_dst` will not necessarily
be in canonical representation afterwards, even if the corresponding flag
of `t_dst` is set. Use with caution!

!!! warning "Internal interface"
    This function is considered to be an internal implementation detail and
    will not necessarily be stable.
"""
@inline function unsafe_copyto!(
        t_dst::RootedTree, dst_offset,
        t_src::RootedTree, src_offset, N
    )
    copyto!(t_dst.level_sequence, dst_offset, t_src.level_sequence, src_offset, N)
    return t_dst
end

#  #function RootedTree(sequence::Vector{T}, valid::Bool)
#  function RootedTree(sequence::Array{T,1})
#    length(sequence) < 1 && throw(ArgumentError("Rooted trees must have a root, in particular at least one element!"))#
#
#    ## If there is only one element, the sequence must be valid.
#    #if !valid && length(sequence) > 1
#    #  # Test, whether there is exactly one root element at the beginning of sequence, if necessary.
#    #  root = sequence[1]
#    #  for level in sequence[2:end]
#    #    level <= root && throw(ArgumentError("Rooted trees must have exactly one element at root level at the beginning."))
#    #  end
#    #end
#    # If there is only one element, the sequence must be valid.
#    if length(sequence) > 1
#      # Test, whether there is exactly one root element at the beginning of sequence, if necessary.
#      root = sequence[1]
#      for level in sequence[2:end]
#        level <= root && throw(ArgumentError("Rooted trees must have exactly one element at root level at the beginning."))
#      end
#    end
#
#    new(sequence)
#  end
#RootedTree{T<:Integer}(sequence::Vector{T}) = RootedTree{T}(sequence, false)

function Base.show(io::IO, t::RootedTree{T}) where {T}
    printing_style = @load_preference("printing_style", "sequence")
    return if printing_style == "butcher"
        print(io, butcher_representation(t))
    else
        print(io, "RootedTree{", T, "}: ")
        show(io, t.level_sequence)
    end
end

"""
    RootedTrees.set_printing_style(style::String)

Set the printing style of rooted trees. Possible options are

- "butcher": print the [`butcher_representation`](@ref) of rooted trees
- "sequence": print the level sequence representation

This system is based on [Preferences.jl](https://github.com/JuliaPackaging/Preferences.jl).
"""
function set_printing_style(style::String)
    if !(style in ("butcher", "sequence"))
        throw(ArgumentError("Invalid printing style: \"$(style)\""))
    end

    return @set_preferences!("printing_style" => style)
end

# comparison

"""
    isless(t1::RootedTree, t2::RootedTree)

Compares two rooted trees using a lexicographical comparison of their level
sequences while considering equivalence classes given by different root indices.
"""
function Base.isless(t1::RootedTree, t2::RootedTree)
    if isempty(t1.level_sequence)
        if isempty(t2.level_sequence)
            # empty trees are equal
            return false
        else
            # the empty tree `isless` than any other tree
            return true
        end
    elseif isempty(t2.level_sequence)
        # the empty tree `isless` than any other tree
        return false
    end

    root1_minus_root2 = first(t1.level_sequence) - first(t2.level_sequence)
    for (e1, e2) in zip(t1.level_sequence, t2.level_sequence)
        v1 = e1
        v2 = e2 + root1_minus_root2
        v1 == v2 || return isless(v1, v2)
    end
    return isless(length(t1.level_sequence), length(t2.level_sequence))
end

"""
    ==(t1::RootedTree, t2::RootedTree)

Compares two rooted trees based on their level sequences while considering
equivalence classes given by different root indices.

# Examples

```jldoctest
julia> t1 = rootedtree([1, 2, 3]);

julia> t2 = rootedtree([2, 3, 4]);

julia> t3 = rootedtree([1, 2, 2]);

julia> t1 == t2
true

julia> t1 == t3
false
```
"""
function Base.:(==)(t1::RootedTree, t2::RootedTree)
    length(t1.level_sequence) == length(t2.level_sequence) || return false

    if isempty(t1.level_sequence)
        # empty trees are equal
        return true
    end

    root1_minus_root2 = first(t1.level_sequence) - first(t2.level_sequence)
    for (e1, e2) in zip(t1.level_sequence, t2.level_sequence)
        e1 == e2 + root1_minus_root2 || return false
    end

    return true
end

# Factor out equivalence classes given by different roots
function Base.hash(t::RootedTree, h::UInt)
    # Use a fast path if possible
    if UInt == UInt64 && length(t.level_sequence) <= 16
        return simple_hash(t, h)
    end

    isempty(t.level_sequence) && return h
    root = first(t.level_sequence)
    for l in t.level_sequence
        h = hash(l - root, h)
    end
    return h
end

# Map the level sequence to an unsigned integer by concatenating the bit
# representations of level sequence differences. If the level sequence increases
# from one vertex to the next, it can increase at most by unity. Since we want
# to use simple bits representations, we measure the decrease compared to the
# maximal possible increase.
# The maximal drop in the level sequence is
#   maximal_drop = length(t.level_sequence) - 3
# We need at most
#   number_of_bits = trunc(Int, log2(maximal_drop)) + 1
# bits to represent this. Thus, 64 bit allow us to compute unique hashes for
# level sequence up to length 16 in the following simple way; 64 bit result
# in `number_of_bits = 4` for `maximal_drop = 16 - 3 = 13`.
# For 32 bits, we could use a maximal length of 10 with `number_of_bits = 3`.
# However, most user systems should use 64 bit by default, so we only implement
# this option for simplicity.
@inline function simple_hash(t::RootedTree, h_base::UInt64)
    isempty(t.level_sequence) && return h_base
    h = zero(h_base)
    l_prev = first(t.level_sequence)
    for l in t.level_sequence
        h = (h << 4) | (l_prev + 1 - l)
        l_prev = l
    end
    return hash(h, h_base)
end

# generation and canonical representation
"""
    canonical_representation(t::AbstractRootedTree)

Returns a new tree using the canonical representation of the rooted tree `t`,
i.e., the one with lexicographically biggest level sequence.

See also [`canonical_representation!`](@ref).
"""
function canonical_representation(t::AbstractRootedTree)
    return canonical_representation!(copy(t))
end

# A very simple implementation of `canonical_representation!` could read as
# follows.
#   function canonical_representation!(t::RootedTree)
#     subtr = subtrees(t)
#     for i in eachindex(subtr)
#       canonical_representation!(subtr[i])
#     end
#     sort!(subtr, rev=true)
#
#     i = 2
#     for τ in subtr
#       t.level_sequence[i:i+order(τ)-1] = τ.level_sequence
#       i += order(τ)
#     end
#
#     RootedTree(t.level_sequence, true)
#   end
# However, this would create a lot of intermediate allocations, which make it
# rather slow. Since most trees in use are relatively small, we can use a
# non-allocating sorting algorithm instead - although bubble sort is slower in
# general when comparing the complexity with quicksort etc., it will be faster
# here since we can avoid allocations.
"""
    canonical_representation!(t::AbstractRootedTree)

Change the representation of the rooted tree `t` to the canonical one, i.e., the
one with lexicographically biggest level sequence.

See also [`canonical_representation`](@ref).
"""
function canonical_representation!(t::RootedTree, buffer = similar(t.level_sequence))
    # Since we use a recursive implementation, it is useful to exit early for
    # small trees. If there are at most 3 vertices in a valid rooted tree, its
    # level sequence must already be in canonical representation.
    if order(t) <= 3
        return RootedTree(t.level_sequence, true)
    end

    # First, sort all subtrees recursively. Here, we use `view`s to avoid memory
    # allocations.
    # TODO: Assume 1-based indexing in the following
    subtree_root_index = 2
    number_of_subtrees = 0

    while subtree_root_index <= order(t)
        subtree_last_index = _subtree_last_index(subtree_root_index, t.level_sequence)

        # We found a complete subtree
        subtree = RootedTree(view(t.level_sequence, subtree_root_index:subtree_last_index))
        canonical_representation!(
            subtree,
            view(buffer, subtree_root_index:subtree_last_index)
        )

        subtree_root_index = subtree_last_index + 1
        number_of_subtrees += 1
    end

    # Next, we need to sort the subtrees of `t` (in lexicographically decreasing
    # order of the level sequences).
    if number_of_subtrees > 1
        # Simple bubble sort that can act in-place, avoiding allocations
        # We keep track of the last index of the last subtree that we need to sort
        # since we know that the last `n` subtrees are already sorted after `n`
        # iterations.
        subtree_last_index_to_sort = order(t)
        swapped = true
        while swapped
            swapped = false

            # Search the first complete subtree
            subtree1_root_index = 2
            subtree1_last_index = 0
            subtree2_last_index = 0
            while subtree1_root_index <= subtree_last_index_to_sort
                subtree1_last_index = _subtree_last_index(
                    subtree1_root_index,
                    t.level_sequence
                )
                subtree2_last_index = subtree1_last_index

                # Search the next complete subtree
                subtree1_last_index == subtree_last_index_to_sort && break

                subtree2_root_index = subtree1_last_index + 1
                subtree2_last_index = _subtree_last_index(
                    subtree2_root_index,
                    t.level_sequence
                )

                # Swap the subtrees if they are not sorted correctly
                subtree1 = RootedTree(
                    view(
                        t.level_sequence,
                        subtree1_root_index:subtree1_last_index
                    )
                )
                subtree2 = RootedTree(
                    view(
                        t.level_sequence,
                        subtree2_root_index:subtree2_last_index
                    )
                )
                if isless(subtree1, subtree2)
                    copyto!(
                        buffer, 1, t.level_sequence, subtree1_root_index,
                        order(subtree1) + order(subtree2)
                    )
                    copyto!(
                        t.level_sequence, subtree1_root_index, buffer,
                        order(subtree1) + 1, order(subtree2)
                    )
                    copyto!(
                        t.level_sequence, subtree1_root_index + order(subtree2), buffer,
                        1, order(subtree1)
                    )
                    # `subtree1_root_index` will be updated below using `subtree1_last_index`.
                    # Thus, we need to adapt this variable here.
                    subtree1_last_index = subtree1_root_index + order(subtree2) - 1
                    swapped = true
                end

                # Move on to the next pair of subtrees
                subtree2_last_index == subtree_last_index_to_sort && break
                subtree1_root_index = subtree1_last_index + 1
            end

            # Update the last subtree we need to look at
            subtree_last_index_to_sort = min(subtree1_last_index, subtree2_last_index)
        end
    end

    return RootedTree(t.level_sequence, true)
end

@inline function _subtree_last_index(subtree_root_index, level_sequence)
    # The subtree goes up to the next node that has the same (or lower)
    # rank as its root.
    subtree_last_index = subtree_root_index
    subtree_root_level = level_sequence[subtree_root_index]
    while subtree_last_index < length(level_sequence)
        if level_sequence[subtree_last_index + 1] > subtree_root_level
            subtree_last_index += 1
        else
            break
        end
    end
    return subtree_last_index
end

# Allocate global buffer for `canonical_representation!` for each thread
const BUFFER_LENGTH = 64
const CANONICAL_REPRESENTATION_BUFFER = Vector{Vector{Int}}()

function canonical_representation!(t::RootedTree{Int, Vector{Int}})
    if order(t) <= BUFFER_LENGTH
        buffer = CANONICAL_REPRESENTATION_BUFFER[Threads.threadid()]
    else
        buffer = similar(t.level_sequence)
    end
    return canonical_representation!(t, buffer)
end

"""
    check_canonical(t::AbstractRootedTree)

Check whether `t` is in canonical representation.

!!! warning "Internal interface"
    This function is considered to be an internal implementation detail and
    will not necessarily be stable.
"""
function check_canonical(t::AbstractRootedTree)
    for subtree in SubtreeIterator(t)
        if !check_canonical(subtree)
            return false
        end
    end

    return issorted(SubtreeIterator(t), rev = true)
end

"""
    normalize_root!(t::AbstractRootedTree, root=one(eltype(t.level_sequence)))

Normalize the level sequence of the rooted tree `t` such that the root is
set to `root`.
"""
function normalize_root!(t::AbstractRootedTree, root = one(eltype(t.level_sequence)))
    t.level_sequence .+= root - first(t.level_sequence)
    return t
end

"""
    RootedTreeIterator(order::Integer)

Iterator over all rooted trees of given `order`. The returned trees are views to
an internal tree modified during the iteration. If the returned trees shall be
stored or modified during the iteration, a `copy` has to be made.

# Arguments

- `order`: Number of nodes in every yielded tree.

# Iterator interface

This iterator implements `iterate`, `eltype`, and `length`. Iteration reuses
one mutable tree buffer; copy a yielded tree before retaining it. Computing
`length` enumerates the trees.

# Examples

```jldoctest
julia> trees = collect(RootedTreeIterator(2));

julia> length(trees)
1

julia> butcher_representation(first(trees))
"[τ]"
```
"""
struct RootedTreeIterator{T <: Integer}
    order::T
    t::RootedTree{T, Vector{T}}

    function RootedTreeIterator(order::T) where {T <: Integer}
        return new{T}(order, RootedTree(Vector{T}(one(T):order), true))
    end
end

Base.eltype(::Type{RootedTreeIterator{T}}) where {T} = RootedTree{T, Vector{T}}

@inline function Base.iterate(iter::RootedTreeIterator{T}) where {T}
    iter.t.level_sequence[:] = one(T):(iter.order)
    return (iter.t, iter.order <= 0)
end

function _iteration_length(iter)
    result = iterate(iter)
    count = 0
    while !isnothing(result)
        count += 1
        result = iterate(iter, last(result))
    end
    return count
end

Base.length(iter::RootedTreeIterator) = _iteration_length(iter)

@inline function Base.iterate(iter::RootedTreeIterator{T}, state) where {T}
    state && return nothing

    two = iter.t.level_sequence[1] + one(T)
    p = 1
    q = 1
    @inbounds for i in length(iter.t.level_sequence):-1:2
        if iter.t.level_sequence[i] > two
            p = i
            break
        end
    end
    p == 1 && return nothing

    level_q = iter.t.level_sequence[p] - one(T)
    @inbounds for i in (p - 1):-1:1
        if iter.t.level_sequence[i] == level_q
            q = i
            break
        end
    end

    @inbounds for i in p:length(iter.t.level_sequence)
        iter.t.level_sequence[i] = iter.t.level_sequence[i - (p - q)]
    end

    return (iter.t, false)
end

"""
    count_trees(order)

Count all rooted trees with `order` nodes.

# Arguments

- `order::Integer`: Number of nodes in each tree. Must be nonnegative.

# Returns

- `Int`: Number of canonical rooted trees of the requested order.

# Throws

- `ArgumentError`: If `order` is negative.

# Examples

```jldoctest
julia> count_trees(4)
4
```
"""
function count_trees(order)
    order < 0 && throw(ArgumentError("The `order` must be at least zero."))

    num = 0
    for _ in RootedTreeIterator(order)
        num += 1
    end
    return num
end

# subtrees
"""
    SubtreeIterator(t::AbstractRootedTree)

Lazy iterator representation of the [`subtrees`](@ref) of the rooted
tree `t`.
Similar to [`RootedTreeIterator`](@ref), you should `copy` the iterates
if you want to store or modify them during the iteration since they may be
views to internal caches.

# Arguments

- `t`: Rooted tree whose child subtrees should be traversed.

# Iterator interface

This lazy iterator guarantees the two-argument `iterate` protocol. It yields
each subtree rooted at a child of `t` in level-sequence order. The yielded trees
may share storage with `t`; copy a value before retaining or mutating it.

Use a `for` loop or a manual `iterate` consumer. This type does not guarantee
`length` or `eltype` and is therefore not intended to be materialized with
`collect`.

# Examples

```jldoctest
julia> sum(1 for _ in SubtreeIterator(rootedtree([1, 2, 2])))
2
```
"""
struct SubtreeIterator{Tree <: AbstractRootedTree}
    t::Tree
end

# optional: define some interface methods such as
# Base.IteratorSize(::Type{<:SubtreeIterator}) = Base.SizeUnknown()
# Base.eltype(::Type{SubtreeIterator})

@inline function Base.iterate(subtrees::SubtreeIterator{<:RootedTree})
    subtree_root_index = firstindex(subtrees.t.level_sequence) + 1
    return iterate(subtrees, subtree_root_index)
end

@inline function Base.iterate(subtrees::SubtreeIterator{<:RootedTree}, subtree_root_index)
    level_sequence = subtrees.t.level_sequence

    # terminate the iteration if there are no further subtrees
    if subtree_root_index > lastindex(level_sequence)
        return nothing
    end

    # find the next complete subtree
    subtree_last_index = _subtree_last_index(subtree_root_index, level_sequence)
    subtree = RootedTree(
        view(level_sequence, subtree_root_index:subtree_last_index),
        # if t is in canonical representation, its subtrees are, too
        iscanonical(subtrees.t)
    )

    return (subtree, subtree_last_index + 1)
end

"""
    subtrees(t::RootedTree)

Return an allocated vector containing all child subtrees of `t`.

# Arguments

- `t::RootedTree`: Rooted tree to decompose.

# Returns

- `Vector{<:RootedTree}`: One tree for each child subtree of `t`. The result is
  independent of `t` and can be retained safely.

See also [`SubtreeIterator`](@ref).

# Examples

```jldoctest
julia> length(subtrees(rootedtree([1, 2, 2])))
2
```
"""
function subtrees(t::RootedTree)
    subtr = typeof(t)[]

    if length(t.level_sequence) < 2
        return subtr
    end

    start = 2
    i = 3
    while i <= length(t.level_sequence)
        if t.level_sequence[i] <= t.level_sequence[start]
            push!(subtr, RootedTree(t.level_sequence[start:(i - 1)]))
            start = i
        end
        i += 1
    end
    return push!(subtr, RootedTree(t.level_sequence[start:end]))
end

# partitions
"""
    partition_forest(t::RootedTree, edge_set)

Form the partition forest of the rooted tree `t` where edges marked with `false`
in the `edge_set` are removed. The ith value in the Boolean iterable `edge_set`
corresponds to the edge connecting node `i+1` in the level sequence to its parent.

# Arguments

- `t::RootedTree`: Rooted tree to partition.
- `edge_set`: Boolean iterable of length `order(t) - 1`; `false` removes the
  corresponding edge and `true` keeps it.

# Returns

- `Vector{<:RootedTree}`: Connected trees in the partition forest, ordered from
  the deepest removed subtree to the remaining tree.

# Throws

- `AssertionError`: If `edge_set` does not have one entry per non-root node.

See also [`partition_skeleton`](@ref), [`PartitionIterator`](@ref), and
[`PartitionForestIterator`](@ref).

# Examples

```jldoctest
julia> forest = partition_forest(rootedtree([1, 2, 2]), Bool[false, true]);

julia> length(forest)
2
```

# References

Section 2.3 of
- Philippe Chartier, Ernst Hairer, Gilles Vilmart (2010)
  Algebraic Structures of B-series.
  Foundations of Computational Mathematics
  [DOI: 10.1007/s10208-010-9065-1](https://doi.org/10.1007/s10208-010-9065-1)
"""
function partition_forest(t::RootedTree, edge_set)
    @boundscheck begin
        @assert length(t.level_sequence) == length(edge_set) + 1
    end

    level_sequence = copy(t.level_sequence)
    edge_set_copy = copy(edge_set)
    forest = Vector{RootedTree{eltype(level_sequence), typeof(level_sequence)}}()
    partition_forest!(forest, level_sequence, edge_set_copy)
    return forest
end

# Internal implementation that `push!`es to `forest` and modifies the vectors
# `level_sequence` and `edge_set`.
function partition_forest!(forest, level_sequence, edge_set)
    # Iterate over all edges that shall be removed.
    edge_to_remove = findlast(==(false), edge_set)
    while edge_to_remove !== nothing
        # Remember the convention node = edge + 1
        subtree_root_index = edge_to_remove + 1
        subtree_last_index = _subtree_last_index(subtree_root_index, level_sequence)
        subtree = rootedtree!(level_sequence[subtree_root_index:subtree_last_index])

        # Since we search from the end, there is no additional edge that needs to
        # be removed in the current subtree. Thus, we can `push!` it to the `forest`
        # and remove it from the active `level_sequence` and `edge_set`.
        push!(forest, subtree)
        deleteat!(level_sequence, subtree_root_index:subtree_last_index)
        deleteat!(edge_set, (subtree_root_index - 1):(subtree_last_index - 1))

        edge_to_remove = findlast(==(false), edge_set)
    end
    return push!(forest, rootedtree!(copy(level_sequence)))
end

"""
    PartitionForestIterator(t::AbstractRootedTree, edge_set)

Lazy iterator representation of the [`partition_forest`](@ref) of the rooted
tree `t`.
Similar to [`RootedTreeIterator`](@ref), you should `copy` the iterates
if you want to store or modify them during the iteration since they may be
views to internal caches.

# Arguments

- `t::AbstractRootedTree`: Tree whose partition forests are enumerated.
- `edge_set`: Boolean vector of length `order(t) - 1`. Each `false` edge is
  removed in the next forest.

# Iterator interface

This iterator implements `iterate`, `eltype`, and `length`. It yields one tree
for each possible forest obtained by removing a suffix-compatible set of
edges. The yielded tree uses internal working storage; copy it before storing
it.

# Examples

```jldoctest
julia> length(PartitionForestIterator(rootedtree([1, 2, 2]), Bool[false, true]))
2
```

See also [`partition_forest`](@ref), [`partition_skeleton`](@ref), and
[`PartitionIterator`](@ref).

# References

Section 2.3 of
- Philippe Chartier, Ernst Hairer, Gilles Vilmart (2010)
  Algebraic Structures of B-series.
  Foundations of Computational Mathematics
  [DOI: 10.1007/s10208-010-9065-1](https://doi.org/10.1007/s10208-010-9065-1)
"""
struct PartitionForestIterator{Tree <: AbstractRootedTree}
    t_iter::Tree # return value from `iterate`
    t_temp::Tree # internal temporary buffer
    edge_set::Vector{Bool}
end

function PartitionForestIterator(t::AbstractRootedTree, edge_set)
    t_iter = copy(t)
    t_temp = copy(t)
    return PartitionForestIterator(t_iter, t_temp, copy(edge_set))
end

Base.length(forest::PartitionForestIterator) = count(==(false), forest.edge_set) + 1
Base.eltype(::Type{PartitionForestIterator{Tree}}) where {Tree} = Tree

@inline function Base.iterate(forest::PartitionForestIterator)
    return iterate(forest, lastindex(forest.edge_set))
end

@inline function Base.iterate(forest::PartitionForestIterator, search_start)
    t_iter = forest.t_iter
    t_temp = forest.t_temp
    edge_set = forest.edge_set

    # We use `search_start = typemin(Int)` to indicate that we have already
    # returned the final tree in the previous call.
    if search_start == typemin(Int)
        return nothing
    end

    edge_to_remove = findprev(==(false), edge_set, search_start)

    # There are no further edges to remove and we can return the final tree.
    if edge_to_remove === nothing
        unsafe_resize!(t_iter, order(t_temp))
        copy!(t_iter, t_temp)
        canonical_representation!(t_iter)
        return (t_iter, typemin(Int))
    end

    # On to the next subtree
    # Remember the convention node = edge + 1
    subtree_root_index = edge_to_remove + 1
    subtree_last_index = _subtree_last_index(subtree_root_index, t_temp.level_sequence)
    subtree_length = subtree_last_index - subtree_root_index + 1

    # Since we search from the end, there is no additional edge that needs to
    # be removed in the current subtree. Thus, we can return it as the next
    # iterate of the partition forest
    unsafe_resize!(t_iter, subtree_length)
    unsafe_copyto!(t_iter, 1, t_temp, subtree_root_index, subtree_length)
    canonical_representation!(t_iter)

    # Now, we can remove the next subtree iterate from the active
    # level sequence in `t_temp` and the `edge_set`.
    unsafe_deleteat!(t_temp, subtree_root_index:subtree_last_index)
    deleteat!(edge_set, (subtree_root_index - 1):(subtree_last_index - 1))

    return (t_iter, edge_to_remove - 1)
end

# necessary for simple and convenient use since the iterates may be modified
function Base.collect(forest::PartitionForestIterator)
    iterates = Vector{eltype(forest)}()
    sizehint!(iterates, length(forest))
    for t in forest
        push!(iterates, copy(t))
    end
    return iterates
end

"""
    partition_skeleton(t::AbstractRootedTree, edge_set)

Form the partition skeleton of the rooted tree `t`, i.e., the rooted tree
obtained by contracting each tree of the partition forest to a single vertex
and re-establishing the edges removed to obtain the partition forest.

# Arguments

- `t::AbstractRootedTree`: Rooted tree to partition.
- `edge_set`: Boolean iterable of length `order(t) - 1`; the same convention as
  [`partition_forest`](@ref) is used.

# Returns

- `AbstractRootedTree`: Canonical partition skeleton with the same concrete tree
  type as `t`.

# Throws

- `AssertionError`: If `edge_set` does not have one entry per non-root node.

See also [`partition_forest`](@ref) and [`PartitionIterator`](@ref).

# Examples

```jldoctest
julia> skeleton = partition_skeleton(rootedtree([1, 2, 2]), Bool[false, true]);

julia> order(skeleton)
2
```

# References

Section 2.3 (and Section 6.1 for colored trees) of
- Philippe Chartier, Ernst Hairer, Gilles Vilmart (2010)
  Algebraic Structures of B-series.
  Foundations of Computational Mathematics
  [DOI: 10.1007/s10208-010-9065-1](https://doi.org/10.1007/s10208-010-9065-1)
"""
function partition_skeleton(t::AbstractRootedTree, edge_set)
    @boundscheck begin
        @assert order(t) == length(edge_set) + 1
    end

    edge_set_copy = copy(edge_set)
    skeleton = copy(t)
    return partition_skeleton!(skeleton, edge_set_copy)
end

# internal in-place version of partition_skeleton modifying the inputs
function partition_skeleton!(skeleton::AbstractRootedTree, edge_set)
    level_sequence = skeleton.level_sequence

    # Iterate over all edges that shall be kept/contracted.
    # We start the iteration at the end since this will result in less memory
    # moves because we have already reduced the size of the vectors when reaching
    # the beginning.
    edge_to_contract = findlast(edge_set)
    while edge_to_contract !== nothing
        # Contract the corresponding edge by removing the subtree root and promoting
        # the rest of the subtree.
        # Remember the convention node = edge + 1
        subtree_root_index = edge_to_contract + 1
        subtree_last_index = subtree_root_index + 1
        while subtree_last_index <= length(level_sequence)
            if level_sequence[subtree_last_index] > level_sequence[subtree_root_index]
                level_sequence[subtree_last_index] -= 1
                subtree_last_index += 1
            else
                break
            end
        end

        # Remove the root node
        unsafe_deleteat!(skeleton, subtree_root_index)
        deleteat!(edge_set, edge_to_contract)

        edge_to_contract = findprev(edge_set, edge_to_contract - 1)
    end

    # The level sequence `level_sequence` will not automatically be a canonical
    # representation.
    return canonical_representation!(skeleton)
end

"""
    all_partitions(t::RootedTree)

Create all partition forests and skeletons of a rooted tree `t`. This returns
vectors of the return values of [`partition_forest`](@ref) and
[`partition_skeleton`](@ref) when looping over all possible edge sets.

# Arguments

- `t::RootedTree`: Rooted tree whose edge partitions should be enumerated.

# Returns

- `NamedTuple`: A pair of vectors `(forests, skeletons)`. Corresponding entries
  describe the same edge set, and there are `2^(order(t) - 1)` entries.

See also [`PartitionIterator`](@ref).

# Examples

```jldoctest
julia> length(all_partitions(rootedtree([1, 2, 2])).forests)
4
```

# References

Section 2.3 of
- Philippe Chartier, Ernst Hairer, Gilles Vilmart (2010)
  Algebraic Structures of B-series.
  Foundations of Computational Mathematics
  [DOI: 10.1007/s10208-010-9065-1](https://doi.org/10.1007/s10208-010-9065-1)
"""
function all_partitions(t::RootedTree)
    edge_set = zeros(Bool, order(t) - 1)
    forests = [partition_forest(t, edge_set)]
    skeletons = [partition_skeleton(t, edge_set)]

    for edge_set_value in 1:(2^length(edge_set) - 1)
        binary_digits!(edge_set, edge_set_value)
        push!(forests, partition_forest(t, edge_set))
        push!(skeletons, partition_skeleton(t, edge_set))
    end

    return (; forests, skeletons)
end

# A helper function to compute the binary representation of an integer `n` as
# a vector of `Bool`s. This is a more efficient version of
#   binary_digits!(digits, n) = digits!(digits, n, base=2)
function binary_digits!(digits::Vector{Bool}, n::Int)
    bit = 1
    for i in eachindex(digits)
        digits[i] = n & bit > 0
        bit = bit << 1
    end
    return digits
end

"""
    PartitionIterator(t::AbstractRootedTree)

Iterator over all partition forests and skeletons of the rooted tree `t`.
This is basically a pure iterator version of [`all_partitions`](@ref).
In particular, the partition forest may only be realized as an iterator.
Similar to [`RootedTreeIterator`](@ref), you should `copy` the iterates
if you want to store or modify them during the iteration since they may be
views to internal caches.

# Arguments

- `t::AbstractRootedTree`: Rooted tree whose partitions should be enumerated.

# Iterator interface

This iterator implements `iterate`, `eltype`, and `length`. Each value is a
`(forest_iterator, skeleton)` pair. The forest iterator and skeleton use
working storage and must be copied before being retained across iterations.

# Examples

```jldoctest
julia> length(PartitionIterator(rootedtree([1, 2, 2])))
4
```

See also [`partition_forest`](@ref), [`partition_skeleton`](@ref),
and [`PartitionForestIterator`](@ref).

# References

Section 2.3 of
- Philippe Chartier, Ernst Hairer, Gilles Vilmart (2010)
  Algebraic Structures of B-series.
  Foundations of Computational Mathematics
  [DOI: 10.1007/s10208-010-9065-1](https://doi.org/10.1007/s10208-010-9065-1)
"""
struct PartitionIterator{TreeInput <: AbstractRootedTree, TreeOutput <: AbstractRootedTree}
    t::TreeInput
    forest::PartitionForestIterator{TreeOutput}
    skeleton::TreeOutput
    edge_set::Vector{Bool}
    edge_set_tmp::Vector{Bool}
end

function PartitionIterator(t::AbstractRootedTree)
    skeleton = similar(t)
    edge_set = Vector{Bool}(undef, order(t) - 1)
    edge_set_tmp = similar(edge_set)

    t_forest = similar(t)
    t_temp_forest = similar(t)
    forest = PartitionForestIterator(t_forest, t_temp_forest, edge_set_tmp)
    return PartitionIterator{typeof(t), typeof(skeleton)}(
        t, forest, skeleton, edge_set,
        edge_set_tmp
    )
end

# Allocate global buffer for `PartitionIterator` for each thread
const PARTITION_ITERATOR_BUFFER_FOREST_T = Vector{Vector{Int}}()
const PARTITION_ITERATOR_BUFFER_FOREST_T_COLORS = Vector{Vector{Bool}}()
const PARTITION_ITERATOR_BUFFER_FOREST_LEVEL_SEQUENCE = Vector{Vector{Int}}()
const PARTITION_ITERATOR_BUFFER_FOREST_COLOR_SEQUENCE = Vector{Vector{Bool}}()
const PARTITION_ITERATOR_BUFFER_SKELETON = Vector{Vector{Int}}()
const PARTITION_ITERATOR_BUFFER_SKELETON_COLORS = Vector{Vector{Bool}}()
const PARTITION_ITERATOR_BUFFER_EDGE_SET = Vector{Vector{Bool}}()
const PARTITION_ITERATOR_BUFFER_EDGE_SET_TMP = Vector{Vector{Bool}}()

function PartitionIterator(t::RootedTree{Int, Vector{Int}})
    order_t = order(t)

    if order_t <= BUFFER_LENGTH
        id = Threads.threadid()

        buffer_forest_t = PARTITION_ITERATOR_BUFFER_FOREST_T[id]
        resize!(buffer_forest_t, order_t)
        level_sequence = PARTITION_ITERATOR_BUFFER_FOREST_LEVEL_SEQUENCE[id]
        resize!(level_sequence, order_t)
        buffer_skeleton = PARTITION_ITERATOR_BUFFER_SKELETON[id]
        resize!(buffer_skeleton, order_t)
        edge_set = PARTITION_ITERATOR_BUFFER_EDGE_SET[id]
        resize!(edge_set, order_t - 1)
        edge_set_tmp = PARTITION_ITERATOR_BUFFER_EDGE_SET_TMP[id]
        resize!(edge_set_tmp, order_t - 1)
    else
        buffer_forest_t = Vector{Int}(undef, order_t)
        level_sequence = similar(buffer_forest_t)
        buffer_skeleton = similar(buffer_forest_t)
        edge_set = Vector{Bool}(undef, order_t - 1)
        edge_set_tmp = similar(edge_set)
    end

    skeleton = RootedTree(buffer_skeleton, true)
    t_forest = RootedTree(buffer_forest_t, true)
    t_temp_forest = RootedTree(level_sequence, true)
    forest = PartitionForestIterator(t_forest, t_temp_forest, edge_set_tmp)
    return PartitionIterator{typeof(t), RootedTree{Int, Vector{Int}}}(
        t, forest, skeleton,
        edge_set, edge_set_tmp
    )
end

Base.length(partitions::PartitionIterator) = 2^length(partitions.edge_set)
function Base.eltype(::Type{PartitionIterator{TreeInput, TreeOutput}}) where {
        TreeInput,
        TreeOutput,
    }
    return Tuple{PartitionForestIterator{TreeOutput}, TreeOutput}
end

@inline function Base.iterate(partitions::PartitionIterator)
    edge_set_value = 0
    return iterate(partitions, edge_set_value)
end

@inline function Base.iterate(partitions::PartitionIterator, edge_set_value)
    edge_set_value >= length(partitions) && return nothing

    t = partitions.t
    forest = partitions.forest
    skeleton = partitions.skeleton
    edge_set = partitions.edge_set
    edge_set_tmp = partitions.edge_set_tmp

    binary_digits!(edge_set, edge_set_value)

    # Compute the partition skeleton.
    # The following is a more efficient version of
    #   skeleton = partition_skeleton(t, edge_set)
    # avoiding some allocations.
    resize!(edge_set_tmp, length(edge_set))
    copy!(edge_set_tmp, edge_set)
    unsafe_resize!(skeleton, order(t))
    copy!(skeleton, t)
    partition_skeleton!(skeleton, edge_set_tmp)

    # Compute the partition forest.
    # The following is a more efficient version of
    #   forest = partition_forest(t, edge_set)
    # avoiding some allocations and using a lazy iterator.
    resize!(edge_set_tmp, length(edge_set))
    copy!(edge_set_tmp, edge_set)
    unsafe_resize!(forest.t_temp, order(t))
    copy!(forest.t_temp, t)

    return ((forest, skeleton), edge_set_value + 1)
end

# necessary for simple and convenient use since the iterates may be modified
function Base.collect(
        partitions::PartitionIterator{
            TreeInput,
            TreeOutput,
        }
    ) where {
        TreeInput,
        TreeOutput,
    }
    iterates = Vector{Tuple{Vector{TreeOutput}, TreeOutput}}()
    sizehint!(iterates, length(partitions))
    for (forest, skeleton) in partitions
        push!(iterates, (collect(forest), copy(skeleton)))
    end
    return iterates
end

# splittings
"""
    all_splittings(t::RootedTree)

Create all splitting forests and subtrees associated to ordered subtrees of a
rooted tree `t`.

# Arguments

- `t::RootedTree`: Rooted tree whose ordered subtrees define the splittings.

# Returns

- `NamedTuple`: Vectors `forests` and `subtrees`, with matching entries for
  every valid ordered splitting.

See also [`SplittingIterator`](@ref).

# Examples

```jldoctest
julia> length(all_splittings(rootedtree([1, 2, 2])).forests)
5
```

# References

Section 2.2 of
- Philippe Chartier, Ernst Hairer, Gilles Vilmart (2010)
  Algebraic Structures of B-series.
  Foundations of Computational Mathematics
  [DOI: 10.1007/s10208-010-9065-1](https://doi.org/10.1007/s10208-010-9065-1)
"""
function all_splittings(t::RootedTree)
    node_set = zeros(Bool, order(t))
    ls = t.level_sequence
    T = eltype(ls)
    forests = Vector{Vector{RootedTree{T, Vector{T}}}}()
    subtrees = Vector{RootedTree{T, Vector{T}}}() # ordered subtrees

    for node_set_value in 0:(2^order(t) - 1)
        binary_digits!(node_set, node_set_value)

        # Check that if a node is removed then all of its descendants are removed
        subtree_root_index = 1
        forest = Vector{RootedTree{T, Vector{T}}}()
        while subtree_root_index <= order(t)
            if node_set[subtree_root_index] == false # This node is removed
                # Find complete subtree
                subtree_last_index = _subtree_last_index(subtree_root_index, ls)

                # Check that subtree is all removed
                if !any(@view node_set[subtree_root_index:subtree_last_index])
                    new_tree = rootedtree(@view ls[subtree_root_index:subtree_last_index])
                    push!(forest, new_tree)
                    subtree_root_index = subtree_last_index + 1
                else
                    break
                end
            else
                subtree_root_index += 1
            end
        end

        if subtree_root_index == order(t) + 1
            # This is a valid ordered subtree.
            # The `level_sequence` will not automatically be a canonical representation.
            level_sequence = ls[node_set]
            subtree = rootedtree!(level_sequence)
            push!(subtrees, subtree)
            push!(forests, forest)
        end
    end

    return (; forests, subtrees)
end

"""
    SplittingIterator(t::RootedTree)

Iterator over all splitting forests and subtrees of the rooted tree `t`.
This is basically an iterator version of [`all_splittings`](@ref).

# Arguments

- `t`: Rooted tree whose ordered subtrees define the splittings.

# Iterator interface

This iterator implements `iterate`, `eltype`, and `length`. Each iterate is a
`(forest, subtree)` pair. The `forest` vector and its trees are mutable working
storage; copy values that must outlive the next iteration.

# Examples

```jldoctest
julia> first(collect(SplittingIterator(rootedtree([1, 2, 2]))))[2] isa RootedTree
true
```

See also [`partition_forest`](@ref) and [`partition_skeleton`](@ref).

# References

Section 2.2 of
- Philippe Chartier, Ernst Hairer, Gilles Vilmart (2010)
  Algebraic Structures of B-series.
  Foundations of Computational Mathematics
  [DOI: 10.1007/s10208-010-9065-1](https://doi.org/10.1007/s10208-010-9065-1)
"""
struct SplittingIterator{T <: RootedTree}
    t::T
    node_set::Vector{Bool}
    max_node_set_value::Int

    function SplittingIterator(t::T) where {T <: RootedTree}
        node_set = zeros(Bool, order(t))
        return new{T}(t, node_set, 2^order(t) - 1)
    end
end

Base.eltype(::Type{SplittingIterator{T}}) where {T} = Tuple{Vector{T}, T}
Base.length(splittings::SplittingIterator) = _iteration_length(splittings)

@inline function Base.iterate(splittings::SplittingIterator)
    node_set_value = 0
    return iterate(splittings, node_set_value)
end

@inline function Base.iterate(splittings::SplittingIterator, node_set_value)
    node_set_value > splittings.max_node_set_value && return nothing

    node_set = splittings.node_set
    t = splittings.t
    ls = t.level_sequence
    T = eltype(ls)
    forest = Vector{RootedTree{T, Vector{T}}}()

    while node_set_value <= splittings.max_node_set_value
        binary_digits!(node_set, node_set_value)

        # Check that if a node is removed then all of its descendants are removed
        subtree_root_index = 1
        empty!(forest)
        while subtree_root_index <= order(t)
            if node_set[subtree_root_index] == false # This node is removed
                subtree_last_index = _subtree_last_index(subtree_root_index, ls)

                # Check that subtree is all removed
                if !any(@view node_set[subtree_root_index:subtree_last_index])
                    # If `iscanonical(t)`, the subtree starting at the root of `t`
                    # is also in canonical representation. Thus, we don't need to
                    # use the more expensive version
                    #   push!(forest, rootedtree!(level_sequence))
                    # but can use the cheaper version below.
                    level_sequence = ls[subtree_root_index:subtree_last_index]
                    push!(forest, RootedTree(level_sequence, iscanonical(t)))
                    subtree_root_index = subtree_last_index + 1
                else
                    break
                end
            else
                subtree_root_index += 1
            end
        end

        if subtree_root_index == order(t) + 1
            # This is a valid ordered subtree.
            # The `level_sequence` will not automatically be a canonical representation.
            # TODO: splittings;
            #       Decide whether canonical representations should be used. Disabling
            #       them will increase the performance.
            level_sequence = ls[node_set]
            subtree = rootedtree!(level_sequence)
            return ((forest, subtree), node_set_value + 1)
        else
            node_set_value = node_set_value + 1
        end
    end

    return nothing
end

# functions on trees

"""
    order(t::AbstractRootedTree)

Return the `order` of a rooted tree `t`, i.e., the number of nodes in its level
sequence.

# Arguments

- `t::AbstractRootedTree`: Rooted tree to inspect.

# Returns

- `Int`: Number of nodes in `t`.

# Examples

```jldoctest
julia> order(rootedtree([1, 2, 2]))
3
```
"""
order(t::AbstractRootedTree) = length(t.level_sequence)

"""
    σ(t::AbstractRootedTree)
    symmetry(t::AbstractRootedTree)

The symmetry `σ` of a rooted tree `t`, i.e., the order of the group of automorphisms
on a particular labelling (of the vertices) of `t`.

# Arguments

- `t::AbstractRootedTree`: Rooted tree to inspect. It is canonicalized if
  necessary without modifying the input.

# Returns

- `Integer`: Symmetry factor of `t`.

# Examples

```jldoctest
julia> symmetry(rootedtree([1, 2, 2]))
2
```

Reference: Section 301 of
- Butcher, John Charles.
  Numerical methods for ordinary differential equations.
  John Wiley & Sons, 2008.
"""
function symmetry(t::AbstractRootedTree)
    if order(t) <= 2
        return 1
    end

    # Rely on the canonical ordering to guarantee that identical subtrees are
    # next to each other.
    if !iscanonical(t)
        return symmetry(canonical_representation(t))
    end

    # Iterate over all subtrees. Since we know that the `order(t)` is at least 3,
    # there must be at least one subtree.
    subtrees = SubtreeIterator(t)

    # Unroll the `for` loop manually to be able to compare the next iterate with
    # the previous one.
    previous_subtree, state = iterate(subtrees)

    result = 1
    num_same_subtrees = 1
    iter = iterate(subtrees, state)
    while iter !== nothing
        subtree, state = iter
        if subtree == previous_subtree
            num_same_subtrees += 1
        else
            result *= factorial(num_same_subtrees) *
                symmetry(previous_subtree)^num_same_subtrees
            num_same_subtrees = 1
        end

        previous_subtree = subtree
        iter = iterate(subtrees, state)
    end

    result *= factorial(num_same_subtrees) * symmetry(previous_subtree)^num_same_subtrees
    return result
end

"""
    σ(t::AbstractRootedTree)

Alias for [`symmetry`](@ref). Return the order of the automorphism group of the
rooted tree `t`.

# Arguments

- `t::AbstractRootedTree`: Rooted tree to inspect.

# Returns

- `Integer`: Symmetry factor of `t`.
"""
const σ = symmetry

"""
    γ(t::AbstractRootedTree)
    density(t::AbstractRootedTree)

The density `γ(t)` of a rooted tree, i.e., the product over all vertices of `t`
of the order of the subtree rooted at that vertex.

# Arguments

- `t::AbstractRootedTree`: Rooted tree to inspect.

# Returns

- `Integer`: Density of `t`; the empty tree has density one.

# Examples

```jldoctest
julia> density(rootedtree([1, 2, 2]))
3
```

Reference: Section 301 of
- Butcher, John Charles.
  Numerical methods for ordinary differential equations.
  John Wiley & Sons, 2008.
"""
function density(t::AbstractRootedTree)
    isempty(t) && return 1

    result = order(t)
    for subtree in SubtreeIterator(t)
        result *= density(subtree)
    end
    return result
end

"""
    γ(t::AbstractRootedTree)

Alias for [`density`](@ref). Return the product of the orders of the subtrees
rooted at every vertex of `t`.

# Arguments

- `t::AbstractRootedTree`: Rooted tree to inspect.

# Returns

- `Integer`: Density of `t`.
"""
const γ = density

"""
    α(t::AbstractRootedTree)

The number of monotonic labelings of `t` not equivalent under the symmetry group.

# Arguments

- `t::AbstractRootedTree`: Rooted tree to label.

# Returns

- `Integer`: Number of inequivalent monotonic labelings.

# Examples

```jldoctest
julia> α(rootedtree([1, 2, 2]))
1
```

Reference: Section 302 of
- Butcher, John Charles.
  Numerical methods for ordinary differential equations.
  John Wiley & Sons, 2008.
"""
function α(t::AbstractRootedTree)
    return div(factorial(order(t)), σ(t) * γ(t))
end

"""
    β(t::AbstractRootedTree)

The total number of labelings of `t` not equivalent under the symmetry group.

# Arguments

- `t::AbstractRootedTree`: Rooted tree to label.

# Returns

- `Integer`: Number of inequivalent labelings.

# Examples

```jldoctest
julia> β(rootedtree([1, 2, 2]))
3
```

Reference: Section 302 of
- Butcher, John Charles.
  Numerical methods for ordinary differential equations.
  John Wiley & Sons, 2008.
"""
function β(t::AbstractRootedTree)
    return div(factorial(order(t)), σ(t))
end

# additional representation and construction methods
"""
    t1 ∘ t2

The non-associative Butcher product of rooted trees. It is formed
by adding an edge from the root of `t1` to the root of `t2`.

See also [`butcher_product!`](@ref).

Reference: Section 301 of
- Butcher, John Charles.
  Numerical methods for ordinary differential equations.
  John Wiley & Sons, 2016.
"""
function Base.:∘(t1::RootedTree, t2::RootedTree)
    offset = first(t1.level_sequence) - first(t2.level_sequence) + 1
    level_sequence = vcat(t1.level_sequence, t2.level_sequence .+ offset)
    return rootedtree(level_sequence)
end

"""
    butcher_product!(t, t1, t2)

Compute the non-associative Butcher product `t = t1 ∘ t2` of rooted trees
in-place. It is formed by adding an edge from the root of `t1` to the root
of `t2`.

# Arguments

- `t::RootedTree`: Mutable destination with enough storage for the result.
- `t1::RootedTree`: Left factor of the Butcher product.
- `t2::RootedTree`: Right factor of the Butcher product.

# Returns

- `RootedTree`: The mutated destination `t`, in canonical representation.

# Examples

```jldoctest
julia> t = rootedtree([1]);

julia> butcher_product!(t, rootedtree([1]), rootedtree([1]));

julia> butcher_representation(t)
"[τ]"
```

See also [`∘`](@ref) (available as `\\circ` plus TAB).

Reference: Section 301 of
- Butcher, John Charles.
  Numerical methods for ordinary differential equations.
  John Wiley & Sons, 2016.
"""
function butcher_product!(
        t::RootedTree,
        t1::RootedTree, t2::RootedTree
    )
    offset = first(t1.level_sequence) - first(t2.level_sequence) + 1

    unsafe_resize!(t, order(t1) + order(t2))
    i = firstindex(t.level_sequence)
    j = firstindex(t1.level_sequence)
    while j <= lastindex(t1.level_sequence)
        t.level_sequence[i] = t1.level_sequence[j]
        i += 1
        j += 1
    end
    j = firstindex(t2.level_sequence)
    while j <= lastindex(t2.level_sequence)
        t.level_sequence[i] = t2.level_sequence[j] + offset
        i += 1
        j += 1
    end

    canonical_representation!(t)
    return t
end

"""
    butcher_representation(t::RootedTree)

Return the representation of `t::RootedTree` introduced by Butcher as a string.
Thus, the rooted tree consisting whose only vertex is the root itself is
represented as `τ`. The representation of other trees is defined recursively;
if `t₁, t₂, ... tₙ` are the [`subtrees`](@ref) of the rooted tree `t`, it is
represented as `t = [t₁ t₂ ... tₙ]`. If multiple subtrees are the same, their
number of occurrences is written as a power.

# Arguments

- `t::RootedTree`: Rooted tree to represent.
- `normalize::Bool=true`: Whether repeated leaf subtrees should be written as
  superscript powers.

# Returns

- `String`: Butcher bracket representation of `t`.

# Examples

```jldoctest
julia> rootedtree([1, 2, 3, 2]) |> butcher_representation
"[[τ]τ]"

julia> rootedtree([1, 2, 3, 3, 2]) |> butcher_representation
"[[τ²]τ]"
```

# References

Section 300 of
- Butcher, John Charles.
  Numerical methods for ordinary differential equations.
  John Wiley & Sons, 2008.
"""
function butcher_representation(t::RootedTree, normalize::Bool = true)
    if order(t) == 0
        return "∅"
    elseif order(t) == 1
        return "τ"
    end

    result = ""
    for subtree in SubtreeIterator(t)
        result = result * butcher_representation(subtree, normalize)
    end
    result = "[" * result * "]"

    if normalize
        # normalize the result by grouping repeated occurrences of τ
        # TODO: Decide whether powers should also be used for subtrees,
        #       e.g., "[[τ]²]" instead of "[[τ][τ]]"
        #       for rootedtree([1, 2, 3, 2, 3]).
        #       Currently, powers are only used for τ.
        for n in order(t):-1:2
            n_str = string(n)
            n_str = replace(n_str, "1" => "¹")
            n_str = replace(n_str, "2" => "²")
            n_str = replace(n_str, "3" => "³")
            n_str = replace(n_str, "4" => "⁴")
            n_str = replace(n_str, "5" => "⁵")
            n_str = replace(n_str, "6" => "⁶")
            n_str = replace(n_str, "7" => "⁷")
            n_str = replace(n_str, "8" => "⁸")
            n_str = replace(n_str, "9" => "⁹")
            n_str = replace(n_str, "0" => "⁰")
            result = replace(result, "τ"^n => "τ" * n_str)
        end
    end

    return result
end

"""
    elementary_differential(t::RootedTree)

Deprecated alias for [`elementary_differential_latexstring`](@ref).

Use [`elementary_differential_latexstring`](@ref) for new code.

# Arguments

- `t::RootedTree`: Rooted tree whose elementary differential is represented.

# Returns

- `LaTeXString`: Deprecated elementary-differential representation.

# Examples

```jldoctest
julia> elementary_differential(rootedtree([1])) isa AbstractString
true
```
"""
function elementary_differential(t::RootedTree)
    Base.depwarn(
        "`elementary_differential(t::RootedTree)` is deprecated; use " *
            "`elementary_differential_latexstring(t)` instead.",
        :elementary_differential
    )
    return elementary_differential_latexstring(t)
end

"""
    elementary_differential_latexstring(t::RootedTree)

Returns the elementary differential as a `LaTeXString`
from the package [LaTeXStrings.jl](https://github.com/JuliaStrings/LaTeXStrings.jl).

# Arguments

- `t::RootedTree`: Rooted tree to represent.

# Returns

- `LaTeXString`: LaTeX representation of the elementary differential.

# Examples

```jldoctest
julia> elementary_differential_latexstring(rootedtree([1])) isa AbstractString
true
```

"""
function elementary_differential_latexstring(t::RootedTree)
    return latexstring(rec_elementary_differential(t))
end

# Function used to go recursively through the RootedTree
# to generate the elementary differential of the tree.
function rec_elementary_differential(t::RootedTree)
    subtree_strings = String[]
    for subtree in SubtreeIterator(t)
        push!(subtree_strings, rec_elementary_differential(subtree))
    end
    k = length(subtree_strings)
    if k == 0 # Special-Case: No Subtree
        return "f"
    elseif k == 1 # Special-Case: Just 1 Subtree. No () needed
        return "f^{\\prime}" * subtree_strings[1]
    end
    if k in (2, 3) # For first, second and third derivative \prime is used. For the rest just the number of the derivative
        el_diff = "f^{$("\\prime"^k)}("
    else
        el_diff = "f^{($(k))}("
    end
    for s in subtree_strings[1:(end - 1)]
        el_diff *= s * ", "
    end
    el_diff *= subtree_strings[end] * ")"
    return el_diff
end

"""
    elementary_weight_latexstring(t::RootedTree)

Returns the elementary_weight as a `LaTeXString`
from the package [LaTeXStrings.jl](https://github.com/JuliaStrings/LaTeXStrings.jl).

# Arguments

- `t::RootedTree`: Rooted tree to represent.

# Returns

- `LaTeXString`: LaTeX representation of the elementary weight.

# Examples

```jldoctest
julia> elementary_weight_latexstring(rootedtree([1])) isa AbstractString
true
```
"""
function elementary_weight_latexstring(t::RootedTree)
    # Creating the alphabet for the indices
    a = collect('d':'z') # all letters except of a,b and c
    p = order(t)
    n = ceil(Int, p / 23)
    alphabet = String[]
    # if the tree could need more than the 23 available letters, the letter get a number as a suffix
    if n == 1
        alphabet = [string(letter) for letter in a]
    else
        for i in 1:n
            alphabet = vcat(alphabet, [letter * string(i) for letter in a])
        end
    end

    substrings = String[]
    first_index = splice!(alphabet, 1)
    indices = [first_index]

    substring, idx, _ = elm_weights_rec!(t, first_index, alphabet) # Call the recursive function
    indices = vcat(indices, idx)
    push!(substrings, substring)

    pushfirst!(substrings, "\\sum_{$(join(indices, ", "))}b_{$(first_index)}")
    return latexstring(join(substrings))
end

# Function used to go recursively through the RootedTree
# to generate the elementary weight of the tree.
function elm_weights_rec!(t::RootedTree, last_index, a)
    alphabet = copy(a)
    # leaf-node
    if length(t.level_sequence) == 1 && t.level_sequence[1] != 1
        return "c_{$(last_index)}", [], alphabet
    else
        substrings = String[]
        indices = String[]
        if t.level_sequence[1] != 1 # Specialcase: Complete Tree
            push!(substrings, "a_{$(last_index),$(alphabet[1])}")
            index = splice!(alphabet, 1)
            push!(indices, index)
        else
            index = last_index
        end
        # counting identical trees
        prev_tree = 0
        tree_count = 1
        for subtree in SubtreeIterator(t)
            if subtree == prev_tree
                tree_count += 1
                continue
                # When reaching the last one of identical trees, the substring gets the number of trees as an exponent
            elseif tree_count > 1
                substrings[end] = "($(substrings[end]))^{$tree_count}"
            end
            prev_tree = copy(subtree)
            tree_count = 1
            substring, idx, alphabet = elm_weights_rec!(subtree, index, alphabet)
            indices = vcat(indices, idx)
            push!(substrings, substring)
        end
        # Specialcase: The identical trees were the last ones
        if tree_count > 1
            if length(prev_tree.level_sequence) == 1
                substrings[end] = "$(substrings[end])^{$tree_count}"
            else
                substrings[end] = "($(substrings[end]))^{$tree_count}"
            end
        end
        return join(substrings), indices, alphabet
    end
end

include("colored_trees.jl")
include("latexify.jl")
include("plot_recipes.jl")
include("time_integration_methods.jl")
include("NPRKTrees.jl")

@setup_workload begin
    @compile_workload begin
        t = RootedTree(Int[1, 2, 3, 2], true)
        butcher_representation(t)
        order(t)
        symmetry(t)

        A = [0 0; 1 // 2 0]
        b = [1 // 2, 1 // 2]
        rk = RungeKuttaMethod(A, b)
        elementary_weight(t, rk)

        for tree in RootedTreeIterator(3)
            order(tree)
        end

        colored = ColoredRootedTree(Int[1, 2], Bool[false, true], true)
        symmetry(colored)
        ark = AdditiveRungeKuttaMethod([A, A], [b, b])
        residual_order_condition(colored, ark)
    end
end

function initialize_thread_buffers!(buffers::Vector{Vector{T}}) where {T}
    resize!(buffers, Threads.nthreads())
    for index in eachindex(buffers)
        buffers[index] = Vector{T}(undef, BUFFER_LENGTH)
    end
    return nothing
end

function __init__()
    initialize_thread_buffers!(CANONICAL_REPRESENTATION_BUFFER)
    initialize_thread_buffers!(PARTITION_ITERATOR_BUFFER_FOREST_T)
    initialize_thread_buffers!(PARTITION_ITERATOR_BUFFER_FOREST_T_COLORS)
    initialize_thread_buffers!(PARTITION_ITERATOR_BUFFER_FOREST_LEVEL_SEQUENCE)
    initialize_thread_buffers!(PARTITION_ITERATOR_BUFFER_FOREST_COLOR_SEQUENCE)
    initialize_thread_buffers!(PARTITION_ITERATOR_BUFFER_SKELETON)
    initialize_thread_buffers!(PARTITION_ITERATOR_BUFFER_SKELETON_COLORS)
    initialize_thread_buffers!(PARTITION_ITERATOR_BUFFER_EDGE_SET)
    initialize_thread_buffers!(PARTITION_ITERATOR_BUFFER_EDGE_SET_TMP)

    return nothing
end
# explicit precompilation
include("precompile.jl")

end # module

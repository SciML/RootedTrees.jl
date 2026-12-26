using Test
using RootedTrees

# Lobatto IIIA-IIIB pair with three stages
A1 = [0 0 0; 5 // 24 1 // 3 -1 // 24; 1 // 6 2 // 3 1 // 6]
A2 = [1 // 6 -1 // 6 0; 1 // 6 1 // 3 0; 1 // 6 5 // 6 0]
bvec = [1 // 6, 2 // 3, 1 // 6]
cvec = [0, 1 // 2, 1]
s = 3
A_nprk = [A1[i, j] // s + A2[i, k] // s - cvec[i] // s^2 for i in 1:s, j in 1:s, k in 1:s]
b_diagonal = [i == j ? bvec[i] : 0 // 1 for i in 1:s, j in 1:s]
b_dense = [bvec[i] // s + bvec[j] // s - 1 // s^2 for i in 1:s, j in 1:s]

@testset "ark_trees and nprk_trees" begin
    # Chain and fork are the only shapes up to order three. A chain has
    # n^order colorings, a fork has n choices for the root color and an
    # unordered pair of leaf colors.
    @test length.(ark_trees.(2, 1:3)) == [2, 4, 14]
    @test length.(nprk_trees.(2, 1:3)) == [1, 2, 7]
    @test length.(nprk_trees.(1, 1:3)) == [1, 1, 2]
    @test length(ark_trees(1, 4)) == 4
    @test length(nprk_trees(3, 2)) == 3

    @test all(t -> all(in(1:2), t.color_sequence), ark_trees(2, 3))
    @test sort([only(t.color_sequence) for t in ark_trees(3, 1)]) == [1, 2, 3]
    @test all(t -> t.color_sequence[1] == 0 && all(in(0:1), t.color_sequence), nprk_trees(2, 3))

    @test_throws DomainError ark_trees(0, 2)
    @test_throws DomainError ark_trees(2, 0)
    @test_throws DomainError nprk_trees(0, 2)
    @test_throws DomainError nprk_trees(2, 0)
end

@testset "get_parent_index" begin
    @test RootedTrees.get_parent_index([1, 2, 3, 2], 1) == 0
    @test RootedTrees.get_parent_index([1, 2, 3, 2], 2) == 1
    @test RootedTrees.get_parent_index([1, 2, 3, 2], 3) == 2
    @test RootedTrees.get_parent_index([1, 2, 3, 2], 4) == 1
    @test RootedTrees.get_parent_index([1, 2, 3, 3, 2, 3], 6) == 5
end

@testset "is_multi_colored" begin
    @test !is_multi_colored(rootedtree([1], [0]), true)
    @test !is_multi_colored(rootedtree([1, 2], [0, 1]), true)
    @test !is_multi_colored(rootedtree([1, 2, 3], [0, 1, 1]), true)
    @test is_multi_colored(rootedtree([1, 2, 3], [0, 0, 1]), true)
    @test !is_multi_colored(rootedtree([1, 2, 3], [1, 1, 1]), false)
    @test is_multi_colored(rootedtree([1, 2, 3], [1, 1, 2]), false)
    @test is_multi_colored(rootedtree([1, 2, 3], [2, 1, 1]), false)
end

@testset "is_color_branching" begin
    @test is_color_branching(rootedtree([1, 2, 2], [0, 0, 1]))
    @test !is_color_branching(rootedtree([1, 2, 2], [0, 1, 1]))
    @test !is_color_branching(rootedtree([1, 2, 3], [0, 0, 1]))
    # leaves with different colors but different parents
    @test !is_color_branching(ColoredRootedTree([1, 2, 3, 2, 3], [0, 0, 0, 0, 1], true))
    @test is_color_branching(ColoredRootedTree([1, 2, 3, 2, 3], [0, 0, 0, 1, 0], true))

    for t in nprk_trees(2, 3)
        @test is_color_branching(t) == (
            order(t) == 3 && t.level_sequence == [1, 2, 2] &&
                t.color_sequence[2] != t.color_sequence[3]
        )
    end
end

@testset "elementary_weight_nprk2 and residual_nprk2" begin
    @testset "Lobatto IIIA-IIIB" begin
        mixed_fork = rootedtree([1, 2, 2], [0, 0, 1])
        @test elementary_weight_nprk2(A_nprk, b_diagonal, mixed_fork) == 1 // 3
        @test elementary_weight_nprk2(A_nprk, b_dense, mixed_fork) == 1 // 4
        @test residual_nprk2(A_nprk, b_dense, mixed_fork) == 1 // 12

        for order in 1:3, t in nprk_trees(2, order)
            @test residual_nprk2(A_nprk, b_diagonal, t) == 0
            if t != mixed_fork
                @test residual_nprk2(A_nprk, b_dense, t) == 0
            end
        end
    end

    @testset "weight follows the edges of the tree" begin
        A = zeros(Int, 2, 2, 2)
        A[1, 1, 1] = 1
        A[2, 1, 2] = 2
        b = zeros(Int, 2, 2)
        b[1, 2] = 1
        t = ColoredRootedTree([1, 2, 3, 2], [0, 0, 1, 1], true)
        @test elementary_weight_nprk2(A, b, t) == 2
    end

    @testset "one stage" begin
        A = fill(2 // 3, 1, 1, 1)
        b = fill(1 // 2, 1, 1)
        @test elementary_weight_nprk2(A, b, rootedtree([1], [0])) == 1 // 2
        @test elementary_weight_nprk2(A, b, rootedtree([1, 2], [0, 0])) == 1 // 3
        @test elementary_weight_nprk2(A, b, rootedtree([1, 2], [0, 1])) == 1 // 3
        @test elementary_weight_nprk2(A, b, rootedtree([1, 2, 2], [0, 1, 0])) == 2 // 9
    end

    @testset "invalid arguments" begin
        A = ones(2, 2, 2)
        trees = (rootedtree([1], [0]), rootedtree([1, 2], [0, 0]))
        for t in trees
            @test_throws ArgumentError elementary_weight_nprk2(A, [0.5, 0.5], t)
            @test_throws ArgumentError elementary_weight_nprk2(A, ones(3, 3), t)
            @test_throws ArgumentError elementary_weight_nprk2(A, ones(1, 1), t)
            @test_throws ArgumentError elementary_weight_nprk2(ones(2, 2), ones(2, 2), t)
            @test_throws ArgumentError elementary_weight_nprk2(ones(2, 2, 3), ones(2, 2), t)
        end
        @test_throws ArgumentError elementary_weight_nprk2(A, ones(2, 2), rootedtree([1, 2], [0, 2]))
    end

    @testset "coefficient arithmetic is preserved" begin
        A = fill(big"1.0", 1, 1, 1)
        b = fill(1 + big"2.0"^-80, 1, 1)
        @test residual_nprk2(A, b, rootedtree([1], [0])) == big"2.0"^-80

        A = fill(1 // 3, 1, 1, 1)
        b = fill(1 // 2, 1, 1)
        @test elementary_weight_nprk2(A, b, rootedtree([1, 2], [0, 0])) isa Rational
        @test elementary_weight_nprk2(fill(1.0f0, 1, 1, 1), fill(1.0f0, 1, 1), rootedtree([1, 2], [0, 0])) isa Float32
    end
end

@testset "ark_trees with elementary_weight" begin
    b = [[1 // 3], [1 // 5]]
    A = [fill(2 // 7, 1, 1), fill(3 // 11, 1, 1)]
    ark = AdditiveRungeKuttaMethod(A, b)

    for t in ark_trees(2, 1)
        root = only(t.color_sequence)
        @test elementary_weight(t, ark) == only(b[root])
    end

    for t in ark_trees(2, 2)
        root, child = t.color_sequence
        @test elementary_weight(t, ark) == only(b[root]) * only(A[child])
    end

    for t in ark_trees(2, 3)
        @test elementary_weight(t, ark) isa Rational
    end
end

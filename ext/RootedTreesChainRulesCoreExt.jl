module RootedTreesChainRulesCoreExt

using ChainRulesCore: ChainRulesCore, HasReverseMode, RuleConfig, rrule_via_ad
using RootedTrees: dense_derivative_weight, _generic_derivative_weight

ChainRulesCore.rrule(
    config::RuleConfig{>:HasReverseMode}, ::typeof(dense_derivative_weight), t, method
) = rrule_via_ad(config, _generic_derivative_weight, t, method)

end # module

---
applyTo: "**/*.sv,**/*.v"
---

# SystemVerilog Module Port Connections

In project-owned `.sv` and `.v` files outside `addins/`, module port connections must use a direct signal reference or a standalone literal constant. Direct references may be hierarchical and may use bit- or part-selects. Do not use computed expressions such as ternaries, concatenations, operators, function calls, or casts as port actuals; compute the value into a named signal before the instantiation instead. This applies to named and positional port connections, but not parameter overrides.

Apply this rule to new and modified connections. Do not rewrite existing connections solely to satisfy this rule.

For the repository instruction-file format, see [Creating path-specific custom instructions](https://docs.github.com/en/copilot/how-tos/copilot-in-your-ide/customize-copilot/configure-custom-instructions/add-repository-instructions-in-your-ide#creating-path-specific-custom-instructions).

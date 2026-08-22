# SCOPE — `terraform-azurerm-resource-group-policy-exemption`

Authored alongside the `.tf` files, as a lightweight standalone contract.

## Design intent

Exempt a resource group from an Azure Policy assignment, and make the exemption reviewable.

**An exemption does not fix anything.** It stops the assignment being evaluated at this scope, so the resources underneath leave the compliance report rather than appearing in it and passing. Everything else about the module follows from that: `exemption_category`, `description` and `expires_on` are not decorative metadata but the only record of why a control was switched off and the only material a later reader has to judge whether it should still be.

Azure offers exemptions at **four scopes as four separate resource types**, and this library has one module for each. They are not interchangeable and cannot be swapped by changing a variable. This one is the third-narrowest.

## In scope

| Resource | Cardinality |
|---|---|
| `azurerm_resource_group_policy_exemption` | single (`this`), named by the caller, so a group may hold several against different assignments |

## Out of scope / consumed by id

- **The resource group** — owned by `terraform-azurerm-resource-group`, consumed as its Resource ID.
- **The policy assignment being exempted** — owned by `terraform-azurerm-policy-assignment` at this scope, or by the subscription- or management-group-scoped assignment modules where the assignment is inherited from above.
- **The policy definition or initiative** the assignment assigns. An exemption exempts from an *assignment*; the definition behind it is not the thing being exempted.
- **The other three exemption scopes**, each a separate Azure resource type with its own module.
- **Whether the exemption is still justified.** The module can record an expiry and a justification; only a person can act on them, and the module deliberately does not try to judge whether a date has passed.

## Consumes

| Input | Type | Source module |
|---|---|---|
| `resource_group_id` | `string` | `terraform-azurerm-resource-group` → `id` |
| `policy_assignment_id` | `string` | `terraform-azurerm-policy-assignment` → `id` |
| `policy_definition_reference_ids` | `list(string)` | `terraform-azurerm-policy-set-definition` → `policy_definition_reference_ids` |

## 🔑 Required Azure RBAC Roles / Permissions

| Action | Role | Scope |
|---|---|---|
| Create / update / delete the exemption | **Resource Policy Contributor**, or a custom role with `Microsoft.Authorization/policyExemptions/*` | The resource group |
| Read it for `plan` | **Reader** | The resource group |
| Read the assignment being exempted | **Reader** | Wherever the assignment lives |

🔴 **The interesting question here is governance rather than RBAC.** Anyone who can write an exemption at this scope can switch off a compliance control for a whole resource group, and the built-in role that permits it travels with ordinary policy-management duties. Separating *who may assign policy* from *who may exempt from it* is a deliberate organisational act; Azure does not do it for you, and neither can this module.

✅ **No secret is involved.** The resource accepts none and emits none.

## Azure Prerequisites

- `Microsoft.Authorization` is built in; nothing to register.
- An existing resource group.
- An existing policy assignment at or above this scope. Azure rejects an assignment that does not reach here, and nothing offline can check it.
- Where the assignment assigns an initiative and the exemption is to be narrowed, the reference IDs used inside that initiative.
- A review process that acts on `expires_on`.

## Emits

| Output | Description | Consumed by |
|---|---|---|
| `id` | The exemption's Resource ID | downstream references |
| `name` | The exemption's name | review |
| `resource_group_id`, `subscription_id`, `resource_group_name` | The scope, raw and parsed | a compliance report |
| `policy_assignment_id`, `exemption_category`, `expires_on` | The configuration as stored | review |
| `never_expires`, `has_expiry` | Whether the suppression is time-boxed, in both directions | policy `check` blocks |
| `exempts_whole_assignment`, `exempted_reference_count`, `policy_definition_reference_ids` | How wide the exemption is within the assignment | a `check` block |
| `is_waiver`, `is_mitigated` | Which claim the exemption makes | review |
| `is_undocumented_permanent_waiver` | Waiver + no expiry + no description | a `check` block |
| `has_description`, `has_metadata` | Whether a justification was recorded | review |
| 3 constant facts | Assignment changes replace at this scope; an exemption suppresses rather than fixes; the scope covers the whole group | readers |

21 outputs: 7 passthrough, 11 derived, 3 constant. **None is sensitive** — nothing about this resource is a credential.

## Provider gotchas

- 🔴 **`policy_assignment_id` is force-new HERE but not at every scope.** Resource, resource-group and subscription exemptions replace; the **management-group** exemption updates in place. Three of four one way, one the other, and **nothing in the binary schema shows it** — the fact lives only in each resource's `ForceNew` flag in the Go source.
- 🔴 **`name`, `resource_group_id` and `policy_assignment_id` are force-new; `exemption_category` is not**, so a miscategorised exemption can be corrected in place.
- ⚠️ **The provider validates `name` only as non-empty**, although Azure publishes a rule for `policyExemptions`: 1-64 characters, no `#<>%&:\?/` or control characters, no trailing period or space.
- ⚠️ **`expires_on` round-trips through UTC.** Azure stores the instant and the read formats it back as RFC 3339 in UTC, so a value written with an offset produces a difference on every plan.
- ⚠️ **`metadata` is `Optional + Computed`** — omitting it does not mean empty, because Azure populates its own.
- ⚠️ **`display_name` is capped at 128 and `description` at 512** via `StringLenBetween`.
- ✅ **Create and Update are one upstream function**, gated by `d.IsNewResource()`, so an update is a full `CreateOrUpdate` rather than a patch.
- **No `tags`.**

## Design decisions

- 🔴 **The force-new asymmetry across the four scopes is recorded as a constant output rather than left to prose alone.** It is consequential, invisible in the plan until the plan shows a replacement, and not inferable from any other field — this suite's test for a justified constant. It also protects against the specific failure of a reader generalising from a sibling module, which is exactly what the differing behaviour invites.
- 🔴 **`is_undocumented_permanent_waiver` combines three individually unremarkable facts.** A waiver is ordinary, a missing expiry is ordinary, a missing description is ordinary; together they are the shape an auditor asks about first. A reviewer scanning a plan will not assemble them, so the module does.
- 🔴 **`never_expires` and `has_expiry` are both emitted, deliberately.** They are the same fact in opposite directions, and this suite's rule is to state negated security facts positively so a `check` block can assert a truth rather than a negation. Double negatives are where security reviews go wrong.
- 🔴 **Azure's published naming rule is enforced although the provider does not enforce it.** This is not inventing a constraint: the rule is published by Microsoft for `policyExemptions`, and the provider simply skipped it. Enforcing it moves the failure from an API error to a plan error. The SCOPE names the authority so the check does not read as arbitrary.
- 🔴 **`expires_on` must be written in UTC ending in `Z`, and the reason is mechanical rather than stylistic.** The offset form is accepted, stored as the same instant, and read back as `Z` — a difference on every plan that applying never settles. Rejecting it prevents a perpetual diff; the error message says so rather than asserting a house style.
- 🔴 **The module deliberately does NOT judge whether the expiry has passed.** Terraform has no stable notion of "now": any comparison against the current time changes between plan and apply and causes perpetual churn. The module reports whether a date was set and stops there, which is the honest limit and is stated as such.
- **Secure-by-default does not apply in its usual form.** There is no risky option to close off: every field is either required or descriptive. What the module can do instead is make the *absence* of good practice visible, which is why so many of the outputs are posture flags rather than passthroughs.
- **A policy definition Resource ID in `policy_definition_reference_ids` is rejected.** Those are reference names used inside an initiative, and passing an ID is the probable mistake — it parses cleanly and then silently matches nothing.
- **`metadata` must be a JSON object, not an array or scalar.** `jsondecode` would accept all three; Azure stores a property bag, so the narrower check is the correct one.
- **The variable set matches the two already-authored sibling scopes exactly** — same names, same shapes — so a caller moving between scopes changes the scope argument and nothing else. The validation depth here is greater than in those older siblings, which reflects when they were written rather than a deliberate divergence.

output "id" {
  value       = azurerm_resource_group_policy_exemption.this.id
  description = "The exemption's Azure Resource ID, under `Microsoft.Authorization/policyExemptions` at the resource group's scope."
}

output "name" {
  value       = azurerm_resource_group_policy_exemption.this.name
  description = "The exemption's name."
}

output "resource_group_id" {
  value       = azurerm_resource_group_policy_exemption.this.resource_group_id
  description = "The resource group this exemption applies at. Every resource in the group is covered."
}

output "subscription_id" {
  value       = local.subscription_id
  description = "The subscription the exempted resource group lives in, parsed from `resource_group_id`."
}

output "resource_group_name" {
  value       = local.resource_group_name
  description = "The exempted resource group's name, parsed from `resource_group_id` -- useful for a report that reads better with a name than an ID."
}

output "policy_assignment_id" {
  value       = azurerm_resource_group_policy_exemption.this.policy_assignment_id
  description = "The assignment being exempted."
}

output "exemption_category" {
  value       = azurerm_resource_group_policy_exemption.this.exemption_category
  description = "`Mitigated` or `Waiver`. The two make materially different claims and an auditor reads this field."
}

output "expires_on" {
  value       = azurerm_resource_group_policy_exemption.this.expires_on
  description = "When the exemption stops applying, or an empty value if it never does."
}

output "never_expires" {
  value       = local.never_expires
  description = <<-EOT
    Whether this exemption has no expiry date.

    **`true` is legal, common, and the thing most worth reviewing.** An exemption suppresses a compliance control; one
    with no end date does so until somebody notices, which is usually long after the reason for it has gone. Assert
    this is `false` in a policy `check` block if your organisation requires exemptions to be time-boxed.
  EOT
}

output "has_expiry" {
  value       = local.has_expiry
  description = "The positive form of `never_expires`, for a `check` block that reads better asserting a truth than a negation. Note the module cannot tell whether the date has already PASSED -- Terraform has no stable notion of now that would not itself cause a perpetual diff."
}

output "exempts_whole_assignment" {
  value       = local.exempts_whole_assignment
  description = <<-EOT
    Whether the exemption covers the entire assignment rather than named policy definition references within it.

    Where the assignment assigns an initiative, `true` means **every** policy in that initiative is suppressed at this
    scope -- including the ones nobody intended to exempt. Naming references is the narrower choice.
  EOT
}

output "exempted_reference_count" {
  value       = local.exempted_reference_count
  description = "How many individual policy definition references are exempted. Zero means the whole assignment."
}

output "policy_definition_reference_ids" {
  value       = azurerm_resource_group_policy_exemption.this.policy_definition_reference_ids
  description = "The exempted references, echoed so a policy `check` can assert which ones are suppressed."
}

output "is_waiver" {
  value       = local.is_waiver
  description = "Whether the category is `Waiver` -- the non-compliance is accepted, with no compensating control claimed."
}

output "is_mitigated" {
  value       = local.is_mitigated
  description = "Whether the category is `Mitigated` -- a compensating control is asserted to exist. Emitted separately from `is_waiver` rather than as one flag, because the two make different claims and a check usually cares about one of them specifically."
}

output "is_undocumented_permanent_waiver" {
  value       = local.is_undocumented_permanent_waiver
  description = <<-EOT
    Whether this exemption is a `Waiver`, with no expiry date, and no `description`.

    That combination is legal, applies cleanly, and is the shape an auditor asks about first: risk accepted, forever,
    with no recorded reason. Emitted as a single flag because the three conditions are individually unremarkable and
    only together indicate a problem -- which is exactly the kind of thing a reviewer scanning a plan will not
    assemble on their own.
  EOT
}

output "has_description" {
  value       = local.has_description
  description = "Whether a written justification was recorded."
}

output "has_metadata" {
  value       = local.has_metadata
  description = "Whether caller-supplied metadata was recorded. Note the provider declares `metadata` Optional AND Computed, so `false` means the caller supplied none -- not that the exemption carries none, since Azure populates its own."
}

output "assignment_change_forces_replacement_at_this_scope" {
  value       = true
  description = <<-EOT
    Constant. `policy_assignment_id` is force-new here, so re-pointing an exemption at a different assignment
    destroys and recreates it.

    **This is NOT uniform across the four scopes Azure offers**, which is why it is worth stating rather than
    assuming. Resource, resource-group and subscription scopes all replace; **management-group scope updates the
    field in place**. Three of four behave one way and one behaves the other, and nothing in the schema shows it --
    only the `ForceNew` flag in each resource's Go source.

    The replacement is the safer behaviour: it is visible in the plan.
  EOT
}

output "exemption_suppresses_evaluation_it_does_not_fix_anything" {
  value       = true
  description = <<-EOT
    Constant, and the fact worth stating plainly on this resource.

    An exemption does not change a resource, does not remediate anything, and does not make a configuration
    compliant. It stops the assignment from being **evaluated** at this scope, so the resources underneath simply
    disappear from the compliance report rather than appearing and passing.

    That is why `exemption_category`, `description` and `expires_on` carry more weight here than the usual optional
    metadata: they are the only record of why a control was switched off, and the only thing a later reader has to
    judge whether it should still be.
  EOT
}

output "scope_covers_every_resource_in_the_group" {
  value       = true
  description = <<-EOT
    Constant. This exemption applies at a RESOURCE GROUP, so it covers every resource in that group -- including
    resources added to it later, which nobody exempted deliberately.

    Where a single resource is the problem, `terraform-azurerm-resource-policy-exemption` is a different resource
    type that exempts exactly one. Prefer it when it will do.
  EOT
}

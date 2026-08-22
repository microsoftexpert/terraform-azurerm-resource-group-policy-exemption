locals {
  # The exemption's scope, parsed for review. An exemption is a suppression of a compliance control, so which scope
  # it lands on is the single most consequential thing about it.
  subscription_id     = element(split("/", var.resource_group_id), 2)
  resource_group_name = element(split("/", var.resource_group_id), 4)

  never_expires = var.expires_on == null

  # Reported rather than enforced: the module cannot know today's date -- Terraform has no stable "now" that would
  # not itself cause a perpetual diff -- so it cannot tell whether a date has already passed. What it CAN do is say
  # whether one was set at all.
  has_expiry = !local.never_expires

  exempts_whole_assignment = var.policy_definition_reference_ids == null || length(var.policy_definition_reference_ids) == 0
  exempted_reference_count = var.policy_definition_reference_ids == null ? 0 : length(var.policy_definition_reference_ids)

  is_waiver    = var.exemption_category == "Waiver"
  is_mitigated = var.exemption_category == "Mitigated"

  # A waiver that never expires and carries no written justification is the shape an auditor asks about first.
  is_undocumented_permanent_waiver = local.is_waiver && local.never_expires && var.description == null

  has_description = var.description != null
  has_metadata    = var.metadata != null
}

resource "azurerm_resource_group_policy_exemption" "this" {
  name                 = var.name
  resource_group_id    = var.resource_group_id
  policy_assignment_id = var.policy_assignment_id
  exemption_category   = var.exemption_category

  # Null means the exemption never expires. Emitted as an output so that is visible in review.
  expires_on = var.expires_on

  # Null exempts the assignment as a whole; naming references is the narrower choice.
  policy_definition_reference_ids = var.policy_definition_reference_ids

  display_name = var.display_name
  description  = var.description
  metadata     = var.metadata

  dynamic "timeouts" {
    for_each = var.timeouts != null ? [var.timeouts] : []
    content {
      create = try(timeouts.value.create, null)
      read   = try(timeouts.value.read, null)
      update = try(timeouts.value.update, null)
      delete = try(timeouts.value.delete, null)
    }
  }
}

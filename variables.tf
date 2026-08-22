# ---------------------------------------------------------------------------------------------------------------------
# Primary identity
# ---------------------------------------------------------------------------------------------------------------------

variable "name" {
  description = <<-EOT
    The name of the policy exemption. Required and FORCE-NEW.

    Azure does not publish a single naming rule for exemptions, so these checks mirror what the portal
    and the ARM name grammar enforce: 1 to 64 characters, none of `# < > % & : ? /` or a backslash, and
    no trailing period or space. **The trailing space is the trap** - it is invisible in a configuration
    file and produces a name nobody can match afterwards.

    **THE PROVIDER VALIDATES THIS FIELD NOT AT ALL**, so every check here is the module's own, and they
    are deliberately confined to shapes that cannot be a name rather than to a pattern Azure has not
    published. A value beginning `/subscriptions/` is refused as a pasted Resource ID.

    Name it for the EXEMPTION rather than for the policy. An auditor reading a list of exemptions wants
    to know which risk was accepted; the assignment being excused is already recorded in
    `policy_assignment_id`, and repeating it in the name just makes the list harder to scan.
  EOT
  type        = string

  validation {
    condition     = length(var.name) >= 1 && length(var.name) <= 64
    error_message = "name must be between 1 and 64 characters -- Azure's published limit for policyExemptions."
  }

  validation {
    condition     = !can(regex("[#<>%&:?/\\\\]", var.name))
    error_message = "name may not contain any of the characters #<>%&:?/ or a backslash -- Azure's published restriction for policyExemptions."
  }

  validation {
    condition     = !endswith(var.name, ".") && !endswith(var.name, " ")
    error_message = "name may not end with a period or a space -- Azure's published restriction for policyExemptions."
  }

  validation {
    condition     = !startswith(var.name, "/subscriptions/")
    error_message = "name is a NAME, not a Resource ID."
  }
}

variable "resource_group_id" {
  description = <<-EOT
    The resource group the exemption applies at. Required and FORCE-NEW.

    Give the full `/subscriptions/<sub>/resourceGroups/<name>` form. The pattern is anchored at both ends
    and the module separately refuses any value containing `/providers/`, which is what a RESOURCE ID
    looks like - that is the commonest mistake here, and it would silently exempt the wrong scope if the
    provider accepted it.

    **THIS IS THE SCOPE OF THE EXEMPTION, NOT OF THE ASSIGNMENT**, and the difference is the point of the
    resource. A policy assigned at a subscription or a management group applies to every resource group
    beneath it; this exempts ONE of them. So `policy_assignment_id` will routinely name an assignment
    whose scope is BROADER than this resource group, and that is correct - it is why the module does not
    check the two against each other.

    FORCE-NEW: an exemption cannot be moved between resource groups. Repointing it destroys and recreates
    it, leaving a window in which the group is evaluated against a policy somebody had deliberately
    excused.
  EOT
  type        = string

  validation {
    condition     = can(regex("^/subscriptions/[^/]+/resourceGroups/[^/]+$", var.resource_group_id))
    error_message = "resource_group_id must be a resource group Resource ID of exactly the form \"/subscriptions/<guid>/resourceGroups/<name>\", with no trailing segments. Pass the resource-group module's `id` output, not its `name`."
  }

  validation {
    condition     = !can(regex("/providers/", var.resource_group_id))
    error_message = "resource_group_id points at a resource, not a resource group. To exempt a single resource use terraform-azurerm-resource-policy-exemption, which is a different resource type."
  }
}

variable "policy_assignment_id" {
  description = <<-EOT
    The Resource ID of the policy assignment being exempted. The assignment must sit at or above this exemption's
    scope, so it is normally a resource-group-scoped assignment (wire it from `terraform-azurerm-policy-assignment`'s
    `id` output) or a subscription- or management-group-scoped one inherited from above.

    **Immutable at this scope: changing it forces a new exemption to be created.** That is worth knowing because it
    is NOT true at every scope -- the management-group-scoped exemption updates this field in place. Of the four
    scopes Azure offers, three replace and only management group does not. Here a replacement is visible in the plan,
    which is the safer of the two behaviours.
  EOT
  type        = string

  validation {
    condition     = can(regex("/providers/Microsoft[.]Authorization/policyAssignments/[^/]+$", var.policy_assignment_id))
    error_message = "policy_assignment_id must be a policy assignment Resource ID ending in /providers/Microsoft.Authorization/policyAssignments/<name>. Pass an assignment module's `id` output."
  }

  validation {
    condition     = !can(regex("/policyDefinitions/|/policySetDefinitions/", var.policy_assignment_id))
    error_message = "policy_assignment_id is the ID of an ASSIGNMENT, not of a policy definition or initiative. An exemption exempts a resource from an assignment; the definition it assigns is not the thing being exempted."
  }
  # DELIBERATELY UNANCHORED AT THE START, and it must stay that way. The provider parses this by
  # splitting on the /providers/Microsoft.Authorization/policyAssignments/ marker and treating
  # EVERYTHING BEFORE IT as the assignment's scope - which is legitimately a subscription, a resource
  # group, a management group (whose own ID starts /providers/Microsoft.Management/...), or any
  # resource ID. Anchoring this to ^/subscriptions/ would refuse legal management-group-scoped IDs,
  # and a failed validation blocks terraform destroy as well as apply.
  validation {
    condition     = var.policy_assignment_id == trimspace(var.policy_assignment_id)
    error_message = "policy_assignment_id must carry no leading or trailing whitespace. The provider ACCEPTS padding here - it treats everything before the policyAssignments marker as the assignment's scope, so the padding silently becomes part of that scope - and main.tf sends the value raw. The result is a scope Azure cannot resolve, failing at apply rather than at plan."
  }

  validation {
    condition     = length(regexall("(?i)/providers/microsoft[.]authorization/policyassignments/", var.policy_assignment_id)) == 1
    error_message = "policy_assignment_id must contain the /providers/Microsoft.Authorization/policyAssignments/ marker EXACTLY ONCE. The provider splits the ID on that marker and requires precisely two pieces, so a value carrying it twice - usually two IDs concatenated by accident - is refused. This mirrors the provider's own rule so the error names the argument rather than arriving as a parse failure."
  }
}

variable "exemption_category" {
  description = <<-EOT
    Why this exemption exists. One of:
      Mitigated - the intent of the policy is met through another means (a compensating control).
      Waiver    - the policy is simply not being applied here, with the non-compliance accepted.

    These are not interchangeable in a compliance conversation: "Mitigated" asserts a compensating control exists,
    "Waiver" accepts the risk. Choose the one that is actually true, because an auditor will read this field.

    This is the one required field on the resource that is NOT immutable, so a category can be corrected in place.
  EOT
  type        = string

  validation {
    condition     = contains(["Mitigated", "Waiver"], var.exemption_category)
    error_message = "exemption_category must be one of: Mitigated, Waiver."
  }
}

# ---------------------------------------------------------------------------------------------------------------------
# Expiry -- the only thing that stops an exemption becoming permanent
# ---------------------------------------------------------------------------------------------------------------------

variable "expires_on" {
  description = <<-EOT
    When this exemption stops applying, as an RFC 3339 / ISO 8601 UTC timestamp
    (e.g. "2027-01-01T00:00:00Z"). Leave null for an exemption that never expires.

    An exemption suppresses a compliance control. Left null it does so **forever**, and a permanent exemption tends
    to outlive both the reason for it and the person who added it. The provider makes this optional and so does this
    module -- a date cannot be invented on your behalf -- but treat omitting it as a decision worth defending in
    review rather than a default. The value is emitted as an output so a never-expiring exemption is visible.

    **WRITE IT IN UTC, ENDING IN `Z`.** The documentation says UTC, and the reason it matters is mechanical: Azure
    stores the instant and the provider's read formats it back as RFC 3339 in UTC. An equivalent value written with
    an offset -- "2027-01-01T01:00:00+01:00" -- is accepted, stored as the same instant, and read back as
    "2027-01-01T00:00:00Z", which never matches what you wrote. That is a difference on every plan that no apply
    settles, so this module rejects the offset form.

    Where the exemption covers genuine remediation work, set the date to when that work is due.
  EOT
  type        = string
  default     = null

  validation {
    # timeadd() only accepts an RFC 3339 timestamp, so this rejects a malformed date at plan time.
    condition     = var.expires_on == null ? true : can(timeadd(var.expires_on, "0s"))
    error_message = "expires_on must be an RFC 3339 timestamp, e.g. \"2027-01-01T00:00:00Z\"."
  }

  validation {
    condition     = var.expires_on == null ? true : endswith(var.expires_on, "Z")
    error_message = "expires_on must be written in UTC, ending in \"Z\". An offset such as \"+01:00\" is accepted by Azure but read back as the equivalent UTC instant, producing a difference on every plan that never settles."
  }
}

# ---------------------------------------------------------------------------------------------------------------------
# Optional scoping and documentation
# ---------------------------------------------------------------------------------------------------------------------

variable "policy_definition_reference_ids" {
  description = <<-EOT
    When the exempted assignment assigns a **policy set** (initiative), the reference IDs of the individual policy
    definitions within it that this exemption covers. Defaults to null, which exempts the assignment as a whole.

    Naming specific references is the narrower and usually better choice: exempting a whole initiative because one
    of its policies is inconvenient suppresses every other check it performs. Wire these from the initiative
    module's `policy_definition_reference_ids` output rather than typing strings, so a renamed reference shows up
    as a plan diff instead of an exemption that silently stops applying.

    These are the reference IDs used INSIDE the initiative, not policy definition Resource IDs.
  EOT
  type        = list(string)
  default     = null

  validation {
    condition     = var.policy_definition_reference_ids == null ? true : alltrue([for r in var.policy_definition_reference_ids : length(trimspace(r)) > 0])
    error_message = "every policy_definition_reference_ids entry must be non-empty -- the provider applies StringIsNotEmpty to each one."
  }

  validation {
    condition     = var.policy_definition_reference_ids == null ? true : length(distinct(var.policy_definition_reference_ids)) == length(var.policy_definition_reference_ids)
    error_message = "policy_definition_reference_ids must not contain duplicates."
  }

  validation {
    condition     = var.policy_definition_reference_ids == null ? true : alltrue([for r in var.policy_definition_reference_ids : !startswith(trimspace(r), "/")])
    error_message = "a policy_definition_reference_ids entry is a reference ID used inside the initiative, not a Resource ID. Pass the short reference name, not \"/providers/Microsoft.Authorization/policyDefinitions/...\"."
  }
}

variable "display_name" {
  description = <<-EOT
    A human-readable name shown in the portal alongside the exemption. Optional; at most 128 characters.

    **IT IS NOT THE NAME.** Queries, imports and the Resource ID all use `name`; this field is
    presentation only. A display name that diverges from the real name makes an exemption hard to find
    when somebody goes looking for it by ID, which is how they are usually found.

    Worth setting for the same reason as `description`: an exemption is a decision to tolerate
    non-compliance, and the free-text fields are the only places the reason for that decision is visible
    to whoever reviews it later.
  EOT
  type        = string
  default     = null

  validation {
    condition     = var.display_name == null ? true : (length(var.display_name) >= 1 && length(var.display_name) <= 128)
    error_message = "display_name must be between 1 and 128 characters when set -- the provider applies StringLenBetween(1, 128)."
  }
}

variable "description" {
  description = <<-EOT
    Free-text justification for the exemption. Optional; at most 512 characters.

    **WRITE ONE, AND WRITE THE JUSTIFICATION RATHER THAN THE MECHANISM.** "Exempt from the TLS policy"
    restates what the configuration already says; "Legacy payment gateway cannot negotiate TLS 1.2;
    compensating WAF rule in place; retire by Q3" is what a reviewer actually needs.

    Read it together with `exemption_category`. A `Mitigated` exemption CLAIMS a compensating control
    exists, and this field is the only place that control is named - so a `Mitigated` exemption with no
    description is an unsupported assertion. A `Waiver` with no description and no expiry is worse still;
    the module reports that combination through `is_undocumented_permanent_waiver`.

    Azure imposes no structure here, so a convention requiring a ticket reference or a named approver has
    to be enforced somewhere other than this module.
  EOT
  type        = string
  default     = null

  validation {
    condition     = var.description == null ? true : (length(var.description) >= 1 && length(var.description) <= 512)
    error_message = "description must be between 1 and 512 characters when set -- the provider applies StringLenBetween(1, 512)."
  }
}

variable "metadata" {
  description = <<-EOT
    Arbitrary JSON metadata attached to the exemption, as a string. Optional.

    The module checks the value parses as JSON and decodes to an OBJECT - a bare array or scalar is valid
    JSON and is not what this field is for.

    Useful for the governance fields Azure does not model: an approver, a ticket ID, a review date, an
    owning team. **But nothing enforces or reads them.** A review date recorded here causes nothing to
    happen when it passes, unlike `expires_on`, which actually ends the exemption. If the intent is that
    the exemption should stop applying, that is `expires_on`; metadata is documentation.

    It is stored in plain text and readable by anyone who can read the exemption, so it is not a place
    for anything confidential.
  EOT
  type        = string
  default     = null

  validation {
    condition     = var.metadata == null ? true : can(jsondecode(var.metadata))
    error_message = "metadata must be a valid JSON string. Build it with jsonencode({...}) rather than by hand."
  }

  validation {
    condition     = var.metadata == null ? true : can(keys(jsondecode(var.metadata)))
    error_message = "metadata must be a JSON OBJECT, not an array or a bare scalar -- Azure stores it as a property bag."
  }
}

# ---------------------------------------------------------------------------------------------------------------------
# Universal tail -- this resource type does not support tags, so only timeouts is carried
# ---------------------------------------------------------------------------------------------------------------------

variable "timeouts" {
  description = <<-EOT
    Optional create/read/update/delete timeouts, for example "30m". All four operations exist on this
    resource, and each key is checked independently for a Go duration.

    An exemption is a small metadata object and these operations are quick, so the defaults are rarely
    the problem. The case where a timeout genuinely helps is a large apply creating many exemptions at
    once, where throttling on the Policy API - not the size of any one exemption - is what slows things
    down.

    OBJECT-TYPE CONVERSION SILENTLY DISCARDS A KEY THIS OBJECT DOES NOT DECLARE. A misspelled key is
    accepted, vanishes, and is reported by nothing - not validate, not plan.
  EOT
  type = object({
    create = optional(string)
    read   = optional(string)
    update = optional(string)
    delete = optional(string)
  })
  default = null

  validation {
    condition     = try(var.timeouts.create, null) == null ? true : can(regex("^(0|([0-9]+([.][0-9]+)?(ns|us|ms|s|m|h))+)$", var.timeouts.create))
    error_message = "timeouts.create must be a Go duration such as \"30m\", \"90s\" or \"1h\"."
  }

  validation {
    condition     = try(var.timeouts.read, null) == null ? true : can(regex("^(0|([0-9]+([.][0-9]+)?(ns|us|ms|s|m|h))+)$", var.timeouts.read))
    error_message = "timeouts.read must be a Go duration such as \"5m\"."
  }

  validation {
    condition     = try(var.timeouts.update, null) == null ? true : can(regex("^(0|([0-9]+([.][0-9]+)?(ns|us|ms|s|m|h))+)$", var.timeouts.update))
    error_message = "timeouts.update must be a Go duration such as \"30m\"."
  }

  validation {
    condition     = try(var.timeouts.delete, null) == null ? true : can(regex("^(0|([0-9]+([.][0-9]+)?(ns|us|ms|s|m|h))+)$", var.timeouts.delete))
    error_message = "timeouts.delete must be a Go duration such as \"30m\"."
  }
}

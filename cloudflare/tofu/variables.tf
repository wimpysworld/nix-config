variable "account_id" {
  description = "Cloudflare account ID."
  type        = string
}

variable "state_passphrase" {
  description = "Passphrase that encrypts the OpenTofu state and plans."
  type        = string
  sensitive   = true
}

# Forwarding rules publish private addresses, so they come from a sops secret
# rather than the repository. Keys are "<zone>/<local part>".
variable "email_routing_rules" {
  description = "Email Routing forwarding rules, keyed by zone and local part."
  type = map(object({
    zone_id    = string
    address    = string
    forward_to = list(string)
    name       = optional(string)
    rule_id    = optional(string)
  }))
}

# Bootstrap only: these blocks adopt the resources that already existed when
# this configuration was written. OpenTofu skips an import once the resource is
# in state, so delete this file and imports-dns.json after the first apply.
locals {
  dns_imports = jsondecode(file("${path.module}/imports-dns.json"))
}

import {
  for_each = { for key, id in local.dns_imports : key => id if !strcontains(key, "|SRV ") }
  to       = cloudflare_dns_record.record[each.key]
  id       = each.value
}

import {
  for_each = { for key, id in local.dns_imports : key => id if strcontains(key, "|SRV ") }
  to       = cloudflare_dns_record.srv[each.key]
  id       = each.value
}

import {
  for_each = local.zones
  to       = cloudflare_zone_setting.ssl[each.key]
  id       = "${each.value.zone_id}/ssl"
}

import {
  for_each = { for zone, cfg in local.zones : zone => cfg if try(cfg.email_routing, false) }
  to       = cloudflare_email_routing_settings.zone[each.key]
  id       = each.value.zone_id
}

import {
  for_each = { for key, rule in var.email_routing_rules : key => rule if rule.rule_id != null }
  to       = cloudflare_email_routing_rule.forward[each.key]
  id       = "${each.value.zone_id}/${each.value.rule_id}"
}

import {
  to = cloudflare_ruleset.gotosocial_cache
  id = "zones/${local.gotosocial_zone_id}/f03a27d21baf48178681a51ed09804fa"
}

import {
  to = cloudflare_bot_management.gotosocial
  id = local.gotosocial_zone_id
}

import {
  for_each = local.tunnels
  to       = cloudflare_zero_trust_tunnel_cloudflared.tunnel[each.key]
  id       = "${var.account_id}/${each.value.id}"
}

import {
  for_each = local.tunnels
  to       = cloudflare_zero_trust_tunnel_cloudflared_config.tunnel[each.key]
  id       = "${var.account_id}/${each.value.id}"
}

import {
  for_each = local.r2_buckets
  to       = cloudflare_r2_bucket.bucket[each.key]
  id       = "${var.account_id}/${each.key}/default"
}

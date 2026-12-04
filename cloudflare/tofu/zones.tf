# Each zones/<zone>.yaml file holds one zone's SSL mode, Email Routing switch,
# and every DNS record that Cloudflare does not mark read-only. Email Routing,
# Worker, and R2 custom domains create read-only records, and their owners
# manage those records.
locals {
  zones = {
    for file in fileset("${path.module}/zones", "*.yaml") :
    trimsuffix(file, ".yaml") => yamldecode(file("${path.module}/zones/${file}"))
  }

  # The key hashes the content, so two records of the same type and name stay
  # distinct. A changed content replaces the record.
  dns_records = merge([
    for zone, cfg in local.zones : {
      for record in cfg.records :
      "${zone}|${record.type} ${record.name} ${substr(sha1(try(record.content, "")), 0, 8)}" => merge(record, {
        zone_id = cfg.zone_id
        fqdn    = record.name == "@" ? zone : "${record.name}.${zone}"
      }) if record.type != "SRV"
    }
  ]...)

  srv_records = merge([
    for zone, cfg in local.zones : {
      for record in cfg.records :
      "${zone}|SRV ${record.name} ${record.data.priority} ${record.data.port} ${record.data.target}" => merge(record, {
        zone_id = cfg.zone_id
        fqdn    = "${record.name}.${zone}"
      }) if record.type == "SRV"
    }
  ]...)
}

resource "cloudflare_zone_setting" "ssl" {
  for_each   = local.zones
  zone_id    = each.value.zone_id
  setting_id = "ssl"
  value      = each.value.ssl
}

resource "cloudflare_dns_record" "record" {
  for_each = local.dns_records
  zone_id  = each.value.zone_id
  type     = each.value.type
  name     = each.value.fqdn
  content  = each.value.content
  proxied  = try(each.value.proxied, false)
  ttl      = try(each.value.ttl, 1)
  priority = try(each.value.priority, null)
  comment  = try(each.value.comment, null)
}

resource "cloudflare_dns_record" "srv" {
  for_each = local.srv_records
  zone_id  = each.value.zone_id
  type     = "SRV"
  name     = each.value.fqdn
  ttl      = try(each.value.ttl, 1)
  priority = each.value.data.priority
  data     = each.value.data
}

resource "cloudflare_email_routing_settings" "zone" {
  for_each = { for zone, cfg in local.zones : zone => cfg if try(cfg.email_routing, false) }
  zone_id  = each.value.zone_id
}

# Add Email Routing's managed MX and DKIM records to a zone that moved to it
# from another mail provider. Zones set up in the dashboard already have them.
# The old provider's MX records must go first, so depend on the DNS records.
resource "cloudflare_email_routing_dns" "zone" {
  for_each   = { for zone, cfg in local.zones : zone => cfg if try(cfg.email_routing_dns, false) }
  zone_id    = each.value.zone_id
  depends_on = [cloudflare_dns_record.record]
}

# A zone whose aliases need more than one recipient sends all mail to an Email
# Worker, because an Email Routing rule forwards to one destination only.
resource "cloudflare_email_routing_catch_all" "worker" {
  for_each = { for zone, cfg in local.zones : zone => cfg if try(cfg.email_catch_all_worker, null) != null }
  zone_id  = each.value.zone_id
  name     = "Send all mail to ${each.value.email_catch_all_worker}"
  enabled  = true
  matchers = [{ type = "all" }]
  actions  = [{ type = "worker", value = [each.value.email_catch_all_worker] }]
}

resource "cloudflare_email_routing_rule" "forward" {
  for_each = var.email_routing_rules
  zone_id  = each.value.zone_id
  name     = coalesce(each.value.name, "Forward ${each.value.address}")
  enabled  = true
  matchers = [{ type = "literal", field = "to", value = each.value.address }]
  actions  = [{ type = "forward", value = each.value.forward_to }]
}

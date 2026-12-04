# GoToSocial on wimpysworld.social: edge caching for federation lookups, and
# Bot Fight Mode off, because the Free plan cannot exempt ActivityPub traffic.
locals {
  gotosocial_zone_id = local.zones["wimpysworld.social"].zone_id
}

resource "cloudflare_ruleset" "gotosocial_cache" {
  zone_id = local.gotosocial_zone_id
  name    = "default"
  kind    = "zone"
  phase   = "http_request_cache_settings"

  rules = [
    {
      ref         = "gotosocial_public_keys"
      description = "Cache GoToSocial public keys. Accept varies the cache key and status_code_ttl never caches redirects, because the origin returns a 303 for Accept: text/html with the same 7-day header, and a cached 303 breaks signature checks."
      expression  = "(http.host eq \"wimpysworld.social\" and starts_with(http.request.uri.path, \"/users/\") and ends_with(http.request.uri.path, \"/main-key\"))"
      action      = "set_cache_settings"
      enabled     = true
      action_parameters = {
        cache = true
        edge_ttl = {
          mode            = "respect_origin"
          status_code_ttl = [{ status_code_range = { from = 300 }, value = -1 }]
        }
        vary = {
          default = { action = "bypass" }
          headers = {
            accept            = { action = "passthrough" }
            "accept-encoding" = { action = "normalize" }
          }
        }
      }
    },
    {
      ref         = "gotosocial_discovery"
      description = "Cache GoToSocial WebFinger, host-meta and NodeInfo discovery responses for the origin TTL."
      expression  = "(http.host eq \"wimpysworld.social\" and (http.request.uri.path in {\"/.well-known/webfinger\" \"/.well-known/host-meta\" \"/.well-known/nodeinfo\"} or starts_with(http.request.uri.path, \"/nodeinfo/\")))"
      action      = "set_cache_settings"
      enabled     = true
      action_parameters = {
        cache    = true
        edge_ttl = { mode = "respect_origin" }
      }
    },
  ]
}

resource "cloudflare_bot_management" "gotosocial" {
  zone_id    = local.gotosocial_zone_id
  fight_mode = false
}

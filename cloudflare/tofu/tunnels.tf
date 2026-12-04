# Cloudflare Tunnels with dashboard-style (remote) configuration. The hosts run
# cloudflared with a token from sops, and the ingress rules live here. Ingress
# order matters, so each tunnel lists its rules. Each public hostname also needs
# its CNAME to <id>.cfargotunnel.com in zones/<zone>.yaml.
locals {
  tunnels = {
    gatus-atrius = {
      id      = "e0f2ab9d-a026-4d56-ab47-897801aa720c"
      ingress = [{ hostname = "gatus-atrius.wimpys.world", service = "http://localhost:8741" }]
    }
    gatus-vader = {
      id      = "44b4cb55-0599-4992-93a3-d9f58a64fc84"
      ingress = [{ hostname = "gatus-vader.wimpys.world", service = "http://localhost:8741" }]
    }
    herdr-skrye = {
      id = "070f7266-acd1-445c-9128-90ebda04a95e"
      ingress = [
        { hostname = "herdr-skrye.wimpys.world", service = "http://127.0.0.1:8788" },
        { hostname = "auth-skrye.wimpys.world", service = "http://127.0.0.1:8788" },
      ]
    }
    herdr-zannah = {
      id = "2fc365ae-359c-46fa-9f02-301946b8db15"
      ingress = [
        { hostname = "herdr-zannah.wimpys.world", service = "http://127.0.0.1:8788" },
        { hostname = "auth-zannah.wimpys.world", service = "http://127.0.0.1:8788" },
      ]
    }
    librechat = {
      id      = "1efaa599-51f7-4825-b2fa-3df1233883e6"
      ingress = [{ hostname = "ai.wimpys.world", service = "http://127.0.0.1:3080" }]
    }
    weave = {
      id      = "49acf03b-9085-4d78-a60c-154b54d02406"
      ingress = [{ hostname = "notes.wimpys.world", service = "http://127.0.0.1:8000" }]
    }
  }
}

# The Gatus tunnels kept their IDs and tokens when the primary and watchdog
# instances became two identical instances.
moved {
  from = cloudflare_zero_trust_tunnel_cloudflared.tunnel["gatus"]
  to   = cloudflare_zero_trust_tunnel_cloudflared.tunnel["gatus-atrius"]
}

moved {
  from = cloudflare_zero_trust_tunnel_cloudflared_config.tunnel["gatus"]
  to   = cloudflare_zero_trust_tunnel_cloudflared_config.tunnel["gatus-atrius"]
}

moved {
  from = cloudflare_zero_trust_tunnel_cloudflared.tunnel["watchdog"]
  to   = cloudflare_zero_trust_tunnel_cloudflared.tunnel["gatus-vader"]
}

moved {
  from = cloudflare_zero_trust_tunnel_cloudflared_config.tunnel["watchdog"]
  to   = cloudflare_zero_trust_tunnel_cloudflared_config.tunnel["gatus-vader"]
}

# Keep these imports. OpenTofu skips them while the tunnels are in state, but if
# the state is lost they adopt the existing tunnels. Creating new tunnels would
# change their IDs and break the hosts' tokens and the DNS CNAMEs.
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

resource "cloudflare_zero_trust_tunnel_cloudflared" "tunnel" {
  for_each   = local.tunnels
  account_id = var.account_id
  name       = each.key
  config_src = "cloudflare"
}

resource "cloudflare_zero_trust_tunnel_cloudflared_config" "tunnel" {
  for_each   = local.tunnels
  account_id = var.account_id
  tunnel_id  = cloudflare_zero_trust_tunnel_cloudflared.tunnel[each.key].id
  config = {
    ingress = concat(
      each.value.ingress,
      [{ service = "http_status:404" }],
    )
    warp-routing = { enabled = false }
  }
}

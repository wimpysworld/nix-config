# Caddy directives that offer a loopback-bound Moltis to the tailnet without a
# password. Caddy on NixOS and the Caddy launchd agent on Darwin both use them.
#
# Moltis lets a request through without credentials only when it looks local:
# no forwarding headers, a loopback `Host`, and a loopback source address
# (crates/auth/src/locality.rs, tag 20261023.01). These directives remove the
# forwarding headers and set `Host` to the upstream. Moltis also rejects a
# WebSocket or cross-origin request whose `Origin` differs from `Host`, so the
# directives rewrite the host's own tailnet origin only. Any other origin keeps
# its value, so Moltis still blocks cross-site requests.
#
# `ownOrigin` is the address that browsers use, for example
# "https://zannah.example.ts.net:13443".
{ ownOrigin }:
let
  upstream = "127.0.0.1:13131";
in
''
  @moltisOwnOrigin header Origin ${ownOrigin}
  request_header @moltisOwnOrigin Origin https://${upstream}

  reverse_proxy https://${upstream} {
    header_up Host ${upstream}
    header_up -X-Forwarded-For
    header_up -X-Forwarded-Proto
    header_up -X-Forwarded-Host
    header_up -X-Real-Ip
    header_up -Forwarded
    header_up -Cf-Connecting-Ip
    transport http {
      tls_insecure_skip_verify
    }
  }
''

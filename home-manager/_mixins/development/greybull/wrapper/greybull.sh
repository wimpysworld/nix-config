if [[ $# -eq 1 ]]; then
  case "$1" in
    --help|-h|--version|-V)
      exec @greybull@ "$@"
      ;;
  esac
fi

# A non-empty GREYBULL_API_KEY in the environment overrides the managed secret.
if [[ -z "${GREYBULL_API_KEY:-}" ]]; then
  key_path=@apiKeyPath@
  if [[ ! -r "$key_path" ]] || ! GREYBULL_API_KEY=$(< "$key_path") || [[ -z "$GREYBULL_API_KEY" ]]; then
    printf 'greybull: GREYBULL_API_KEY is unset and its managed secret is unavailable: %s\n' "$key_path" >&2
    exit 3
  fi
  export GREYBULL_API_KEY
fi

exec @greybull@ "$@"

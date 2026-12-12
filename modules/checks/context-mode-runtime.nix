{ ... }:
{
  perSystem =
    {
      pkgs,
      self',
      ...
    }:
    let
      contextMode = self'.packages."context-mode";
    in
    {
      # Run the packaged MCP server with an empty environment and check that
      # it can execute code, index content, and search it.
      checks.context-mode-runtime = pkgs.runCommand "context-mode-runtime" { } ''
        mkdir -p "$TMPDIR/home" "$TMPDIR/work"
        cd "$TMPDIR/work"
        env -i HOME="$TMPDIR/home" \
          ${pkgs.python3}/bin/python -I ${../../nix/check-support/context-mode-mcp-probe.py} \
          ${contextMode}/bin/context-mode-claude-mcp
        touch "$out"
      '';
    };
}

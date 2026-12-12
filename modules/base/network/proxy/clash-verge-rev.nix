{ pkgs, ... }:
let
  mesh = import ../easytier-network.nix;
in
{
  programs.clash-verge = {
    enable = true;
    autoStart = true;
    tunMode = true;
    serviceMode = true;
    group = "users";
  };

  # Verge overwrites TUN fields from Merge/Script with its own mutable settings.
  home-manager.users.nirlvy = { config, lib, ... }: {
    home.activation.clashVergeEasyTierBypass = lib.hm.dag.entryAfter [ "writeBoundary" ] ''
      ${pkgs.python3.withPackages (ps: [ ps.pyyaml ])}/bin/python3 - <<'PY'
      from pathlib import Path
      import os
      import stat
      import sys
      import tempfile
      import yaml

      path = Path("${config.xdg.dataHome}") / "io.github.clash-verge-rev.clash-verge-rev/config.yaml"
      path.parent.mkdir(parents=True, exist_ok=True)
      # Verge fills missing top-level keys on first launch, but does not merge tun.
      original = path.read_text(encoding="utf-8") if path.is_file() else None
      try:
          settings = yaml.safe_load(original) if original is not None else {"tun": {
              "enable": False, "stack": "gvisor", "auto-route": True, "strict-route": False,
              "auto-detect-interface": True, "dns-hijack": ["any:53"],
          }}
          if not isinstance(settings, dict):
              raise ValueError
          tun = settings.setdefault("tun", {})
          if not isinstance(tun, dict):
              raise ValueError
          excluded = tun.setdefault("route-exclude-address", [])
          if not isinstance(excluded, list):
              raise ValueError
      except (yaml.YAMLError, ValueError):
          print("Clash Verge: unexpected config format; bypass not updated", file=sys.stderr)
          sys.exit(0)

      subnet = "${mesh.subnet}"
      if subnet in excluded:
          sys.exit(0)
      excluded.append(subnet)
      backup = path.with_name("config.yaml.before-easytier")
      if original is not None and not backup.exists():
          with open(backup, "x", encoding="utf-8", opener=lambda p, f: os.open(p, f, 0o600)) as b:
              b.write(original)
      with tempfile.NamedTemporaryFile(mode="w", encoding="utf-8", dir=path.parent,
                                       prefix="config.yaml.tmp-", delete=False) as f:
          temp = Path(f.name)
          try:
              f.write(yaml.safe_dump(settings, allow_unicode=True, sort_keys=False))
              f.flush()
              if original is None:
                  try:
                      os.link(temp, path)
                  except FileExistsError:
                      pass  # Verge created its own config concurrently.
              else:
                  os.fchmod(f.fileno(), stat.S_IMODE(path.stat().st_mode))
                  temp.replace(path)
          finally:
              temp.unlink(missing_ok=True)
      PY
    '';
  };
}

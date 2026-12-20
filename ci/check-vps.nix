{ flake, system ? builtins.currentSystem }:
let
  inherit (flake.inputs.nixpkgs) lib;
  # Exercise both listeners and the optional outbound in one configuration.
  inherit (lib.nixosSystem {
    inherit system;
    modules = with flake.nixosModules; [
      vps vps-ec2 { vps.upstreamFile = "/etc/vps/upstream.json"; }
    ];
  }) config pkgs;
  inherit (config.systemd.services) vps-init vps-address sing-box vps-subscription;
  hy2 = config.systemd.services."vps-hysteria2@";
  ready = lib.removeSuffix " %i" hy2.serviceConfig.ExecStartPost;
  # Simulate socket ownership without binding a privileged port in the sandbox.
  probe = pkgs.writeShellScriptBin "ss" ''
    echo "uid:$UID "
  '';
  ip = "203.0.113.10"; # TEST-NET-3

  # Use the real scripts and isolate each unit's LoadCredential files.
  script = unit: pkgs.writeShellScript "check-vps" (builtins.replaceStrings
    [ "/var/lib/" "/etc/vps/" "exec caddy run " ]
    [ "$TMPDIR/var/lib/" "$TMPDIR/etc/vps/" "exec caddy validate " ]
    unit.script);
  credentials = unit: ''
    CREDENTIALS_DIRECTORY=$(mktemp -d)
    ${lib.concatMapStringsSep "\n" (entry:
      let parts = lib.splitString ":" (lib.replaceStrings [ "%i" ] [ ip ] entry);
      in ''cp "$TMPDIR${lib.last parts}" "$CREDENTIALS_DIRECTORY/${lib.head parts}"''
    ) (lib.toList unit.serviceConfig.LoadCredential)}
  '';
  # ExecStartPre renders the credentials and runs sing-box check.
  server = unit: ''
    ${credentials unit}
    sed "s|/run/|$TMPDIR/run/|g" ${unit.serviceConfig.ExecStartPre} > render
    (cd "$CREDENTIALS_DIRECTORY" && bash "$TMPDIR/render")
  '';
in
assert config.services.openssh.settings.PermitRootLogin == "no";
pkgs.runCommand "check-vps" {
  nativeBuildInputs = vps-init.path ++ vps-subscription.path ++ [ pkgs.mihomo ];
} ''
  set -euo pipefail
  umask 077
  cd "$TMPDIR"
  export CREDENTIALS_DIRECTORY
  export RUNTIME_DIRECTORY="$TMPDIR/run/vps-init" STATE_DIRECTORY="$TMPDIR/state"
  mkdir -p "$STATE_DIRECTORY" var/lib etc/vps run/{vps-init,vps-address,sing-box,vps-hysteria2}

  ${script vps-init}
  sha256sum var/lib/vps-credentials/* > identity
  ${script vps-init}
  sha256sum --check identity

  echo '{"type":"socks","tag":"upstream","server":"192.0.2.1","server_port":1080}' > etc/vps/upstream.json
  ${server sing-box}
  cert=var/lib/vps-subscription/certificates/acme-v02.api.letsencrypt.org-directory/${ip}
  mkdir -p "$cert"
  openssl req -x509 -newkey ed25519 -nodes -subj /CN=${ip} -addext subjectAltName=IP:${ip} \
    -keyout "$cert/${ip}.key" -out "$cert/${ip}.crt"
  ${server hy2}
  # Caddy must be able to open the empty marker under the service's 0077 umask.
  (
    export RUNTIME_DIRECTORY="$TMPDIR/run/vps-hysteria2"
    export PATH="${probe}/bin:$PATH"
    umask ${hy2.serviceConfig.UMask}
    ${ready} ${ip}
    test "$(stat -c '%a %s' "$RUNTIME_DIRECTORY/ready-${ip}")" = "644 0"
    test "$(stat -c %a "$RUNTIME_DIRECTORY/config.json")" = 600
  )

  echo ${ip} > etc/vps/public-ip
  ${credentials vps-address}
  RUNTIME_DIRECTORY="$TMPDIR/run/vps-address" ${vps-address.serviceConfig.ExecCondition}
  ${credentials vps-subscription}
  site="$TMPDIR/run/vps-subscription/site"
  RUNTIME_DIRECTORY="$TMPDIR/run/vps-subscription" ${script vps-subscription}
  mihomo -t -d "$site" -f "$site/config.yaml"
  mihomo -t -d "$site" -f "$site/hy2.yaml"

  # Both automatic groups must stay native, including before HY2 is ready.
  for file in config hy2; do
    jq -e --arg file "$file" '
      (["VPS-REALITY"] + (if $file == "hy2" then ["VPS-HY2"] else [] end)) as $native |
      ."proxy-groups" as $g |
      $g[0].proxies == (["VPS-AUTO", "VPS-FAILOVER"] + [.proxies[].name] + ["DIRECT"]) and
      [$g[1:][] | .type] == ["url-test", "fallback"] and
      all($g[1:][]; .proxies == $native and .interval > 0 and .url != null)
    ' "$site/$file.yaml"
  done

  # Syntax checks alone cannot catch a client using the wrong credentials.
  jq -e --slurpfile v run/sing-box/config.json --slurpfile h run/vps-hysteria2/config.json '
    [.proxies[].uuid // empty] == [$v[0].inbounds[].users[].uuid] and
    (.proxies[] | select(.type == "hysteria2") | .password == $h[0].inbounds[0].users[0].password)
  ' "$site/hy2.yaml"

  # A missing subscription token must not block REALITY. A mismatched key must.
  rm var/lib/vps-credentials/subscription-token
  ${script vps-init}
  wg genkey | tr -- "+/" "-_" | tr -d "=" > var/lib/vps-credentials/reality-private-key
  if ${script vps-init}; then exit 1; fi
  touch "$out"
''

{ flake, system ? builtins.currentSystem }:
let
  inherit (flake.inputs) nixpkgs;
  ec2 = nixpkgs.lib.nixosSystem {
    inherit system;
    modules = [
      flake.nixosModules.vps
      flake.nixosModules.vps-ec2
    ];
  };
  inherit (ec2) config pkgs;
  inherit (pkgs) lib;
  services = config.systemd.services;
  mockIP = pkgs.writeShellScriptBin "curl" ''
    case "''${!#}" in
      *ipify*) echo "$IP" ;;
      *) echo "$CHECK" ;;
    esac
  '';
  tcpOnly = (ec2.extendModules {
    modules = [{ vps.hysteria2 = false; }];
  }).config;
  extra = (ec2.extendModules {
    modules = [{
      vps = {
        publicHost = "proxy.example.org";
        upstreamFile = "/etc/vps/upstream.json";
      };
    }];
  }).config.systemd.services;

  # Exercise actual unit scripts and LoadCredential mappings in an isolated tree.
  script = unit: pkgs.writeShellScript "check-vps" (builtins.replaceStrings
    [ "/var/lib/" "/etc/vps/" "exec caddy run " ]
    [ "$TMPDIR/var/lib/" "$TMPDIR/etc/vps/" "exec caddy adapt " ]
    unit.script);
  credentials = unit: lib.concatMapStringsSep "\n" (entry:
    let parts = lib.splitString ":" entry; in
    ''cp "$TMPDIR${lib.replaceStrings [ "%i" ] [ "203.0.113.10" ] (lib.last parts)}" "$CREDENTIALS_DIRECTORY/${lib.head parts}"''
  ) unit.serviceConfig.LoadCredential;
  server = unit: ''
    ${credentials unit}
    sed "s|/run/|$TMPDIR/run/|g" ${unit.serviceConfig.ExecStartPre} > render
    (cd "$CREDENTIALS_DIRECTORY" && bash "$TMPDIR/render")
  '';
  subscription = unit: ''
    ${credentials unit}
    RUNTIME_DIRECTORY="$TMPDIR/run/vps-subscription" ${script unit} > caddy.json
    jq -e '.apps.http.servers[].protocols == ["h1","h2"]' caddy.json
    mihomo -t -d "$site" -f "$site/config.yaml"
  '';
in
assert config.system.build.toplevel.drvPath != "";
assert config.services.openssh.settings.PermitRootLogin == "no";
assert config.services.sing-box.enable && !config.services.mihomo.enable;
assert config.vps.hysteria2 && config.vps.publicHost == null;
assert lib.elem 443 config.networking.firewall.allowedUDPPorts;
assert services."vps-hysteria2@".serviceConfig.WorkingDirectory == "%d";
assert !(tcpOnly.systemd.services ? "vps-hysteria2@");
assert !(tcpOnly.systemd.paths ? "vps-certificate@");
assert !(lib.elem 443 tcpOnly.networking.firewall.allowedUDPPorts);
assert services.sing-box.serviceConfig.AmbientCapabilities == [ "" "CAP_NET_BIND_SERVICE" ];
pkgs.runCommand "check-vps" {
  nativeBuildInputs = services.vps-init.path ++ services.vps-subscription.path
    ++ [ pkgs.mihomo pkgs.sing-box ];
} ''
  set -euo pipefail
  umask 077
  cd "$TMPDIR"
  export RUNTIME_DIRECTORY="$TMPDIR/run/vps-init" STATE_DIRECTORY="$TMPDIR/state"
  export CREDENTIALS_DIRECTORY="$TMPDIR/run/credentials/vps-hysteria2.service"
  site="$TMPDIR/run/vps-subscription/site"
  mkdir -p "$CREDENTIALS_DIRECTORY" "$STATE_DIRECTORY" var/lib etc/vps run/{vps-init,vps-address,sing-box,vps-hysteria2}
  ${script tcpOnly.systemd.services.vps-init}
  test ! -e var/lib/vps-credentials/hysteria2-password
  cp "$RUNTIME_DIRECTORY/node.json" original.json
  ${script services.vps-init}
  cp var/lib/vps-credentials/hysteria2-password hy2-password
  mv var/lib/vps-credentials/subscription-token token
  ${script services.vps-init}
  cmp original.json "$RUNTIME_DIRECTORY/node.json"
  ${server services.sing-box}
  mv token var/lib/vps-credentials/subscription-token
  # The probe must leave the current host alone on disagreement or invalid input.
  sed "s|/etc/vps/|$TMPDIR/etc/vps/|g" ${services.vps-address.serviceConfig.ExecCondition} > address
  probe() {
    PATH="${mockIP}/bin:$PATH" IP="$1" CHECK="$2" RUNTIME_DIRECTORY="$TMPDIR/run/vps-address" bash address
  }
  probe 203.0.113.10 203.0.113.10
  if probe 203.0.113.10 203.0.113.10 || probe 1.2.3.4 1.2.3.5 || probe 999.2.3.4 999.2.3.4; then exit 1; fi
  ${subscription tcpOnly.systemd.services.vps-subscription}
  test ! -e "$site/hy2.yaml"
  certdir=var/lib/vps-subscription/certificates/acme-v02.api.letsencrypt.org-directory
  cert=$certdir/203.0.113.10
  mkdir -p "$cert"
  openssl req -x509 -newkey ed25519 -nodes -subj /CN=203.0.113.10 -addext subjectAltName=IP:203.0.113.10 \
    -keyout "$cert/203.0.113.10.key" -out "$cert/203.0.113.10.crt"
  ${server services."vps-hysteria2@"}
  ${subscription services.vps-subscription}
  mihomo -t -d "$site" -f "$site/hy2.yaml"
  jq -e '.proxies[1] | .type == "hysteria2" and .port == 443 and .sni == "203.0.113.10"
    and ."skip-cert-verify" == false' "$site/hy2.yaml"
  jq -e --slurpfile s run/sing-box/config.json '
    .proxies[0].uuid == $s[0].inbounds[0].users[0].uuid and
    .proxies[0].port == $s[0].inbounds[0].listen_port and
    .rules[0] == "IP-CIDR,203.0.113.10/32,DIRECT,no-resolve" and
    .rules[-1] == "MATCH,VPS" and (.proxies | length == 1)
  ' "$site/config.yaml"

  probe 203.0.113.11 203.0.113.11
  ${subscription services.vps-subscription}
  jq -e '.proxies[0].server == "203.0.113.11"' "$site/config.yaml"
  jq -e '.proxies[1] | .server == "203.0.113.11" and .sni == .server' "$site/hy2.yaml"
  echo 203.0.113.20 > etc/vps/public-ip
  probe 0 0
  test "$(cat run/vps-address/host)" = 203.0.113.20

  ${script extra.vps-init}
  cmp original.json "$RUNTIME_DIRECTORY/node.json"
  echo '{"type":"socks","tag":"upstream","server":"192.0.2.1","server_port":1080,"version":"5"}' > etc/vps/upstream.json
  ${server extra.sing-box}
  cert=$certdir/proxy.example.org
  mkdir -p "$cert"
  openssl req -x509 -newkey ed25519 -nodes -subj /CN=proxy.example.org \
    -keyout "$cert/proxy.example.org.key" -out "$cert/proxy.example.org.crt"
  ${server extra."vps-hysteria2@"}
  ${subscription extra.vps-subscription}
  mihomo -t -d "$site" -f "$site/hy2.yaml"
  jq -e --slurpfile s run/sing-box/config.json --slurpfile h run/vps-hysteria2/config.json '
    .proxies[1].uuid == $s[0].inbounds[0].users[1].uuid and
    .proxies[1].uuid != .proxies[0].uuid and
    .proxies[2].password == $h[0].inbounds[0].users[0].password and
    .proxies[2]."skip-cert-verify" == false and
    .rules[0] == "DOMAIN,proxy.example.org,DIRECT" and
    (."proxy-groups"[0].proxies | index("DIRECT") != null)
  ' "$site/hy2.yaml"
  cp var/lib/vps-credentials/upstream-uuid external-id
  ${script extra.vps-init}
  cmp external-id var/lib/vps-credentials/upstream-uuid
  cmp hy2-password var/lib/vps-credentials/hysteria2-password
  wg genkey | tr -- '+/' '-_' | tr -d '=' > var/lib/vps-credentials/reality-private-key
  if ${script services.vps-init}; then exit 1; fi
  touch "$out"
''

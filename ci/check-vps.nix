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
  # TEST-NET-3 fixtures (RFC 5737). The probe uses a mock curl, never the network.
  initialIP = "203.0.113.10";
  changedIP = "203.0.113.11";
  manualIP = "203.0.113.20";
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
    let
      parts = lib.splitString ":" entry;
      path = lib.replaceStrings [ "%i" ] [ initialIP ] (lib.last parts);
    in
    ''cp "$TMPDIR${path}" "$CREDENTIALS_DIRECTORY/${lib.head parts}"''
  ) unit.serviceConfig.LoadCredential;
  certificate = host: kind: ''
    cert=var/lib/vps-subscription/certificates/acme-v02.api.letsencrypt.org-directory/${host}
    mkdir -p "$cert"
    openssl req -x509 -newkey ed25519 -nodes -subj /CN=${host} -addext subjectAltName=${kind}:${host} \
      -keyout "$cert/${host}.key" -out "$cert/${host}.crt"
  '';
  server = unit: ''
    ${credentials unit}
    sed "s|/run/|$TMPDIR/run/|g" ${unit.serviceConfig.ExecStartPre} > render
    (cd "$CREDENTIALS_DIRECTORY" && bash "$TMPDIR/render")
  '';
  subscription = unit: ''
    ${credentials unit}
    RUNTIME_DIRECTORY="$TMPDIR/run/vps-subscription" ${script unit} > caddy.json
    jq -e '.apps.http.servers[].protocols == ["h1","h2"]' caddy.json
    for profile in "$site"/*.yaml; do
      mihomo -t -d "$site" -f "$profile"
      jq -e '."proxy-groups" == [{name:"VPS",type:"select",proxies:([.proxies[].name] + ["DIRECT"])}]
        and .rules[-1] == "MATCH,VPS"' "$profile"
    done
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
    PATH="${mockIP}/bin:$PATH" IP="$1" CHECK="''${2:-$1}" RUNTIME_DIRECTORY="$TMPDIR/run/vps-address" bash address
  }
  probe ${initialIP}
  if probe ${initialIP} || probe ${changedIP} ${initialIP} || probe 203.0.113.256; then exit 1; fi
  test "$(cat run/vps-address/host)" = ${initialIP}
  ${subscription tcpOnly.systemd.services.vps-subscription}
  test ! -e "$site/hy2.yaml"
  ${certificate initialIP "IP"}
  ${server services."vps-hysteria2@"}
  ${subscription services.vps-subscription}
  jq -e '.proxies[1] | .type == "hysteria2" and .port == 443 and .sni == "${initialIP}"
    and ."skip-cert-verify" == false' "$site/hy2.yaml"
  jq -e --slurpfile s run/sing-box/config.json '
    .proxies[0].uuid == $s[0].inbounds[0].users[0].uuid and
    .proxies[0].port == $s[0].inbounds[0].listen_port and
    .rules[0] == "IP-CIDR,${initialIP}/32,DIRECT,no-resolve" and
    (.proxies | length == 1)
  ' "$site/config.yaml"

  probe ${changedIP}
  ${subscription services.vps-subscription}
  jq -e '.proxies[0].server == "${changedIP}"' "$site/config.yaml"
  jq -e '.proxies[1] | .server == "${changedIP}" and .sni == .server' "$site/hy2.yaml"
  echo ${manualIP} > etc/vps/public-ip
  probe 0 0
  test "$(cat run/vps-address/host)" = ${manualIP}

  ${script extra.vps-init}
  cmp original.json "$RUNTIME_DIRECTORY/node.json"
  echo '{"type":"socks","tag":"upstream","server":"192.0.2.1","server_port":1080,"version":"5"}' > etc/vps/upstream.json
  ${server extra.sing-box}
  ${certificate "proxy.example.org" "DNS"}
  ${server extra."vps-hysteria2@"}
  ${subscription extra.vps-subscription}
  jq -e --slurpfile s run/sing-box/config.json --slurpfile h run/vps-hysteria2/config.json '
    .proxies[1].uuid == $s[0].inbounds[0].users[1].uuid and
    .proxies[1].uuid != .proxies[0].uuid and
    .proxies[2].password == $h[0].inbounds[0].users[0].password and
    .proxies[2]."skip-cert-verify" == false and
    .rules[0] == "DOMAIN,proxy.example.org,DIRECT"
  ' "$site/hy2.yaml"
  cp var/lib/vps-credentials/upstream-uuid external-id
  ${script extra.vps-init}
  cmp external-id var/lib/vps-credentials/upstream-uuid
  cmp hy2-password var/lib/vps-credentials/hysteria2-password
  wg genkey | tr -- '+/' '-_' | tr -d '=' > var/lib/vps-credentials/reality-private-key
  if ${script services.vps-init}; then exit 1; fi
  touch "$out"
''

{ flake, system ? builtins.currentSystem }:
let
  inherit (flake.inputs.nixpkgs) lib;
  native = lib.nixosSystem {
    inherit system;
    modules = [ flake.nixosModules.vps ];
  };
  inherit (native.extendModules {
    modules = [{
      vps.dnsServer = "192.168.0.53";
      vps.upstreamFile = "/etc/vps/upstream.json";
    }];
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
assert config.services.fail2ban.enable && config.services.fail2ban.jails.sshd.settings.enabled;
assert !(config.services.fail2ban.jails ? vps-reality);
assert import ./qq-bot.nix { inherit flake system native; };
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
  # UDP must pass through the same destination checks as web TCP on both
  # listeners, before the optional upstream route is applied.
  jq -e '
    .route.rules as $r |
    $r[0] == {type:"logical",mode:"or",invert:true,action:"reject",rules:[
      {network:"tcp",port:[80,443]}, {network:"udp"}
    ]} and
    $r[1] == {domain:"metadata.google.internal",action:"reject"} and
    $r[2].action == "resolve" and $r[3].action == "reject" and
    (["10.0.0.0/8","127.0.0.0/8","169.254.0.0/16","192.168.0.0/16","::/0"] - $r[3].ip_cidr) == []
  ' run/sing-box/config.json
  jq -e --slurpfile v run/sing-box/config.json '
    .route.rules == $v[0].route.rules[:4]
  ' run/vps-hysteria2/config.json
  # Only the external REALITY identity should resolve through the second exit.
  jq -e --slurpfile h run/vps-hysteria2/config.json '
    .inbounds[0].users[1].name as $user |
    .dns.servers[0].tag == "provider-dns" and
    .dns.servers[1] == {type:"https",tag:"isp-doh",server:"1.1.1.1",detour:"upstream"} and
    .dns.rules == [{auth_user:$user,action:"route",server:"isp-doh"}] and
    .route.rules[-1] == {auth_user:$user,action:"route",outbound:"upstream"} and
    $h[0].dns.servers == [.dns.servers[0]] and ($h[0].dns | has("rules") | not)
  ' run/sing-box/config.json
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
  # Simulate a cached client database without the AI lists. Preserve the
  # protobuf field length and leave the store file untouched.
  LC_ALL=C sed -e 's/GITHUB-COPILOT/XITHUB-COPILOT/g' -e 's/CATEGORY-AI-!CN/XATEGORY-AI-!CN/g' \
    "$site/geosite.dat" > "$TMPDIR/client.dat"
  mv -T "$TMPDIR/client.dat" "$site/geosite.dat"
  mihomo -t -d "$site" -f "$site/config.yaml"
  mihomo -t -d "$site" -f "$site/hy2.yaml"

  # Google Play must use the selected VPS before either CN fallback.
  check_play_route() {
    jq -e '
      .rules | "DOMAIN,services.googleapis.cn,VPS" as $play |
      index($play) as $i |
      $i != null and $i < index("GEOSITE,cn,DIRECT") and
      $i < index("GEOIP,cn,DIRECT,no-resolve") and
      map(select(contains("googleapis.cn"))) == [$play]
    ' "$1"
  }

  # Both variants use manual selectors, with native REALITY first for VPS.
  for file in config hy2; do
    check_play_route "$site/$file.yaml"
    jq -e --arg file "$file" '
      (["VPS-REALITY"] + (if $file == "hy2" then ["VPS-HY2"] else [] end)) as $native |
      ."proxy-groups" as $g |
      ."rule-providers"."vps-ai" as $provider |
      $provider.payload as $ai |
      [$g[].name] == ["VPS","AI"] and all($g[]; .type == "select") and
      $g[0].proxies == ([.proxies[].name] + ["DIRECT"]) and $g[0].proxies[0] == "VPS-REALITY" and
      $g[1].proxies == (["VPS-REALITY-ISP","VPS"] + $native) and
      $provider.type == "inline" and $provider.behavior == "classical" and
      all(.proxies[]; .udp == true and (.type != "vless" or ."packet-encoding" == "xudp")) and
      all(.rules[:-3][]; (contains("NETWORK,UDP") or endswith(",REJECT")) | not) and
      .rules[-3:] == ["AND,((NETWORK,UDP),(RULE-SET,vps-ai)),REJECT",
                      "RULE-SET,vps-ai,AI","MATCH,VPS"] and
      ($ai | length) == ($ai | unique | length) and
      all($ai[]; startswith("DOMAIN") and (split(",") | length) == 2 and (contains(":@") | not)) and
      (["openai.com","claude.ai","gemini.google.com","flow.google.com","aistudio.google.com",
        "generativelanguage.googleapis.com","notebooklm.google.com","githubcopilot.com",
        "copilot.microsoft.com","grok.com","x.ai","perplexity.ai","cursor.com","windsurf.com",
        "openrouter.ai","mistral.ai","midjourney.com","elevenlabs.io","runwayml.com","suno.com"]
       | map("DOMAIN-SUFFIX," + .) - $ai) == [] and
      (["DOMAIN,copilot-proxy.githubusercontent.com","DOMAIN,aiplatform.googleapis.com",
        "DOMAIN,aiplatform.us.rep.googleapis.com","DOMAIN,aiplatform.eu.rep.googleapis.com"] - $ai) == [] and
      any($ai[] | select(startswith("DOMAIN-REGEX,")) | split(",")[1];
          . as $re | "us-central1-aiplatform.googleapis.com" | test($re)) and
      all($ai[] | split(",")[1]; . as $host |
          ["google.com","accounts.google.com","googleapis.com","googleusercontent.com","github.com",
           "youtube.com","huggingface.co","hf.co","hf.space","ollama.com","envato.com",
           "deepseek.com","kimi.ai","moonshot.ai","qwen.ai"] | index($host) == null)
    ' "$site/$file.yaml"
  done

  # Syntax checks alone cannot catch a client using the wrong credentials.
  jq -e --slurpfile v run/sing-box/config.json --slurpfile h run/vps-hysteria2/config.json '
    [.proxies[].uuid // empty] == [$v[0].inbounds[].users[].uuid] and
    (.proxies[] | select(.type == "hysteria2") | .password == $h[0].inbounds[0].users[0].password)
  ' "$site/hy2.yaml"

  # Disabling the exit must work even on a machine with an old upstream UUID.
  ${credentials native.config.systemd.services.vps-subscription}
  RUNTIME_DIRECTORY="$TMPDIR/run/vps-subscription" ${script native.config.systemd.services.vps-subscription}
  for file in config hy2; do
    mihomo -t -d "$site" -f "$site/$file.yaml"
    check_play_route "$site/$file.yaml"
    jq -e '
      ."proxy-groups" as $g |
      [$g[].name] == ["VPS"] and $g[0].type == "select" and
      $g[0].proxies == ([.proxies[].name] + ["DIRECT"]) and $g[0].proxies[0] == "VPS-REALITY" and
      all(.proxies[]; .name != "VPS-REALITY-ISP") and
      (has("rule-providers") | not) and
      all(.proxies[]; .udp == true and (.type != "vless" or ."packet-encoding" == "xudp")) and
      all(.rules[]; (endswith(",AI") or contains("vps-ai") or contains("NETWORK,UDP") or endswith(",REJECT")) | not) and
      .rules[-1] == "MATCH,VPS"
    ' "$site/$file.yaml"
  done

  # A missing subscription token must not block REALITY. A mismatched key must.
  rm var/lib/vps-credentials/subscription-token
  ${script vps-init}
  wg genkey | tr -- "+/" "-_" | tr -d "=" > var/lib/vps-credentials/reality-private-key
  if ${script vps-init}; then exit 1; fi
  touch "$out"
''

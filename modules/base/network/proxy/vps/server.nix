{ config, lib, pkgs, utils, vpsPorts, ... }:
let
  cfg = config.vps;
  singBox = lib.getExe config.services.sing-box.package;
  upstream = cfg.upstreamFile != null;
  port = vpsPorts.proxy;
  denied = [
    "0.0.0.0/8" "10.0.0.0/8" "100.64.0.0/10" "127.0.0.0/8"
    "169.254.0.0/16" "172.16.0.0/12" "192.0.0.0/24" "192.0.2.0/24"
    "192.168.0.0/16" "198.18.0.0/15" "198.51.100.0/24" "203.0.113.0/24" "224.0.0.0/3"
    "::/0"
  ];
  resolver = if cfg.dnsServer == null then {
    type = "https"; tag = "doh"; server = "1.1.1.1";
  } else {
    type = "udp"; tag = "provider-dns"; server = cfg.dnsServer; server_port = 53;
  };
  # Resolve before matching CIDRs, including for a remote outbound.
  policy = {
    log.level = "warn";
    dns = {
      strategy = "ipv4_only";
      servers = [ resolver ];
    };
    outbounds = [{ type = "direct"; tag = "direct"; }];
    route = {
      default_domain_resolver = resolver.tag;
      rules = [
        # Allow UDP and web TCP to continue through the same destination and
        # authenticated exit checks. Do not route UDP directly at this point.
        {
          type = "logical";
          mode = "or";
          rules = [
            { network = "tcp"; port = [ 80 443 ]; }
            { network = "udp"; }
          ];
          invert = true;
          action = "reject";
        }
        { domain = "metadata.google.internal"; action = "reject"; }
        { action = "resolve"; }
        { ip_cidr = denied; action = "reject"; }
      ];
      final = "direct";
    };
  };
  user = name: file: { inherit name; uuid._secret = file; flow = "xtls-rprx-vision"; };
  peer._secret = "/run/vps-init/serverName";
  reality = {
    type = "vless";
    tag = "reality";
    listen = "0.0.0.0";
    listen_port = port;
    users = [ (user "native" "/run/vps-init/uuid") ]
      ++ lib.optional upstream (user "external" "/var/lib/vps-credentials/upstream-uuid");
    tls = {
      enabled = true;
      server_name = peer;
      reality = {
        enabled = true;
        handshake = { server = peer; server_port = 443; };
        private_key._secret = "/run/vps-init/reality-key";
        short_id = [{ _secret = "/run/vps-init/shortId"; }];
      };
    };
  };

  # NixOS's normal pre-start runs as root. Use its own renderer with
  # LoadCredential so neither process needs privileged file access.
  server = name: settings:
    let
      file = "/run/${name}/config.json";
      render = utils.genJqSecretsReplacement { loadCredential = true; } settings file;
      bind = [ "" "CAP_NET_BIND_SERVICE" ];
    in {
      requires = [ "vps-init.service" ];
      after = [ "vps-init.service" ];
      serviceConfig = {
        RuntimeDirectory = name;
        LoadCredential = render.credentials;
        ExecStartPre = lib.mkForce (pkgs.writeShellScript "${name}-config" ''
          set -eu
          # A JSON parser error may otherwise quote a malformed upstream secret.
          (
            ${render.script}
          ) 2>/dev/null
          ${pkgs.jq}/bin/jq -e '
            if .inbounds[0].type == "hysteria2" then
              .inbounds[0].users[0].password | test("^[a-f0-9]{64}$")
            elif (.outbounds | length) > 1 then
              .outbounds[1] | .tag == "upstream" and .type != "direct"
            else true end
          ' ${file} >/dev/null
          ${singBox} check -c ${file} >/dev/null 2>&1 || {
            echo "Invalid ${name} configuration. Check credentials and outbound settings." >&2
            exit 1
          }
        '');
        # Empty assignments first reset the packaged unit's additive capabilities.
        CapabilityBoundingSet = bind;
        AmbientCapabilities = bind;
        IPAddressDeny = denied;
        # The resolver dials its configured IPv4 directly. The /32 exception
        # permits the service's DNS transport without removing any denied CIDR
        # from the proxy route policy, including the resolver's private subnet.
        IPAddressAllow = lib.optional (cfg.dnsServer != null) "${cfg.dnsServer}/32";
        # 1.14 starts its interface monitor even without TUN. No NET_ADMIN needed.
        RestrictAddressFamilies = [ "AF_UNIX" "AF_INET" "AF_NETLINK" ];
        MemoryMax = "200M";
        TasksMax = 96;
      };
    };

  # The instance name is the exact subscription host, including discovered IPv4s.
  host = if cfg.publicHost == null then "%i" else cfg.publicHost;
  verify = if cfg.publicHost == null || builtins.match "[0-9.]+" host != null then "-verify_ip" else "-verify_hostname";
  cert = "/var/lib/vps-subscription/certificates/acme-v02.api.letsencrypt.org-directory/${host}/${host}";
  hy2 = policy // {
    inbounds = [{
      type = "hysteria2";
      listen = "0.0.0.0";
      listen_port = port;
      users = [{ password._secret = "/var/lib/vps-credentials/hysteria2-password"; }];
      tls = {
        enabled = true;
        certificate_path = "cert";
        key_path = "key";
      };
    }];
  };
in
{
  networking.firewall.allowedTCPPorts = [ port ];
  networking.firewall.allowedUDPPorts = lib.optional cfg.hysteria2 port;

  services.sing-box = {
    enable = true;
    settings = policy // {
      inbounds = [ reality ];
      outbounds = policy.outbounds ++ lib.optional upstream { _secret = cfg.upstreamFile; quote = false; };
      # Resolve through the selected exit before applying the shared CIDR restrictions.
      dns = policy.dns // lib.optionalAttrs upstream {
        servers = policy.dns.servers ++ [
          { type = "https"; tag = "isp-doh"; server = "1.1.1.1"; detour = "upstream"; }
        ];
        rules = [{ auth_user = "external"; action = "route"; server = "isp-doh"; }];
      };
      route = policy.route // {
        rules = policy.route.rules ++ lib.optional upstream {
          auth_user = "external"; action = "route"; outbound = "upstream";
        };
      };
    };
  };
  systemd.services.sing-box = lib.mkMerge [
    (server "sing-box" config.services.sing-box.settings)
    # Avoid the package user's D-Bus and polkit permissions for resolved.
    { serviceConfig = { User = lib.mkForce "vps-reality"; Group = lib.mkForce "vps-reality"; }; }
  ];

  # Stop the previous watch and listener when the subscription address changes.
  systemd.services."vps-hysteria2@" = lib.mkIf cfg.hysteria2 (lib.mkMerge [
    (server "vps-hysteria2" hy2)
    {
      path = [ pkgs.iproute2 ];
      bindsTo = [ "vps-certificate@%i.path" ];
      after = [ "vps-certificate@%i.path" ];
      unitConfig.ConditionPathExists = [ "${cert}.crt" "${cert}.key" ];
      serviceConfig = {
        WorkingDirectory = "%d";
        LoadCredential = [ "cert:${cert}.crt" "key:${cert}.key" ];
        ExecCondition = lib.concatStringsSep " " [
          "${pkgs.openssl}/bin/openssl verify -CAfile /etc/ssl/certs/ca-certificates.crt"
          "-untrusted %d/cert -purpose sslserver ${verify} ${host} %d/cert"
        ];
        ExecStart = pkgs.writeShellScript "vps-hysteria2-run" ''
          set -eu
          # Stop if renewal never succeeds. New files trigger a fresh credential snapshot.
          end=$(${pkgs.openssl}/bin/openssl x509 -in "$CREDENTIALS_DIRECTORY/cert" -enddate -noout)
          ttl=$(( $(date -d "''${end#*=}" +%s) - $(date +%s) ))
          (( ttl > 0 )) || exit 1
          exec timeout "$ttl" ${singBox} run -c "$RUNTIME_DIRECTORY/config.json"
        '';
        SuccessExitStatus = [ 124 ];
        RuntimeDirectoryMode = "0711";
        # A started process can still fail to bind. Only advertise our own listener.
        TimeoutStartSec = "20s";
        ExecStartPost = "${pkgs.writeShellScript "vps-hysteria2-ready" ''
          set -eu
          until [[ $(ss -H -4lune 'sport = :${toString port}') == *"uid:$UID "* ]]; do
            kill -0 "$MAINPID" || exit 1
            sleep 0.2
          done
          # Caddy opens this empty marker as a different user. Keep config.json private.
          install -m 0644 /dev/null "$RUNTIME_DIRECTORY/ready-$1"
        ''} %i";
      };
    }
  ]);
  systemd.paths."vps-certificate@" = lib.mkIf cfg.hysteria2 {
    # BindsTo would also restart the old address during a Caddy restart.
    unitConfig.StopPropagatedFrom = "vps-subscription.service";
    after = [ "vps-subscription.service" ];
    wants = [ "vps-hysteria2@%i.service" ];
    pathConfig.PathChanged = [ "${cert}.crt" "${cert}.key" ];
  };
  systemd.services."vps-certificate@" = lib.mkIf cfg.hysteria2 {
    serviceConfig = {
      Type = "oneshot";
      ExecStart = "${pkgs.systemd}/bin/systemctl restart vps-hysteria2@%i.service";
    };
  };
}

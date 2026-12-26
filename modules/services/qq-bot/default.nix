{ config, lib, pkgs, ... }:
let
  cfg = config.services.qqBot;
  useUpstream = cfg.upstreamFile != null;
  astrbot = "docker.io/soulter/astrbot@sha256:d3f4c43eaaee469ac7156a8c28188b7e053a7737dcc877bd648118f78e9135fb";
  neronet = "localhost/neronet:2.3.3-qq3.2.36";
  proxy = "http://10.89.1.4:8181";
  network = {
    requires = [ "qq-network.service" ];
    after = [ "qq-network.service" ];
  };
  base = [ "--network=qq-private" "--cap-drop=ALL" "--security-opt=no-new-privileges" ];
  relay = pkgs.dockerTools.streamLayeredImage {
    name = "localhost/qq-model-proxy";
    config.Entrypoint = [ "${pkgs.sing-box}/bin/sing-box" "run" "-c" "/proxy.json" ];
  };
  init = pkgs.writeShellScriptBin "qq-bot-init" ''
    export PATH=${lib.makeBinPath (with pkgs; [ coreutils curl gawk gnutar gzip jq minisign openssl podman python3 systemd ])}
    export ASTRBOT_IMAGE=${astrbot} NERONET_IMAGE=${neronet}
    export BOOTSTRAP=${./bootstrap.py}
    ${builtins.readFile ./init.sh}
  '';
  login = pkgs.writeShellScriptBin "qq-bot-login" ''
    export PATH=${lib.makeBinPath (with pkgs; [ coreutils curl systemd util-linux python3 ])}
    export PAIR=${./pair.py}
    ${builtins.readFile ./login.sh}
  '';
in {
  options.services.qqBot = {
    enable = lib.mkEnableOption "a private single-account QQ bridge using NeroNet and AstrBot";
    upstreamFile = lib.mkOption {
      type = lib.types.nullOr (lib.types.strMatching "/(etc|run|var/lib)/.+");
      default = null;
      description = "Runtime path to a sing-box outbound tagged upstream for the optional model proxy.";
    };
  };

  config = lib.mkIf cfg.enable {
    assertions = [
      { assertion = pkgs.stdenv.hostPlatform.system == "x86_64-linux";
        message = "services.qqBot uses the pinned amd64 QQ and AstrBot images."; }
    ];
    users.groups.astrbot.gid = 1990;
    users.users.astrbot = {
      uid = 1990; group = "astrbot"; isSystemUser = true; home = "/var/lib/astrbot";
    };
    users.groups.neronet.gid = 1991;
    users.users.neronet = {
      uid = 1991; group = "neronet"; isSystemUser = true; home = "/var/lib/neronet";
    };
    environment.systemPackages = [ init login ];
    systemd.tmpfiles.rules = [
      "d /var/lib/astrbot 0700 astrbot astrbot -"
      "d /var/lib/neronet 0700 neronet neronet -"
      "d /var/lib/qq-bot 0700 root root -"
      "f /var/lib/qq-bot/model.env 0600 root root -"
    ];
    systemd.services.qq-network = {
      description = "Private Podman bridge for QQ";
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        ExecStart = "${pkgs.podman}/bin/podman network create --ignore --disable-dns --subnet=10.89.1.0/24 qq-private";
      };
    };
    systemd.services.podman-astrbot = network // {
      unitConfig.ConditionPathExists = "/var/lib/astrbot/cmd_config.json";
      serviceConfig.RestartSec = "12s";
    };
    systemd.services.podman-neronet = network // {
      unitConfig.ConditionPathExists = "/var/lib/qq-bot/prepared";
      serviceConfig.RestartSec = "15s";
    };
    virtualisation.oci-containers.backend = "podman";
    virtualisation.oci-containers.containers.astrbot = {
      image = astrbot;
      pull = "missing";
      user = "1990:1990";
      ports = [ "127.0.0.1:6185:6185/tcp" "127.0.0.1:6199:6199/tcp" ];
      volumes = [ "/var/lib/astrbot:/AstrBot/data:rw" ];
      environmentFiles = [ "/var/lib/qq-bot/model.env" ];
      environment = {
        HOME = "/AstrBot/data"; TZ = "Asia/Shanghai"; PYTHONDONTWRITEBYTECODE = "1";
      } // lib.optionalAttrs useUpstream { QQ_MODEL_PROXY = proxy; };
      extraOptions = base ++ [
        "--ip=10.89.1.2" "--memory=680m" "--memory-swap=816m" "--cpus=1" "--pids-limit=192"
      ];
    };
    virtualisation.oci-containers.containers.neronet = {
      image = neronet;
      pull = "never";
      user = "1991:1991";
      dependsOn = [ "astrbot" ];
      ports = [ "127.0.0.1:5099:5099/tcp" ];
      volumes = [ "/var/lib/neronet:/data:rw" ];
      environment = { NERONET_VNC = "0"; NERONET_UPDATE_CHECK = "0"; TZ = "Asia/Shanghai"; };
      extraOptions = base ++ [
        "--ip=10.89.1.3" "--add-host=astrbot:10.89.1.2" "--memory=1024m" "--memory-swap=1408m"
        "--shm-size=512m" "--cpus=1.4" "--pids-limit=352" "--stop-timeout=90"
      ];
    };

    # Only the model client can reach this listener. No host port or proxy
    # credentials in the bot containers, logs, flake or store.
    virtualisation.oci-containers.containers.qq-model-proxy = lib.mkIf useUpstream {
      image = "localhost/qq-model-proxy:${relay.imageTag}";
      imageStream = relay;
      pull = "never";
      user = "65534:65534";
      volumes = [ "/run/qq-model-proxy/config.json:/proxy.json:ro" ];
      extraOptions = base ++ [
        "--ip=10.89.1.4" "--read-only" "--memory=96m" "--cpus=0.4" "--pids-limit=48"
      ];
    };
    systemd.services.podman-qq-model-proxy = lib.mkIf useUpstream (network // {
      serviceConfig = {
        LoadCredential = "upstream:${cfg.upstreamFile}";
        RuntimeDirectory = "qq-model-proxy";
        RuntimeDirectoryMode = "0700";
        RestartSec = "15s";
      };
      preStart = ''
        set -eu
        umask 077
        file=/run/qq-model-proxy/config.json
        ${pkgs.jq}/bin/jq -e '
          select(.tag=="upstream" and .type!=null) |
          {log:{level:"error"},
           inbounds:[{type:"http",listen:"10.89.1.4",listen_port:8181}],
           outbounds:[.],
           route:{rules:[
             {source_ip_cidr:["10.89.1.2/32"],domain:["api.openai.com"],port:443,
              action:"route",outbound:"upstream"},
             {action:"reject"}
           ]}}' "$CREDENTIALS_DIRECTORY/upstream" > "$file" 2>/dev/null
        ${pkgs.sing-box}/bin/sing-box check -c "$file" >/dev/null 2>&1
        chown 65534:65534 "$file"
      '';
    });
  };
}

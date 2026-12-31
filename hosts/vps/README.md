# 通用 VPS

所有机器共用 `nixosModules.vps`，重建入口为 `/etc/nixos#vps`。服务端使用 sing-box，客户端可用 Mihomo 或 Clash Party。默认启用 VLESS + Vision + REALITY 和 Hysteria2。REALITY 可以先用，Hysteria2 等当前地址的证书有效后自动启动。

[通用服务](./default.nix) 和[维护脚本](./maintenance/) 适用于已有 NixOS 系统。[KVM 模块](./kvm/) 和[首次安装模板](./template/) 用于单盘重装。使用官方 AMI 的实例直接看 [EC2 部署](#使用-nixos-官方-ami-部署到-ec2)。

## 通用 KVM 首次安装

适用于能用 root SSH 登录、允许 kexec、内存至少 1.5 GiB 的 x86_64 Linux 单系统盘 VPS。管理机可用 Linux 或 WSL，需要能构建 `x86_64-linux`，并已安装 Nix（启用 `nix-command` 和 `flakes`）、Bash、OpenSSH 和 jq。

**安装会清空整块系统盘。** 先备份数据，确认能使用供应商控制台或重装入口。已有 NixOS 的机器请看[防失联更新](#已有-vps-的防失联更新)。KVM 模板支持 BIOS 和 UEFI，自动创建 GPT、BIOS 引导区、512 MiB ESP 和 ext4 根分区，无需手写 `hardware-configuration.nix`。

### 1. 准备密钥并核对原系统

先按[端口表](#登录与端口)配置云防火墙，至少允许管理机访问 TCP 22。在管理机的 Bash 中设置目标地址和私钥路径。将示例地址换成实际地址，已有密钥可以直接使用。

```bash
host=192.0.2.10
key="$HOME/.ssh/id_ed25519"
```

需要新密钥时先把 `key` 设为未占用的路径，运行 `ssh-keygen -t ed25519 -f "$key"`。通过供应商面板授权公钥，或在原系统允许密码登录时运行 `ssh-copy-id -i "$key.pub" "root@$host"`。首次 SSH 连接时从供应商控制台核对主机指纹。

用这把密钥登录一次，确认主机指纹已记录，检查根盘和网络。安装脚本会再次严格核对主机指纹。

```bash
ssh -o IdentitiesOnly=yes -i "$key" "root@$host" 'lsblk -o NAME,SIZE,TYPE,MOUNTPOINTS; ip -br a; ip -4 route'
```

### 2. 自动生成配置并确认安装

每台新机器使用独立目录。原系统已授权指定私钥对应的公钥、磁盘与网络能明确识别时，可直接运行以下命令。

```bash
mkdir my-vps && cd my-vps
nix flake init --refresh -t github:Nirlvy/nixos-config/main#vps
bash install.sh "root@$host" "$key"
```

要同时授权其他设备，在私钥路径后重复使用 `--authorized-key`。例如从 WSL 安装，并加入 Windows 和备用设备的公钥时，在上一步用下面的命令替换安装命令。

```bash
bash install.sh "root@$host" "$key" \
  --authorized-key "/mnt/c/Users/Windows用户名/.ssh/id_ed25519.pub" \
  --authorized-key "$HOME/.ssh/backup.pub"
```

第一把公钥从安装私钥自动提取。每个附加文件可以包含一行或多行普通 OpenSSH 公钥，允许空行和以 `#` 开头的注释。脚本逐行校验、去除密钥注释并去重。私钥、无效公钥和带有 `command=` 等授权选项的条目会被拒绝。只加入可信设备的公钥，每把都能登录管理员账号并免密执行 `sudo`。

模板包含 `flake.nix`、[`local.nix`](./template/local.nix)、[`install.sh`](./template/install.sh) 和 [`detect.py`](./template/detect.py)。管理机通过 Nix 获取锁定版本的 Python，原系统只需 Bash、常用 Linux 工具和支持 JSON 的 `ip`。私钥应放在部署目录外。

脚本通过 SSH 只读检查原系统，在管理机从私钥提取公钥。它只替换 `local.nix` 的三个标记，保留用户名、主机名、备用公钥和其他手写设置。Nix 求值、磁盘和[公钥检查](#登录与端口)通过后，在部署目录保存 `local.nix` 与 `flake.lock`。

| 模板标记 | 自动填写的内容 | 需要核对的事项 |
| --- | --- | --- |
| `# @disk@` | 根分区所属的整盘，优先用 `/dev/disk/by-id/`，没有合适的别名时用设备名 | 忽略 `/dev/zram0` 等内存压缩设备。其余磁盘必须只有一块且承载根文件系统。多盘、RAID、LVM、救援环境等不支持自动安装。 |
| `# @network@` | 根据默认路由、地址和 ifupdown 配置判断 DHCP 或静态 IPv4。静态配置按 MAC 将网卡命名为 `vpswan0`，写入地址、前缀、网关和 DNS。 | 对照供应商控制台检查网络。多网卡、多地址、/32 静态地址、子网外网关或无法判断模式时需手动配置。 |
| `# @key@` | 把安装密钥对应的公钥和附加公钥填入 `vps.authorizedKeys` | 核对公钥总数和本次指定的指纹。首次生成后保留 `# @extra-keys@` 标记，便于后续追加公钥。 |

单个静态 IPv6 地址和同网卡的默认网关会一并写入。动态 IPv6 配合路由器通告时保留自动配置。无法明确识别时脚本会在安装前退出。

**核对目标、磁盘、原网络、新配置、密钥指纹、备份和控制台入口后，再按提示输入 `root@目标地址 整盘路径`。** 输入不匹配会取消安装，已生成的文件保留。确认后脚本核对文件未变，再运行 [nixos-anywhere](https://nix-community.github.io/nixos-anywhere/) 本地构建并安装，SSH 会断开。只有 `flake.nix`、`flake.lock` 和 `local.nix` 会作为部署配置复制到目标机的 `/etc/nixos`。

### 3. 可选的预览和手动配置

想先看配置时，在第 2 步用下面的命令替代安装命令。`--prepare` 会探测并写入本机文件，随后直接退出，不会启动安装器。

```bash
bash install.sh --prepare "root@$host" "$key"
cat local.nix
nix build --no-link .#nixosConfigurations.vps.config.system.build.toplevel
```

已禁用 root SSH 的机器可在独立目录用普通账号预览，例如 `bash install.sh --prepare "vps@$host" "$key" --authorized-key "$HOME/.ssh/backup.pub"`。账号需要能读取磁盘和网络信息。预览仅在管理机当前目录生成文件，请勿在现有部署目录中测试。实际清盘安装仍要求原系统允许 root SSH。

重复运行 `--prepare` 时，可用 `--authorized-key` 追加公钥。已有公钥会保留，同一把不会重复导入。更换安装私钥不会自动授权新身份。要撤销某把公钥，请从 `local.nix` 删除对应条目。手动维护完整列表时删掉密钥标记，确保所有命令行指定的密钥都已在列表中。

确认配置后运行 `bash install.sh "root@$host" "$key"`。脚本会重新检查原系统、磁盘和密钥。自动生成的网络与当前探测结果不一致时，先核查变化原因。换机器请新建部署目录。

需要手动配置某一项时，只替换对应的标记，其他项仍会自动填写。手动接管已生成的网络时，删除以 `# Detected network` 开头的注释并核实下方设置。若静态地址使用 /32 或子网外网关，按供应商要求配置额外路由。手填磁盘必须指向当前系统整盘，手填公钥列表也必须包含安装密钥。

| 配置 | 默认值和用途 |
| --- | --- |
| `vps.username` | 可选，默认 `nirlvy`。以小写字母或下划线开头，后续可含小写字母、数字、下划线和连字符，最长 32 个字符。避开已有系统账号。 |
| `networking.hostName` | 可选，默认 `vps`。设置系统主机名，部署入口始终为 `#vps`。公网地址由 `vps.publicHost` 或自动发现决定。 |
| `vps.consoleAutologin` | KVM 默认开启。`tty1` 和 `ttyS0` 自动登录上述管理员，能打开控制台的人可免密执行 `sudo`。共享面板请设为 `false`。 |
| `vps.dnsServer` | 可选，指定原生出口使用的[服务端 DNS](#可选服务端-dns)。 |
| `vps.upstreamFile` | 可选，安装完成后按[二级出口](#可选二级出口)配置。设置路径会自动启用 AI 策略组和独立 DNS。 |
| `vps.qqBot.enable` | 默认关闭。设置为 `true` 即可在 VPS 上启用[单账号 QQ 模块](../../modules/services/qq-bot/README.md)。首次使用还需初始化和扫码登录。 |
| `vps.qqBot.useUpstream` | 启用 QQ 且设置了 `vps.upstreamFile` 时默认提供内部模型代理。设为 `false` 可单独关闭。 |

已使用临时 QQ 模块的机器，先确认锁定的 `vps-config` 已包含新版模块。在同一份 `local.nix` 里移除 `imports` 中的 `./qq-bot`，保留 `vps.qqBot.enable = true;` 和其他配置。无需复制脚本、重新初始化或迁移账号目录。按[防失联更新](#已有-vps-的防失联更新)验证，确认前保留旧模块目录和配置备份。

假设系统盘为 `/dev/vda` 且供应商支持 DHCP，下面的配置会创建用户 `nirlvy`，将主机命名为 `edge-01`。将公钥占位符替换为完整内容，删除用不到的行。

```nix
{
  disko.devices.disk.main.device = "/dev/vda";
  networking.useDHCP = true;
  networking.hostName = "edge-01";
  # vps.username = "opsadmin";
  vps.authorizedKeys = [
    "ssh-ed25519 ... wsl"
    "ssh-ed25519 ... windows"
  ];
}
```

使用静态 IPv4 时，删掉 `networking.useDHCP = true;`，在同一组花括号中加入以下配置。把 `ens3` 换成 NixOS 下的实际网卡名，并替换所有示例地址。使用 /32 或子网外网关时按供应商要求补充路由。需要 IPv6 时参考模板中的 IPv6 地址和网关示例。

```nix
networking.interfaces.ens3.ipv4.addresses = [{ address = "192.0.2.10"; prefixLength = 24; }];
networking.defaultGateway = { address = "192.0.2.1"; interface = "ens3"; };
networking.nameservers = [ "1.1.1.1" "9.9.9.9" ];
```

支持 KVM 的管理机还可在安装前运行 `nix build --no-link .#nixosConfigurations.vps.config.system.build.installTest`。仓库的 **VPS KVM installation** 工作流分别用 BIOS 验证默认账号、UEFI 验证自定义账号和主机名。

### 4. 验证新系统

重启后通过控制台执行 `ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub` 核对新指纹。确认主机确已重装后，在管理机用 `ssh-keygen -R "$host"` 移除旧记录，首次连接时比对新指纹。自定义过 `vps.username` 时，将下面的 `nirlvy` 换成实际用户名。

```bash
ssh -i "$key" "nirlvy@$host"
```

登录后在服务器上运行以下命令。

```bash
whoami
hostname
sudo -n id -u
ip -4 route
sudo systemctl status sshd sing-box vps-subscription
sudo vps-sub
```

默认情况下，前三条命令应分别显示 `nirlvy`、`vps` 和 `0`。上面的手动配置示例会将主机名改为 `edge-01`。订阅需等待证书签发，详见[订阅与证书](#订阅与证书)。Windows 原生 SSH 和 WSL 如使用别名，分别在各自的 SSH 配置中设置 `HostName` 为公网地址、`User` 为登录账号、`IdentityFile` 为对应私钥路径。

## 已有 VPS 的防失联更新

**旧版首次升级先迁移登录配置。** 备份 `/etc/nixos`（含 `flake.lock`）并保留现有 SSH 会话。在更新锁文件前，编辑 `/etc/nixos/local.nix` 及本机对应副本。

- 保留原账号时显式写入 `vps.username = "vps";`。把原 `users.users.vps.openssh.authorizedKeys.keys` 的公钥列表移到 `vps.authorizedKeys`，删除旧声明。曾使用 `/etc/vps/authorized_keys/vps` 的机器也要迁入公钥。未配置新列表会阻止系统构建。
- 采用新默认账号时，先确认新账号的密钥和免密 sudo 可用，再处理旧账号。改变用户名不会自动迁移家目录、文件所有权或 SSH 别名，也不保证旧账号被删除。需要保留旧账号数据时建议先按上一步保留原名，单独安排迁移。
- KVM 控制台默认自动登录当前配置的管理员。修改自动登录设置后重启验证，已打开的会话不会主动结束。旧版 `install.sh` 仅供当时的首次安装，升级无需再次运行。

当前系统已有 `vps-deploy` 时，在服务器执行以下命令。确认前从另一终端用目标账号和私钥重新连接，检查 `whoami`、`hostname` 和 `sudo -n id -u`。

```bash
sudo nix flake update vps-config --flake /etc/nixos
sudo vps-deploy test
# 另开一个全新的 SSH 连接，核对登录、路由和服务后执行
sudo vps-deploy confirm
```

构建成功后才启动 5 分钟回滚计时并试用新系统。试用期间不修改启动项。激活失败或 SSH 服务异常时立即尝试恢复，失联未确认时由 systemd 定时恢复，也可主动执行 `sudo vps-deploy rollback`。确认只保存试用过的系统。测试期间不要并行运行其他重建命令。回滚只切换系统，不还原本地文件、锁文件或业务数据。旧系统没有这个命令时按[从旧版迁移与手动回滚](#从旧版迁移与手动回滚)操作。

## 带宽和磁盘维护

- 默认使用 TCP BBR 和 FQ，用 `sysctl net.ipv4.tcp_congestion_control net.core.default_qdisc` 查看设置，重启后用 `tc qdisc show` 检查网卡实际队列。HY2 的 QUIC 拥塞控制独立。已安装 iperf3，无常驻测速服务，未额外放行端口。
- 用 `vnstat -i 接口名 -m` 查看本机按月统计的收发流量，账单以供应商为准。
- 默认每周清理超过 14 天的旧代及不再引用的存储路径，启用存储去重，最多并发 1 个构建，每个构建默认 2 核。可在 `local.nix` 覆盖，例如用 `nix.gc.automatic = false;` 关闭自动清理。

## 从旧版迁移与手动回滚

1. 按[登录配置迁移步骤](#已有-vps-的防失联更新)保留或调整管理员账号并迁入公钥。保留 SSH 恢复会话和旧系统代。安全备份 `/etc/nixos`（含锁文件）、`/etc/vps`、`/var/lib/vps-credentials` 和 Caddy 的 `/var/lib/private/vps-subscription`。旧凭据目录必须完整保留，重装系统时在首次启动前还原。已运行过的磁盘含私钥，勿做公开镜像。
2. 云防火墙先增开 **TCP 443 和 UDP 443**，暂留旧的 TCP 18443。确保没有其他服务占用 443。需要保留原订阅 URL 时保留原来的 `/etc/vps/public-ip` 和令牌，确认下文的证书与登录设置。
3. 确认上游版本。模板中的 `inputs.vps-config.url` 默认跟踪 main。测试分支时同时修改模板来源和本机 `inputs.vps-config.url`，合并后改回 main 并更新锁。

```bash
sudo nix flake update vps-config --flake /etc/nixos
sudo nixos-rebuild build --flake /etc/nixos#vps
sudo nixos-rebuild test --flake /etc/nixos#vps
sudo systemctl status vps-init sing-box vps-subscription vps-easytier-discovery
sudo systemctl list-units 'vps-hysteria2@*' 'vps-certificate@*'
sudo vps-sub
```

4. 另开终端测试密钥登录，客户端刷新订阅，确认节点端口为 443 并实际联网。通过后执行 `sudo nixos-rebuild switch --flake /etc/nixos#vps`，再关闭旧云端口。若 URL 已换，重新导入。不要同时启动旧服务。

**回滚** 先确保云端仍允许 TCP 18443。只执行过 `test` 时重启到原系统。已执行 `switch` 时运行 `sudo nixos-rebuild switch --rollback`。还原本地 flake、锁文件、旧版需要的 `/etc/vps/public-ip` 和公钥设置，重启旧订阅并刷新客户端。旧服务继续读取相同的 UUID、密钥和令牌。

## 新装与平台

普通 VPS 保留实际硬件、网络和引导配置。在 `/etc/nixos/flake.nix` 使用下列入口。

```nix
{
  inputs.vps-config.url = "github:Nirlvy/nixos-config/main";
  outputs = { vps-config, ... }: {
    nixosConfigurations.vps = vps-config.inputs.nixpkgs.lib.nixosSystem {
      system = "x86_64-linux";
      modules = [
        vps-config.nixosModules.vps
        ./hardware-configuration.nix
        ./local.nix
      ];
    };
  };
}
```

新装时在挂载好的目标系统上执行 `nixos-generate-config --root /mnt`，在 `/mnt/etc/nixos` 准备上述文件并按[登录与端口](#登录与端口)配置 `local.nix`。确认引导和公钥后执行 `nixos-install --root /mnt --flake /mnt/etc/nixos#vps`。已安装 NixOS 的机器直接重建。保留原系统的 `system.stateVersion`。

### 使用 NixOS 官方 AMI 部署到 EC2

1. 从 [NixOS 官方 AMI 列表](https://nixos.github.io/amis/) 按区域选择 `x86_64` 镜像，核对发布者和镜像 ID。创建实例时选择 SSH 密钥对，允许访问 IMDSv2，在安全组中向管理地址放行 TCP 22，其他端口按下表开放。
2. 从实例系统日志核对 SSH 主机指纹，按[官方首次登录说明](https://wiki.nixos.org/wiki/Install_NixOS_on_Amazon_EC2/en)用 `ssh -i ~/.ssh/KEY root@HOST` 登录。备份 `/etc/nixos`，保留这个会话。**AMI 已安装 NixOS，不要运行会清盘的 KVM 安装脚本。**
3. 在 `/etc/nixos/flake.nix` 使用上面的示例，将 `./hardware-configuration.nix` 换成 AMI 自带的 `./configuration.nix`。确认该文件导入 NixOS 的 `virtualisation/amazon-image.nix`，保留原有引导、文件系统和 `system.stateVersion` 设置。无需引入 `vps-kvm`。
4. 在管理机执行 `ssh-keygen -y -f ~/.ssh/KEY` 获取公钥。参照下节创建 `/etc/nixos/local.nix`，将输出的整行公钥作为字符串填入 `vps.authorizedKeys`。**先填好公钥再试运行**，因为首次应用后将禁止 root 远程登录，实例密钥不会自动授权给新管理员。

在原 root 会话中试运行，先不修改启动项。

```bash
cd /etc/nixos
previous=$(readlink -f /run/current-system)
nix --extra-experimental-features 'nix-command flakes' flake lock
nixos-rebuild test --flake /etc/nixos#vps
```

另开终端执行 `ssh -i ~/.ssh/KEY nirlvy@HOST`（自定义账号时替换 `nirlvy`），确认 `sudo -n id -u` 输出 `0`，核对路由和服务后执行 `sudo nixos-rebuild switch --flake /etc/nixos#vps`。若新会话无法登录，在原会话执行 `"$previous/bin/switch-to-configuration" test` 恢复旧系统。后续按上文的防失联更新流程操作。

## 登录与端口

在 `local.nix` 设置[管理员账号与公钥](./access.nix)。任一公钥都能以该账号登录并免密执行 `sudo`。SSH 只允许公钥登录，禁止 root 登录，保留 Fail2ban。以下示例适用于已有 NixOS 的主机，KVM 首次安装还需配置磁盘及网络。

安装预览和系统构建都会用 `ssh-keygen` 逐条检查 `vps.authorizedKeys` 中的公钥，包括手填的备用公钥。遇到 `Invalid OpenSSH public key` 时，按提示的序号核对密钥，跳过空行和注释。把带 `...` 的示例整行替换为完整公钥。此检查只验证 OpenSSH 能否读取公钥，试运行时仍需用对应私钥另开 SSH 会话验证登录。

```nix
{
  # vps.username = "nirlvy";
  # networking.hostName = "vps";
  vps.authorizedKeys = [
    # 日常公钥、备用公钥
  ];
  # 以下均可选，填入实际值后再取消注释
  # vps.publicHost = "proxy.example.org";
  # vps.hysteria2 = false; # 仅使用 REALITY 时关闭 HY2
  # vps.dnsServer = "192.168.0.53"; # 原生出口可选的供应商 DNS
  # vps.upstreamFile = "/etc/vps/upstream.json"; # 先在 VPS 上创建文件
}
```

默认账号直连用 `ssh nirlvy@公网IP`，指定私钥用 `ssh -i ~/.ssh/id_ed25519 nirlvy@公网IP`。更换公钥时保留原会话，从另一终端验证新密钥后再移除旧公钥。

NixOS 负责主机防火墙及按来源限制新建 TCP 连接。云安全组或供应商防火墙也需放行对应端口，二者都允许才可从外网连接。

| 入站 | 用途 |
| --- | --- |
| TCP 22 | SSH，仅管理员来源和平台恢复通道 |
| TCP 80 | Caddy 的 ACME HTTP-01 验证 |
| TCP 443 | REALITY |
| UDP 443 | Hysteria2 默认放行，关闭后移除 |
| TCP 8443 | Caddy HTTPS 订阅，只使用 HTTP/1.1 和 HTTP/2 |
| TCP/UDP 11010 | EasyTier 公共发现 |

Fail2ban 仅保护 SSH。同一来源在 10 分钟内累计 5 次符合规则的登录失败后，封禁该来源访问 TCP 22 一小时。使用 `sudo fail2ban-client status sshd` 查看。REALITY 握手失败不会触发 IP 封禁。TCP 443 和 8443 仍共用 nftables 的新建连接限制，每个来源每秒 60 个 SYN，允许突发 120 个，超限时丢弃多余的 SYN。

EasyTier 保持独立，无公共入网口令。客户端用自己的网络名和密钥，将 VPS 加为公共 peer。空中继白名单、允许发现 RPC、`disable_relay_data = true`、禁用 TUN 和出口节点。RPC 仅在 127.0.0.1:15888 监听。打洞失败时没有业务数据中继。

## 订阅与证书

部署前阅读 [Let's Encrypt 服务协议](https://letsencrypt.org/repository/)。默认启动会自动发现 IPv4 并由 Caddy 申请短期证书。无域名时也要保证公网 TCP 80 能到达本机。查询用 `sudo vps-sub` 或 `ssh -t nirlvy@公网IP sudo vps-sub`，会先通过回环核验证书和 HTTP 200。链接内含令牌，勿公开。

地址优先级为 `vps.publicHost`、`/etc/vps/public-ip` 中的手动 IPv4、两个 HTTPS 服务一致返回的公网 IPv4。后两种每 15 分钟检查一次，变化时重启订阅、切换 HY2 证书监听，REALITY 保持运行。探测失败时保留运行中的地址。若出站 NAT 与入站 IP 不同，请指定入站地址。手动文件只放地址，可以仅允许 root 读取。改动后运行 `sudo systemctl start vps-address`。固定域名模式自行维护 DNS，不进行 IP 探测。IP 变更后旧链接无法自动找到新 IP，请重新查询并导入。

Caddy 独占 ACME，关闭 TLS-ALPN-01 与 HTTP/3，签发失败不影响 REALITY。Hysteria2 复用订阅的 IPv4 或域名，无需设置 `vps.publicHost`。独立的 sing-box 进程由 `vps-hysteria2@地址.service` 管理。它仅取得对应证书链和私钥的凭据副本，校验通过才启动，续期触发重启。证书路径依赖 Caddy 的文件存储布局，变更 CA 或升级后需复查。订阅只在该服务实际监听 UDP 443 后列出 `VPS-HY2`，客户端保留证书校验。

代理、地址发现、凭据初始化、订阅与入站保护集中在 [VPS 代理模块](../../modules/base/network/proxy/vps/)。Hysteria2 确认监听后会创建权限为 `0644` 的空文件 `/run/vps-hysteria2/ready-地址`，供 Caddy 检查。包含凭据的 `config.json` 保持 `0600`。升级时可删除 `local.nix` 中为这个标记额外添加的 `chmod` 命令。

刷新订阅后使用规则模式。已有客户端可能保留上次选择，升级后请核对各组。

| 策略组 | 默认行为 | 可选范围 |
| --- | --- | --- |
| `VPS` | 普通 TCP 和 UDP 流量默认选 `VPS-REALITY` | 可手动选择订阅中的节点或 `DIRECT` |
| `AI` | 仅配置二级出口时出现，AI 的 TCP 流量默认使用 `VPS-REALITY-ISP` | 可手动改为跟随 `VPS`，或指定原生 REALITY、已就绪的 HY2 |

订阅不再定时测速或自动切换节点。升级后如客户端仍记着旧的自动组，刷新订阅并在 `VPS` 中手动选择节点。HY2 就绪后刷新订阅即可在各组中使用。

EasyTier、服务器地址和局域网优先直连。Google Play 使用的完整域名 `services.googleapis.cn` 在国内规则之前交给 `VPS` 组，跟随手动选择的出口。其他国内流量仍直连。其余流量按下表处理。

| 匹配条件 | TCP | UDP |
| --- | --- | --- |
| 启用 `AI` 组且命中内置的 `vps-ai` 域名规则集 | 按 `AI` 选择 | 拒绝，即使 `AI` 跟随已选直连的 `VPS` |
| 其他流量，包括未配置 `AI` 组时的所有剩余流量 | 按 `VPS` 选择 | 按 `VPS` 选择 |

在规则模式下，游戏和 HTTP/3 等普通 UDP 随 `VPS` 组切换。选择 `DIRECT` 时从本机直连，选择节点时走该节点。只知道目标 IP 且客户端无法识别域名的流量也按普通流量处理。切换后请用新连接验证。

先更新 VPS，再刷新订阅。移除旧的强制 UDP 直连覆写。REALITY 通过 XUDP 转发 UDP，HY2 使用原生 UDP。两者均允许已认证客户端访问公网 IPv4 的 UDP 和 TCP 80/443，保留原有目的地址限制，无需为游戏增开服务器入站端口。

### 海外 AI 分流

只需设置 `vps.upstreamFile`。订阅内置一份域名规则集，TCP 分流和 UDP 拦截共用这份列表。未配置二级出口时，订阅省略该组和规则集。下表列出启用分流时的 TCP 策略。

| 流量示例 | 默认策略 |
| --- | --- |
| ChatGPT、Claude、Grok、Perplexity、Mistral、OpenRouter | `AI` |
| Gemini、Flow、AI Studio、NotebookLM、Gemini API、Vertex AI 全球和区域接口 | `AI` |
| GitHub Copilot、Microsoft Copilot、Cursor、Windsurf、JetBrains AI | `AI` |
| Midjourney、ElevenLabs、Suno、Runway | `AI` |
| Google 账号登录、普通搜索、YouTube、普通 GitHub、Hugging Face 和 Ollama 模型下载 | 原有直连和 `VPS` 规则 |

分流按请求域名生效。同一页面的登录、素材和生成请求可能走不同出口。刷新订阅后，可在连接日志中对照 `flow.google.com`、`aistudio.google.com` 和 `accounts.google.com`，前两个应命中 `AI`，第三个保留普通线路。

规则来自 [V2Fly 社区的海外 AI 分类](https://github.com/v2fly/domain-list-community/blob/master/data/category-ai-!cn)。[通用模块](../../modules/base/network/proxy/vps/ai-rules.jq)排除模型下载、通用素材和客服站点，补充 Vertex AI、部分 Google 专用接口、Suno 和 Runway。构建时自动展开、去重，手机无需下载 AI 分类。规则版本由仓库锁定的 Nixpkgs 决定。上游列表随依赖更新和 VPS 重新部署生效，客户端刷新原订阅即可。

## 可选服务端 DNS

原生 REALITY 和 HY2 默认通过 `1.1.1.1` 的 DoH 解析域名。如果 VPS 供应商提供专用 IPv4 DNS，可在该机的 `local.nix` 中按以下示例配置。

```nix
networking.nameservers = [ "192.168.0.53" ];
vps.dnsServer = "192.168.0.53";
```

第一行配置系统 DNS，第二行指定原生出口使用的 UDP/53 解析器。请替换为 VPS 可达的实际地址。服务仅增加该解析器的 `/32` 访问例外，代理请求仍受私网目的地址拒绝规则限制。

`VPS-REALITY-ISP` 通过二级出口访问 `1.1.1.1:443` 的 DoH 服务来解析目标域名，避免使用机房专用的解析结果。独立 DNS 跟随出口，手动将整个 `VPS` 组切到该节点也生效。二级出口需允许这条 HTTPS 连接。解析后仍检查目标地址。

## 可选二级出口

默认 `VPS-REALITY` 和 `VPS-HY2` 使用机房原生出口。先用 root 在机器上创建权限 0600 的 `/etc/vps/upstream.json`，再配置 `vps.upstreamFile`。文件是一个 [sing-box outbound](https://sing-box.sagernet.org/configuration/outbound/) 对象，标签固定为 `upstream`，可使用 SOCKS5、HTTP CONNECT 等支持 TCP 的独立出口。示例为占位值，实际凭据只保存在运行机器上。

```json
{
  "type": "socks",
  "tag": "upstream",
  "server": "proxy.example.org",
  "server_port": 1080,
  "version": "5",
  "username": "REPLACE",
  "password": "REPLACE"
}
```

文件就绪后，在 `local.nix` 中启用以下设置。若原先用本机模块改写订阅和二级 DNS，移除对应导入和覆盖项，保留凭据文件。

```nix
vps.upstreamFile = "/etc/vps/upstream.json";
```

按[防失联更新](#已有-vps-的防失联更新)试运行。在客户端刷新原订阅，核对 `AI` 默认选中 `VPS-REALITY-ISP`，`VPS` 默认选中 `VPS-REALITY`。用连接日志确认分流，再分别核对两个出口 IP，验证后确认部署。

将 `VPS` 组切到 `VPS-REALITY-ISP` 时，普通 UDP 也会发往二级出口。上游必须支持 UDP，例如允许 UDP ASSOCIATE 的 SOCKS5。仅支持 TCP 的上游可供 `AI` 组使用，普通组需要 UDP 时请选择原生节点或 `DIRECT`。

两个 REALITY 节点共用 TCP 443，按不同 UUID 分流。二级出口离线时该节点请求失败，不会自动改走原生出口。文件缺失或格式错误会阻止共享配置的 REALITY 服务启动。更换文件后运行 `sudo systemctl restart sing-box`。停用时先删除 `vps.upstreamFile` 设置并重建，刷新订阅后再移除凭据文件。勿把凭据写入 Nix、Git 或命令行参数。

## 故障排查

- 如果旧订阅提示 `list github-copilot not found`，升级服务器配置后刷新原订阅，确认 `vps-ai` 规则集中有 `DOMAIN-SUFFIX,githubcopilot.com`。国内和局域网直连仍使用客户端的 `cn` 和 `private` 基础分类。
- 首次初始化前可写入 `/etc/vps/reality-peer`。已有节点会复用历史对端。节点文件 `vless-node.json` 和 `reality-private-key` 必须配套，损坏时从备份恢复，切勿删除目录来修复。恢复后重启 `vps-init` 和相关服务。
- 如果仅 `subscription-token` 损坏，恢复为 root 所有、权限 0600，再重启 `vps-subscription`。检查地址及证书可用 `journalctl -b -u vps-address -u vps-subscription -u 'vps-hysteria2@*'`。
- 保留 nftables 的 SYN 突发限制和 systemd 目的地址限制。锁定的 sing-box 1.14.3 没有 mihomo 按 REALITY 未认证回落流量单独限速的字段，迁移后这部分流量不再有原先的 32 KiB/s 限制。

## 回归验收与未发布记录

### 未发布

- 2026-12-31 Google Play 更新分流（[PR #399](https://github.com/Nirlvy/nixos-config/pull/399) 已合入 `main`，部署暂缓）。
  - 目标为 `services.googleapis.cn` 跟随手动选择的 `VPS` 出口，保留其他国内站点、AI 和普通 UDP 的策略。
  - 已在订阅模板中将精确匹配置于国内直连规则前，并为普通版和 HY2 版、启用和关闭二级出口的组合补充回归检查。
  - 本地用模拟输入运行订阅的 jq 过滤器，覆盖 IPv4 和域名两种服务器地址，8 组均通过。旧模板、规则后置和扩大至整个 `googleapis.cn` 的用例均按预期失败。[服务及订阅检查](https://github.com/Nirlvy/nixos-config/actions/runs/52902681339)、[BIOS 和 UEFI 安装测试](https://github.com/Nirlvy/nixos-config/actions/runs/52902681366)及[合并后的主分支检查](https://github.com/Nirlvy/nixos-config/actions/runs/52903010617)均通过。
  - 线上和真机验证待恢复部署后进行。先核对机器锁定的版本和登录配置，再更新服务端并刷新订阅。在规则模式下更新一个应用，核对该域名使用 `VPS`、下载有进度且国内站点仍直连。
- 2026-12-26 新增独立的 `nixosModules.qq-bot`。通用 VPS 自动导入，沿用 `local.nix` 中的 `vps.qqBot` 开关。默认关闭，沿用已有数据目录和容器身份。基于 `58fdc80` 做本地对照，关闭时系统构建路径不变，开启时与原本地模块生成的 QQ 和网络服务单元一致。已验证模板开关和模拟初始化，未在运行中的机器上切换或登录。
- 2026-12-26 修复手填公钥无法被 OpenSSH 读取时仍能生成授权文件的问题。有效的安装密钥与无效的备用密钥并存时，预览应指出第 2 条错误，并保留原有 `local.nix` 和 `flake.lock`。已有主机直接构建系统也会执行同一检查。
- 2026-12-26 将根目录的 `flake.nix`、`flake.lock` 和共用内存模块纳入 KVM 工作流的变更范围。这些文件会影响模板依赖和启动配置。

公钥修复基于 `92257e0` 做本地回归。公钥构建检查、两种模板预检、串口单元生成、虚拟机测试求值和服务订阅检查通过。当前测试环境缺少可用的 KVM 权限，BIOS 和 UEFI 虚拟机的安装与启动仍待验证。

### 验收入口

在仓库根目录运行 [KVM 测试](../../ci/vps/test-kvm.sh)。`bash ci/vps/test-kvm.sh false` 验证 BIOS 默认账号、多把密钥、无效输入和取消安装，`bash ci/vps/test-kvm.sh true` 验证 UEFI 自定义账号和双栈预览。脚本使用模拟 SSH 和临时密钥，最后一步需要可用的 KVM 来安装并启动临时虚拟机。

以下命令运行[服务与订阅检查](../../ci/vps/check.nix)，覆盖 SSH 封禁范围、订阅兼容性、手动选组，以及普通 UDP 和 AI 流量的分流规则。[QQ 模块检查](../../ci/vps/qq-bot.nix)同时验证独立导入、默认关闭、模型代理开关、回环端口和初始化条件。检查不登录 QQ。

```bash
nix build --no-write-lock-file --no-link --impure --expr \
  'import ./ci/vps/check.nix { flake = builtins.getFlake (toString ./.); }'
```

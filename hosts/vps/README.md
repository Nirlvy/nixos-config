# 通用 VPS

所有机器共用 `nixosModules.vps`，重建入口为 `/etc/nixos#vps`。服务端使用 sing-box，客户端可用 Mihomo 或 Clash Party。默认启用 VLESS + Vision + REALITY 和 Hysteria2。REALITY 可以先用，Hysteria2 等当前地址的证书有效后自动启动。

[通用服务](./default.nix) 和[维护脚本](./maintenance/) 适用于已有 NixOS 系统。[KVM 模块](./kvm/) 和[首次安装模板](./template/) 用于单盘重装。使用官方 AMI 的实例直接看 [EC2 部署](#使用-nixos-官方-ami-部署到-ec2)。

## 通用 KVM 首次安装

**KVM 默认在本地终端 `tty1` 和首个串口 `ttyS0` 自动登录 `vps`。** 能打开这两个控制台的人可以直接执行免密 `sudo`。如果面板由多人共用，安装或升级前在 `local.nix` 设置 `vps.consoleAutologin = false;`。修改后重启生效，关闭自动登录不会主动结束已有会话。公网 SSH 仍要求公钥，禁止 root 登录。

适用于有 root SSH、可用 kexec、至少 1.5 GiB 内存的 x86_64 Linux 单系统盘 VPS。模板在独立目录生成 `.#vps`，组合通用服务和 `vps-kvm`，不会把主机公钥和地址写入上游仓库。GPT 同时预留 BIOS 引导区和 512 MiB ESP，GRUB 支持 BIOS 和 UEFI 可移动路径，根分区为 ext4。已装好 NixOS 的机器直接看升级步骤。

**首次安装会清空整块系统盘，更新回滚无法恢复原系统。** 先备份并确认有控制台或重装入口。在能构建 x86_64-linux 的管理机上准备 Nix（启用 flakes）、Bash、OpenSSH 和 jq，先用原系统 SSH 登录并核验主机指纹。

```bash
mkdir my-vps && cd my-vps
nix flake init -t github:Nirlvy/nixos-config/main#vps
# 先编辑 local.nix，再运行下面的命令
bash install.sh root@HOST ~/.ssh/id_ed25519
```

- 初始化会生成 `flake.nix`、`local.nix` 和 `install.sh`。安装脚本会运行 `nix flake lock` 生成 `flake.lock`，也可以事先手动生成。磁盘布局、引导及 QEMU 驱动由 `vps-kvm` 提供，无需另建 `hardware-configuration.nix`。
- 在 `local.nix` 指定整盘设备（优先稳定的 by-id）、与本机私钥配对的公钥及备用公钥。私钥留在部署目录之外。脚本只复制 `flake.nix`、`flake.lock` 和 `local.nix` 到目标机的 `/etc/nixos`。
- Windows 和 WSL 可各自生成一对密钥，将两把公钥分别加入 `users.users.vps.openssh.authorizedKeys.keys`。在 Windows 的 `%USERPROFILE%\.ssh\config` 中设置主机别名和对应私钥。主机地址、个人密钥和部署目录保留在本机。
- 确认供应商确实提供 DHCP 后才能启用它。静态网络需填写 NixOS 下的接口名、地址、前缀、网关和 DNS。若使用 /32 或网关在子网外，另按供应商要求配置路由。原系统能联网不保证安装环境和新系统能联网。
- 脚本检查密钥、架构、内存、kexec 开关、根盘归属和当前 IPv4 默认路由。核对显示的地址、路由与配置后，输入完整主机名和磁盘路径才会启动本机构建及 [nixos-anywhere](https://nix-community.github.io/nixos-anywhere/) 安装。重启后从控制台核对新 SSH 主机指纹，再以 `vps` 登录。
- 可先在支持 KVM 的管理机执行 `nix build .#nixosConfigurations.vps.config.system.build.installTest`。仓库的 **VPS KVM installation** 工作流用临时公钥分别测试 BIOS 和 UEFI，不访问真实 VPS。

## 已有 VPS 的防失联更新

当前系统已有 `vps-deploy` 时，先备份本机配置和锁文件，再执行：

```bash
sudo nix flake update vps-config --flake /etc/nixos
sudo vps-deploy test
# 另开一个全新的 SSH 连接，核对登录、路由和服务后执行
sudo vps-deploy confirm
```

构建成功后才启动 5 分钟回滚计时并试用新系统。试用期间不修改启动项。激活失败或 SSH 服务异常时立即尝试恢复，失联未确认时由 systemd 定时恢复，也可主动执行 `sudo vps-deploy rollback`。确认只保存试用过的系统。测试期间不要并行运行其他重建命令。回滚只切换系统，不还原本地文件、锁文件或业务数据。旧系统没有这个命令时按下一节首次升级。

## 带宽和磁盘维护

- 默认使用 TCP BBR 和 FQ，用 `sysctl net.ipv4.tcp_congestion_control net.core.default_qdisc` 查看设置，重启后用 `tc qdisc show` 检查网卡实际队列。HY2 的 QUIC 拥塞控制独立。已安装 iperf3，无常驻测速服务，未额外放行端口。
- 用 `vnstat -i 接口名 -m` 查看本机按月统计的收发流量，账单以供应商为准。
- 默认每周清理超过 14 天的旧代及不再引用的存储路径，启用存储去重，最多并发 1 个构建，每个构建默认 2 核。可在 `local.nix` 覆盖，例如用 `nix.gc.automatic = false;` 关闭自动清理。

## 从旧版迁移与手动回滚

1. 先保留 SSH 恢复会话和旧系统代。安全备份 `/etc/nixos`（含锁文件）、`/etc/vps`、`/var/lib/vps-credentials` 和 Caddy 的 `/var/lib/private/vps-subscription`。旧凭据目录必须完整保留，重装系统时在首次启动前还原。已运行过的磁盘含私钥，勿做公开镜像。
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

新装时在挂载好的目标系统上执行 `nixos-generate-config --root /mnt`，在 `/mnt/etc/nixos` 准备上述文件，确认引导和公钥后执行 `nixos-install --root /mnt --flake /mnt/etc/nixos#vps`。已安装 NixOS 的机器直接重建。保留原系统的 `system.stateVersion`。

### 使用 NixOS 官方 AMI 部署到 EC2

1. 从 [NixOS 官方 AMI 列表](https://nixos.github.io/amis/) 按区域选择 `x86_64` 镜像，核对发布者和镜像 ID。创建实例时选择 SSH 密钥对，允许访问 IMDSv2，在安全组中向管理地址放行 TCP 22，其他端口按下表开放。
2. 从实例系统日志核对 SSH 主机指纹，按[官方首次登录说明](https://wiki.nixos.org/wiki/Install_NixOS_on_Amazon_EC2/en)用 `ssh -i ~/.ssh/KEY root@HOST` 登录。备份 `/etc/nixos`，保留这个会话。**AMI 已安装 NixOS，不要运行会清盘的 KVM 安装脚本。**
3. 在 `/etc/nixos/flake.nix` 使用上面的示例，将 `./hardware-configuration.nix` 换成 AMI 自带的 `./configuration.nix`。确认该文件导入 NixOS 的 `virtualisation/amazon-image.nix`，保留原有引导、文件系统和 `system.stateVersion` 设置。无需引入 `vps-kvm`。
4. 在管理机执行 `ssh-keygen -y -f ~/.ssh/KEY` 获取公钥。参照下节创建 `/etc/nixos/local.nix`，将输出的整行公钥作为字符串填入 `users.users.vps.openssh.authorizedKeys.keys`。**先填好公钥再试运行**，因为首次应用后将禁止 root 远程登录，实例密钥不会自动授权给 `vps`。

在原 root 会话中试运行，先不修改启动项。

```bash
cd /etc/nixos
previous=$(readlink -f /run/current-system)
nix --extra-experimental-features 'nix-command flakes' flake lock
nixos-rebuild test --flake /etc/nixos#vps
```

另开终端执行 `ssh -i ~/.ssh/KEY vps@HOST`，确认 `sudo -n id -u` 输出 `0`，核对路由和服务后执行 `sudo nixos-rebuild switch --flake /etc/nixos#vps`。若新会话无法登录，在原会话执行 `"$previous/bin/switch-to-configuration" test` 恢复旧系统。后续按上文的防失联更新流程操作。

## 登录与端口

在本机 `local.nix` 设置下列项目，替换为真实公钥。旧机器如使用 `/etc/vps/authorized_keys/vps`，先把公钥迁入这里或 `~/.ssh/authorized_keys`。SSH 只允许公钥，禁用 root 登录，保留 Fail2ban。用户 `vps` 有免密 sudo 权限。

```nix
{
  users.users.vps.openssh.authorizedKeys.keys = [
    # 日常公钥、备用公钥
  ];
  # 以下均可选，填入实际值后再取消注释
  # vps.publicHost = "proxy.example.org";
  # vps.hysteria2 = false; # 仅使用 REALITY 时关闭 HY2
  # vps.upstreamFile = "/etc/vps/upstream.json";
}
```

公网直连用 `ssh vps@公网IP`，指定私钥用 `ssh -i ~/.ssh/id_ed25519 vps@公网IP`。更换公钥时保留原会话，从另一终端验证新密钥后再移除旧公钥。

NixOS 负责主机防火墙及按来源限制新建 TCP 连接。云安全组或供应商防火墙也需放行对应端口，二者都允许才可从外网连接。

| 入站 | 用途 |
| --- | --- |
| TCP 22 | SSH，仅管理员来源和平台恢复通道 |
| TCP 80 | Caddy 的 ACME HTTP-01 验证 |
| TCP 443 | REALITY |
| UDP 443 | Hysteria2 默认放行，关闭后移除 |
| TCP 8443 | Caddy HTTPS 订阅，只使用 HTTP/1.1 和 HTTP/2 |
| TCP/UDP 11010 | EasyTier 公共发现 |

Fail2ban 分开保护 SSH 和 REALITY。同一来源在 1 分钟内出现 10 次 sing-box 明确记录的无效 REALITY 连接，便封禁该 IP 对 TCP 443 的访问 10 分钟。单次探测、单纯 SYN、目标站连接失败不触发这条封禁。HY2 缺少可靠的认证失败来源日志，UDP 443 不参与封禁。共用公网 IP 的设备会一起受影响。用 `sudo fail2ban-client status vps-reality` 查看，修正客户端配置后可用 `sudo fail2ban-client set vps-reality unbanip 来源IP` 提前解封。

EasyTier 保持独立，无公共入网口令。客户端用自己的网络名和密钥，将 VPS 加为公共 peer。空中继白名单、允许发现 RPC、`disable_relay_data = true`、禁用 TUN 和出口节点。RPC 仅在 127.0.0.1:15888 监听。打洞失败时没有业务数据中继。

## 订阅与证书

部署前阅读 [Let's Encrypt 服务协议](https://letsencrypt.org/repository/)。默认启动会自动发现 IPv4 并由 Caddy 申请短期证书。无域名时也要保证公网 TCP 80 能到达本机。查询用 `sudo vps-sub` 或 `ssh -t vps@公网IP sudo vps-sub`，会先通过回环核验证书和 HTTP 200。链接内含令牌，勿公开。

地址优先级为 `vps.publicHost`、`/etc/vps/public-ip` 中的手动 IPv4、两个 HTTPS 服务一致返回的公网 IPv4。后两种每 15 分钟检查一次，变化时重启订阅、切换 HY2 证书监听，REALITY 保持运行。探测失败时保留运行中的地址。若出站 NAT 与入站 IP 不同，请指定入站地址。手动文件只放地址，可以仅允许 root 读取。改动后运行 `sudo systemctl start vps-address`。固定域名模式自行维护 DNS，不进行 IP 探测。IP 变更后旧链接无法自动找到新 IP，请重新查询并导入。

Caddy 独占 ACME，关闭 TLS-ALPN-01 与 HTTP/3，签发失败不影响 REALITY。Hysteria2 复用订阅的 IPv4 或域名，无需设置 `vps.publicHost`。独立的 sing-box 进程由 `vps-hysteria2@地址.service` 管理。它仅取得对应证书链和私钥的凭据副本，校验通过才启动，续期触发重启。证书路径依赖 Caddy 的文件存储布局，变更 CA 或升级后需复查。订阅只在该服务实际监听 UDP 443 后列出 `VPS-HY2`，客户端保留证书校验。

代理、地址发现、凭据初始化、订阅与入站保护集中在 [VPS 代理模块](../../modules/base/network/proxy/vps/)。Hysteria2 确认监听后会创建权限为 `0644` 的空文件 `/run/vps-hysteria2/ready-地址`，供 Caddy 检查。包含凭据的 `config.json` 保持 `0600`。升级时可删除 `local.nix` 中为这个标记额外添加的 `chmod` 命令。

`VPS` 仍是手动选择入口。新订阅默认选 `VPS-AUTO`，已有客户端可能保留原选择。自动组只使用 REALITY 和已就绪的 HY2，不会切到 DIRECT 或二级出口。HY2 就绪后需刷新订阅才会加入。

- `VPS-AUTO` 每 300 秒按需探测 HTTP 响应延迟，容差 50 毫秒。它不测下载带宽。
- `VPS-FAILOVER` 按顺序优先用 REALITY，探测失败后用可用的 HY2。两组使用同一个 HTTPS 204 网址，超时 5 秒。
- 仍可手动指定单个节点、DIRECT 或已配置的 `VPS-REALITY-ISP`。

AI 流量与其他未匹配的流量共用这个选择。EasyTier、Windows 进程、服务器地址、局域网和国内流量保留直连。仅允许代理访问公网 IPv4 的 TCP 80/443。Hysteria2 使用 UDP 传输，同样遵守这条目的地限制。未匹配直连的 UDP 直接拒绝。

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

启用后，`VPS` 组增加 `VPS-REALITY-ISP`。选中它后，所有匹配该组的流量都使用二级出口。两个 REALITY 节点共用单个 TCP 端口，按不同 UUID 对应的认证用户分流。外部出口离线时该节点失败，绝不自动换回直出。配置文件缺失或格式错误会阻止共享该配置的 REALITY 服务启动。更换文件后重启 `sing-box`，停用时先移除选项并重建。勿把文件内容写入 Nix、Git 或命令行参数。

## 故障排查

- 首次初始化前可写入 `/etc/vps/reality-peer`。已有节点会复用历史对端。节点文件 `vless-node.json` 和 `reality-private-key` 必须配套，损坏时从备份恢复，切勿删除目录来修复。恢复后重启 `vps-init` 和相关服务。
- 如果仅 `subscription-token` 损坏，恢复为 root 所有、权限 0600，再重启 `vps-subscription`。检查地址及证书可用 `journalctl -b -u vps-address -u vps-subscription -u 'vps-hysteria2@*'`。
- 保留 nftables 的 SYN 突发限制和 systemd 目的地址限制。锁定的 sing-box 1.14.3 没有 mihomo 按 REALITY 未认证回落流量单独限速的字段，迁移后这部分流量不再有原先的 32 KiB/s 限制。

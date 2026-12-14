# 通用 VPS

所有机器共用 `nixosModules.vps`。在机器上只有一个重建入口 `/etc/nixos#vps`。磁盘、引导、云平台登录与镜像格式留在平台层。服务端使用 sing-box，客户端继续使用 mihomo 或 Clash Party。默认启用 VLESS + Vision + REALITY 和 Hysteria2。REALITY 可以先用，Hysteria2 等当前地址的证书有效后自动启动。

## 已有 VPS 升级与回滚

1. 先保留 SSH 恢复会话和旧系统代。安全备份 `/etc/nixos`（含锁文件）、`/etc/vps`、`/var/lib/vps-credentials` 和 Caddy 的 `/var/lib/private/vps-subscription`。旧凭据目录必须完整保留，重装系统时在首次启动前还原。已运行过的磁盘含私钥，勿做公开镜像。
2. 云防火墙先增开 **TCP 443 和 UDP 443**，暂留旧的 TCP 18443。确保没有其他服务占用 443。需要保留原订阅 URL 时保留原来的 `/etc/vps/public-ip` 和令牌，确认下文的证书与登录设置。
3. 确认上游版本。镜像内的 flake 默认跟踪 main。合并前测试请把本机 `inputs.vps-config.url` 暂改为 `github:Nirlvy/nixos-config/feat/vps-sing-box`。合并后改回 main 并更新锁。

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

手动运行 Actions 的 **Build VPS image**，选择平台。两个 x86_64 镜像均预置 `flake.nix` 与空的 `local.nix`，首次重建时生成本机锁文件。平台模块仅用于对应磁盘布局，替代示例中的 `./hardware-configuration.nix`。

| 平台 | 构建与部署 | 登录与恢复 |
| --- | --- | --- |
| GCE（默认） | `nix build .#vps-gce-image`，上传 `vps-gce.raw.tar.gz` 到 Cloud Storage，创建自定义镜像 | `vps-gce` 保留 Guest Agent、OS Login 和 IAP 例外。先启用 OS Login 并分配登录及 sudo 权限。IAP 放行来源 35.235.240.0/20 的 TCP 22，可用 `gcloud compute ssh INSTANCE --zone=ZONE --tunnel-through-iap`。OS Login 二次验证需另配认证方式。 |
| EC2 | 可直接用官方 NixOS AMI。自建用 `nix build .#vps-ec2-image`，Actions 产物 `vps-ec2.vhd.gz` 解压后按 [AWS 磁盘导入流程](https://docs.aws.amazon.com/vm-import/latest/userguide/vmimport-import-snapshot.html) 导入 EBS 快照，再按磁盘引导模式注册 x86_64 HVM AMI。构建不会自动注册 AMI。 | `vps-ec2` 复用 NixOS Amazon 模块获取的实例公钥，仅为 `vps` 追加该来源。选好密钥对并允许 IMDSv2。只用原生 Amazon 模块时须事先为 `vps` 配置公钥。 |
| Lightsail | 新建使用 [蓝图](https://docs.aws.amazon.com/lightsail/2016-11-28/api-reference/API_CreateInstances.html) 或 [Lightsail 自己的快照](https://docs.aws.amazon.com/lightsail/latest/userguide/lightsail-how-to-create-instance-from-snapshot.html)。没有把 EC2 AMI 或 VHD 反向导入 Lightsail 的入口。 | 已有可启动的 NixOS 可用通用模块。原地转换属于自维护安装，先备份快照并验证恢复手段。需要直接用 NixOS 镜像时优先 EC2。 |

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

首次通过平台登录后，把自己的公钥填入 `local.nix`，按上文重建，保留原会话并从另一终端验证。公网直连用 `ssh vps@公网IP`，指定私钥用 `ssh -i ~/.ssh/id_ed25519 vps@公网IP`。仅配置 GCE OS Login 时，用 Google 分配的用户名和对应私钥。

NixOS 负责主机防火墙及按来源限制新建 TCP 连接。云安全组、VPC 防火墙或 Lightsail 防火墙需另行放行，二者都允许才可从外网连接。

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

订阅只有一个 `VPS` 组，可选择 REALITY、就绪的 HY2 或 DIRECT。AI 流量与其他未匹配的流量共用这个选择。EasyTier、Windows 进程、服务器地址、局域网和国内流量保留直连。仅允许代理访问公网 IPv4 的 TCP 80/443。Hysteria2 使用 UDP 传输，同样遵守这条目的地限制。未匹配直连的 UDP 直接拒绝。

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

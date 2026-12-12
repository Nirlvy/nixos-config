# VPS 部署

仓库仅提供一份通用 VPS 模块（`nixosModules.vps`）。磁盘、引导、云厂商网络及公钥由机器本地配置负责；GCE 镜像继续使用官方安装模块。服务端为 Mihomo（VLESS + Vision + REALITY）、Caddy HTTPS 订阅及 EasyTier 公共发现节点，不部署 Bot。

## 安装与升级

普通 VPS（包括 AWS）先安装 NixOS，并保留实际机器的硬件、引导及网络配置。在 `/etc/nixos/flake.nix` 中使用：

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

在 `local.nix` 中保留实际机器的引导和网络设置，配置公钥（填写实际公钥，不要写私钥）：

```nix
{
  users.users.vps.openssh.authorizedKeys.keys = [
    # 日常公钥、备用公钥
  ];
}
```

新装时在目标磁盘生成硬件配置（`nixos-generate-config --root /mnt`），在 `/mnt/etc/nixos` 准备上述文件，确认磁盘、引导及公钥正确后用 `nixos-install --root /mnt --flake /mnt/etc/nixos#vps` 安装。已有 NixOS 系统不要重新分区或安装，先备份配置，再执行：

```bash
sudo nix flake update vps-config --flake /etc/nixos
sudo nixos-rebuild build --flake /etc/nixos#vps
sudo nixos-rebuild switch --flake /etc/nixos#vps
```

`--refresh` 不会更新已锁定版本。部署前检查实际系统架构；现有 GCE 镜像为 x86_64。

### GCE

通过 GitHub Actions 的 **Build VPS GCE image** 手动构建 `vps-gce.raw.tar.gz`，将产物上传至 Cloud Storage 并创建 GCE 自定义镜像；以该镜像创建启动盘。镜像默认为 ext4 根分区，由官方模块自动扩展分区与文件系统，所有普通目录共享启动盘空间。

新镜像仅包含 `/etc/nixos/flake.nix` 和空的 `local.nix`，不内嵌源码或额外生成锁文件。首次重建读取主仓库 main 的最新版本，由 Nix 自动生成本机锁文件；后续通过上述更新命令刷新。请在 main 合并通用 VPS 模块后再使用该镜像进行重建。

已有 GCE 机器升级时，在上述 Flake 的 modules 列表用 `vps-config.nixosModules.vps-gce` 替换 `./hardware-configuration.nix`（仅限现有官方 GCE 镜像磁盘布局），保留本地额外磁盘与网络设置。确认实例/项目开启 OS Login、当前账户具有登录和 sudo 权限。通过 GCE 控制台 SSH 或 `gcloud compute ssh INSTANCE --zone=ZONE --tunnel-through-iap` 恢复；为 IAP 放行 TCP 22（来源 35.235.240.0/20）。开启 OS Login 二次验证时，需要另行调整 sshd 的认证方式。

### AWS / 其他 VPS

EC2 使用官方 NixOS AMI 时，保留 Amazon 平台模块和硬件配置。通用模块会覆盖 AMI 的 root 公钥登录设置。**切换配置前，先在 `local.nix` 给 `vps` 用户配置日常和备用公钥**。EC2 注入给 root 的公钥不会自动复制到 `vps`。

Lightsail 没有直接导入本仓库 GCE 镜像的入口，可在备份后通过支持 Lightsail 的 NixOS 安装/转换工具安装。普通 VPS 采用服务商支持的安装方式。不要将 GCE 的磁盘和 guest agent 配置直接用于其他厂商。保留原有控制台或救援入口，确认新公钥登录后再退出恢复会话。

## 公网与 SSH

建议绑定静态公网 IPv4。云厂商的安全组/外部防火墙在控制台手动配置：

| 端口 | 用途 |
| --- | --- |
| TCP 22 | SSH，仅管理员来源 IP（另保留厂商恢复入口） |
| TCP 80 | ACME HTTP-01 验证 |
| TCP 8443 | HTTPS 订阅 |
| TCP 18443 | 个人代理 |
| TCP/UDP 11010 | EasyTier 发现 |

系统防火墙和 Fail2ban 始终开启。SSH 仅允许公钥，禁止 root 远程登录。若旧配置使用 `/etc/vps/authorized_keys/vps`，升级前把实际公钥迁入 `local.nix` 或用户标准 `~/.ssh/authorized_keys`（正确的用户所有权，目录 0700、文件 0600）。保留现有恢复会话，另开终端确认 `ssh vps@公网IP` 正常后再关闭；不要直接删除仍在使用的公钥。

## 订阅

代理身份首次启动离线生成，存于 `/var/lib/vps-credentials`，重启、换 IP 和系统更新时不重新生成。已存在的完整旧凭据直接复用，旧 JSON 中的 IP 字段不再使用。可在首次生成前通过 `/etc/vps/reality-peer` 指定 REALITY 对端名称。

在云控制台确认真实公网入站 IPv4（`curl -4 https://api.ipify.org` 仅供辅助确认出站 IP）。阅读并同意 [Let's Encrypt 服务协议](https://letsencrypt.org/repository/) 后，写入真实地址；此文件即启用 ACME 的明确开关：

```bash
sudo mkdir -p /etc/vps
echo '实际公网IPv4' | sudo tee /etc/vps/public-ip
sudo systemctl restart vps-subscription
sudo vps-sub
```

Caddy 通过公网 TCP 80 自动签发及续期短期 IP 证书，订阅从 TCP 8443 提供。首次签发尚未成功时，`vps-sub` 会提示未就绪；查看日志，确认后重新查询。查询命令通过回环访问校验公网 IP 的证书及 HTTP 200，外部防火墙是否可达还需在客户端确认。远程可用 `ssh -t vps@公网IP sudo vps-sub`。订阅链接含认证令牌，不要公开。

更换 IP 时修改 `/etc/vps/public-ip` 并重启 `vps-subscription`，在客户端重新导入地址即可。不需要云 metadata 或周期 IP 探测。

订阅保留 EasyTier、服务器地址、局域网和国内直连规则。服务端仅允许 TCP 80/443，客户端明确拒绝其余 UDP，避免不支持 UDP 的节点回退到直连。支持回退的浏览器可改走 TCP，纯 UDP 应用需要单独配置。

## 故障与备份

```bash
systemctl status vps-init vps-vless vps-subscription vps-easytier-discovery
journalctl -u vps-subscription -b
```

安全备份 `/var/lib/vps-credentials`、Caddy 持久状态（`/var/lib/private/vps-subscription`，如存在）及本地 NixOS 配置。恢复凭据前停止代理和订阅；恢复后重启 `vps-init`，再启动代理及订阅。旧版证书、certbot 状态和 pending 文件不再使用，确认新证书正常后可按需清理。不要把秘密写入 Git 或 Nix store。节点文件 `vless-node.json` 和 `reality-private-key` 必须配套。已有目录缺失这些文件时会停止初始化，不会自动重建身份。

如果仅订阅令牌 `subscription-token` 缺失或损坏时，代理仍可启动。从备份恢复令牌并设置 root 所有、权限 0600 后，只需执行 `sudo systemctl restart vps-subscription` 和 `sudo vps-sub`。查询命令使用当前运行的订阅地址，地址文件位于受限的运行目录，服务停止后自动删除。

EasyTier 服务端为无密钥公共发现节点，不转发业务数据；客户端仍使用自己的网络名和密钥，并将 VPS 添加为公共 peer。若设备无法打通直连，不会经该服务器中转实际数据。

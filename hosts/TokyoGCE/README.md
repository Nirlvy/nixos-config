# 东京 GCE 服务器

`TokyoGCE` 是独立的 x86_64 NixOS 无桌面主机，不加载 Runtime、Home Manager、桌面软件或家用 EasyTier 配置。它使用锁定的 nixpkgs 和上游 Google Compute 镜像模块，不把 Debian 的磁盘路径、实例地址或账号写死。

## 构建及验收

~~~bash
nix eval --raw .#nixosConfigurations.TokyoGCE.config.system.build.toplevel.drvPath
nix eval --impure --raw --file hosts/TokyoGCE/check.nix
nix build .#nixosConfigurations.TokyoGCE.config.system.build.googleComputeImage
~~~

第三条命令在有 KVM 和足够磁盘的 Linux 构建机上运行；输出是 GCE 自定义镜像用的打包磁盘。当前采用上游默认 Legacy BIOS 镜像，不用于要求 UEFI/Secure Boot 的实例。构建不上传镜像或创建实例。平时用仓库 flake 做后续重建，不要用镜像内的上游通用 `/etc/nixos/configuration.nix` 覆盖本机配置。

1. **先使用新的测试实例或测试启动盘。不要对正在运行的 Debian 执行 `nixos-rebuild switch`、覆盖启动盘或切换公网地址。** 备份现有服务和凭证，并保留原实例作为回退。
2. 启动前确认实例级 OS Login（`enable-oslogin=TRUE`）、管理员 IAM 权限以及 IAP TCP forwarding 权限。Google Cloud VPC 对该实例只从 `35.235.240.0/20` 放行 TCP 22（同时核查默认 VPC 里已有的宽泛 SSH 规则）；系统防火墙也只允许该 IPv4 来源直达 SSH。先确认账号可通过 IAP 登录、`sudo` 可用并核对新实例的主机指纹。当前禁用密码、键盘交互和 root 登录；如果项目要求 OS Login 交互式二次验证，先用测试实例验证并另外评审兼容配置，不要降低现网安全设置。
3. 分开验收管理入口、公开服务和客户端连接。在 Windows 与手机实测通过前，旧节点保留。测试机的公网地址可能不同；不保证迁移能改善带宽或改变目标站点看到的出口性质。

参考：[GCE 自定义镜像](https://docs.cloud.google.com/compute/docs/images/create-custom) · [IAP TCP 转发](https://docs.cloud.google.com/iap/docs/using-tcp-forwarding) · [OS Login](https://docs.cloud.google.com/compute/docs/oslogin/set-up-oslogin)

## 按需启用服务

两个服务、相应的主机防火墙端口默认均关闭。验收管理入口后，可在 `TokyoGCE` 的 modules 列表里加一个本地模块，按需要设 `tokyoGce.anytls.enable = true;` 或 `tokyoGce.easytierDiscovery.enable = true;`。先在服务器用 root 创建 `/var/lib/tokyo-credentials`（0700），安装所需文件（root:root、0600；证书虽然不是秘密，也可统一权限）。不要把凭证放进 Git、Nix Store、镜像、云元数据、命令行参数或聊天。

| 服务 | 外部端口 | 需要的凭证文件 | 限制 |
|---|---|---|---|
| AnyTLS | IPv4 TCP 18443 | `anytls-password`、`anytls-cert.pem`、`anytls-key.pem` | 单用户、强制 TLS；代理目的地只允许公网 TCP 80、443；禁止 IPv6、私网和元数据地址；没有订阅或管理端口 |
| EasyTier 发现节点 | IPv4 TCP/UDP 11010 | `easytier-secret` | `tokyo-discovery` 是独立私有网络；禁用 TUN、数据中继、出口节点和自动端口映射；RPC 只在本机监听，不开放 15888 |

密码和网络密钥分别使用独立的 32 字节随机值（`openssl rand -hex 32` 输出格式）。AnyTLS 证书与私钥必须成对，客户端应校验证书或固定指纹，**不要关闭校验**；如旧配置不满足本配置的密码格式，迁移时单独更新客户端。EasyTier 测试设备必须用同一网络名和新密钥，不复用现有家庭网络密钥。发现节点不能替代失败的流量中继，如果两端无法直连，串流不会由这台东京服务器兜底。

只有确实启用服务才创建对应的 VPC 入站放行规则，并限制到目标实例；不要公开 SSH、RPC、Sunshine 或未认证代理。服务用 systemd 凭证读取服务器文件，生成的配置只在受保护的运行目录内。验收时检查 `systemctl status tokyo-anytls` / `systemctl status tokyo-easytier-discovery`、`ss -lntu`、客户端正确及错误认证，以及 EasyTier 在无直连时没有数据中继。端口权限和启动结构的 flake 检查不代表服务已运行或真实网络已连通。

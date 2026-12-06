# 在 GCE 上启用 VPS 订阅

在 Google Cloud Shell 中选好实例所在的项目，进入这份仓库，运行下面的命令。把实例名和可用区换成自己的。执行前，登录账号需要有该实例的 IAP 隧道访问和 OS Admin Login 权限，以便通过 SSH 使用 sudo。启用 OS Login 后，元数据里的 SSH 公钥会停止用于登录。

```bash
bash hosts/vps/configure-gce.sh INSTANCE ZONE
```

脚本为这台 VM 启用 OS Login，添加专用网络标签，读取网卡的公网 IPv4，并写入实例元数据。运行这一步即启用 Let's Encrypt 公网 IP 签证并接受其订户协议。REALITY 对端沿用元数据中的设置，首次默认用 `www.microsoft.com`。已有节点若用了其他对端，请把原对端作为第三个参数传入。若 IP 尚未保留，脚本会打印在当前区域及网络层级将它转为静态地址的命令，是否执行由你决定。

| GCE 入站来源 | 端口 | 用途 |
| --- | --- | --- |
| Google IAP `35.235.240.0/20` | TCP 22 | SSH 管理 |
| 公网 | TCP 80 | 首次签证及后续 HTTP-01 验证，均需保留此规则 |
| 公网 | TCP 8443、18443 | HTTPS 订阅、VLESS |
| 公网 | TCP 和 UDP 11010 | EasyTier 节点发现 |

脚本只管理带有该实例专用标签的两条规则。若 VPC 已有其他放行或高优先级拒绝规则，请一并核对实际生效的规则。

## 首次签证与验证

包含本配置的镜像会在开机后和每天两次检查证书。旧 VM 需要先将这版配置部署到现有系统。如果之前手写了 `security.acme.certs.vps-ip`，在同一次系统更新中移除旧的签证配置，让 TCP 80 交给新服务。保留 `/var/lib/vps-credentials` 中的节点身份与订阅令牌。

可在 Cloud Shell 运行脚本末尾打印的 SSH 命令，立即尝试签证。也可以登录 VPS 后执行：

```bash
sudo systemctl start vps-subscription-acme.service
sudo journalctl -u vps-subscription-acme.service -n 30 --no-pager
systemctl is-active vps-vless vps-subscription vps-easytier-discovery
```

三个服务均显示 `active` 后，在 VPS 上取出订阅地址，将输出粘贴到 Clash Party。这条链接包含私人订阅令牌。

```bash
ip=$(curl --noproxy '*' -fsS -H 'Metadata-Flavor: Google' http://169.254.169.254/computeMetadata/v1/instance/network-interfaces/0/access-configs/0/external-ip)
printf 'https://%s:8443/%s/config.yaml\n' "$ip" "$(sudo cat /var/lib/vps-credentials/subscription-token)"
```

## 有意更换公网 IP

先在 Cloud Shell 重跑配置脚本，再在 VPS 上启动一次签证服务。日志提示旧节点地址与新地址不同时，证书已保存。将下面两项替换为新 IP 与原 REALITY 对端，执行一次显式迁移，然后在客户端更新订阅链接中的 IP。

```bash
ip=NEW_PUBLIC_IP
peer=EXISTING_REALITY_PEER
live="/var/lib/vps-acme/config/live/$ip"
sudo vps-init --migrate-host "$ip" "$peer" "$live/fullchain.pem" "$live/privkey.pem"
sudo systemctl start vps-subscription-acme.service
```

续签和换 IP 都保留原 UUID、REALITY 密钥、short ID 与订阅令牌。安装新证书时只重启订阅服务，已运行的 Mihomo 保持连接。

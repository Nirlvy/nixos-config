# 单账号 QQ

模块在 x86_64 Linux 上用 Podman 运行 NeroNet 2.3.3 和 AstrBot 4.30.5。默认关闭。新装时只允许查询登录信息、版本和状态，模型、命令、插件、群聊回复和私聊回复均关闭。已有数据目录沿用原来的账号、权限和模型设置。

**使用非官方 QQ 接入方式可能导致账号受限。** 启用前阅读 [NeroNet 的使用须知](https://github.com/RinkaSK/NeroNet/blob/v2.3.3/EULA.md)和[数据说明](https://github.com/RinkaSK/NeroNet/blob/v2.3.3/PRIVACY.md)。登录后 QQ 和 NeroNet 可能在主机上保存消息。出现账号异常提示时先停止服务，使用官方 QQ 客户端核对账号状态。

## 在通用 VPS 上启用

`nixosModules.vps` 已导入本模块。使用包含该模块的版本时，只需在 `/etc/nixos/local.nix` 现有属性集中添加一行。

```nix
vps.qqBot.enable = true;
```

若已在 `local.nix` 中手动导入 `./qq-bot`，升级到包含本模块的版本时，从 `imports` 中去掉这一项，保留原来的开关和其他导入。先备份原配置及锁文件，保留旧目录供回滚使用。已初始化的机器可跳过首次初始化，核对原服务和账号状态即可。

## 在其他 NixOS 主机上单独启用

将 `vps-config.nixosModules.qq-bot` 放入该主机的 `modules` 列表，然后设置 `services.qqBot.enable = true;`。这里假定此仓库的 flake 输入名为 `vps-config`。独立模块不导入 VPS 的 SSH、防火墙或代理服务。需要内部模型代理时，另设 `services.qqBot.upstreamFile`，文件格式见[二级出口](../../../hosts/vps/README.md#可选二级出口)。

## 首次初始化和登录

先确认 UID/GID 1990、1991 和网段 `10.89.1.0/24` 没有其他用途。通用 VPS 按[防失联更新](../../../hosts/vps/README.md#已有-vps-的防失联更新)试用并确认系统。首次启用后运行一次 `sudo qq-bot-init`。脚本会拉取固定摘要的 AstrBot 镜像，验证 NeroNet 的签名及归档校验和，校验腾讯 QQ 安装包，在本机构建 NeroNet 镜像。构建需要网络和额外磁盘空间。已有镜像和配置会复用。

从自己的电脑连接，替换 SSH 别名 `my-vps`。

```sh
ssh -tt -o ExitOnForwardFailure=yes -L 127.0.0.1:15199:127.0.0.1:5099 my-vps 'sudo qq-bot-login && sleep 900'
```

1. 首次使用时，在终端输入准备登录机器人的 QQ 号，核对尾号。绑定后再次执行命令会沿用同一账号。
2. 打开 [NeroNet 管理页](http://127.0.0.1:15199/)，首次用终端显示的初始密码登录，设置自己的密码。在运行总览里用已绑定的账号扫码。管理连接断开后服务继续运行。
3. 如需管理 AstrBot，运行 `ssh -N -L 127.0.0.1:16185:127.0.0.1:6185 my-vps`，打开 [AstrBot 控制台](http://127.0.0.1:16185/)。新装用户名为 `astrbot`，初始密码可在 VPS 私人终端用 `sudo cat /var/lib/qq-bot/initial-password` 查看。首次登录立即更改。

## 网络与权限

- 宿主机只在回环地址发布 5099、6185 和 6199。QQ 使用容器内的 Xvfb，VNC 默认关闭。NeroNet 通过带令牌的反向 WebSocket 连接 `ws://astrbot:6199/ws`。
- 设置了 `vps.upstreamFile` 时，模块为 AstrBot 提供 `http://10.89.1.4:8181`。只接受来自 AstrBot 的 `api.openai.com:443` 请求。需要时在对应模型供应商的代理字段填写该地址。禁用这项功能时还要核对供应商设置，避免误用其他出口。可在 `local.nix` 单独设置 `vps.qqBot.useUpstream = false;`。QQ 客户端和宿主机的默认路由保持原样。
- 凭据、账号和聊天数据留在运行时目录。模型密钥可放在 root 专用的 `/var/lib/qq-bot/model.env`（0600），以环境变量名在 AstrBot 引用。修改文件后需重新创建 AstrBot 容器。不要把密钥写进 Nix 表达式或提交到 Git。
- 如需开启私聊，先核对 AstrBot 的会话白名单和 NeroNet 的动作权限。只允许目标用户的 `send_private_msg`，保持群聊和其他动作关闭。模板不写入任何个人号码、模型密钥或人设。

## 停用

临时停机可在 VPS 执行 `sudo systemctl stop podman-neronet.service podman-astrbot.service`。如果已启用模型代理，另执行 `sudo systemctl stop podman-qq-model-proxy.service`。要在重启后也保持停用，将 `vps.qqBot.enable`（独立导入时为 `services.qqBot.enable`）设为 `false` 并重新部署。

关闭开关会保留 `/var/lib/neronet`、`/var/lib/astrbot`、`/var/lib/qq-bot` 和容器镜像。系统回退不会回退这些目录。重新启用前确认账号状态、文件归属和授权范围。

# 项目验收

通用 VPS 的[验收台账和未发布记录](hosts/vps/README.md#回归验收与未发布记录)随使用说明维护。

- 管理员通过公钥登录，禁止 root 远程登录。安装预览失败时应保留原文件。运行 [KVM 测试](ci/vps/test-kvm.sh) 的 BIOS 和 UEFI 两个分支。
- 保留 SSH 封禁、手动选组及普通 UDP 跟随所选节点的行为。修改服务或订阅时按台账运行 [VPS 检查](ci/vps/check.nix)。

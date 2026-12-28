import getpass, json, os, pwd, re, sys
from pathlib import Path

os.umask(0o077)
os.seteuid(pwd.getpwnam("astrbot").pw_uid)
cfg = json.loads(Path("/var/lib/astrbot/cmd_config.json").read_bytes())
os.seteuid(0)
os.setgroups([])
os.setgid(1991)
os.setuid(1991)
bot = Path("/var/lib/neronet/bot")
binding = bot / "account-binding.json"
config = bot / "config"
if binding.exists():
    print("已有单账号绑定，不重复设置。")
    sys.exit(0)
if list(config.glob("onebot_*.json")):
    sys.exit("发现已有配置，已停止以免覆盖。")
p, = cfg["platform"]
if not (p["id"] == "qq" and p["type"] == "aiocqhttp" and p["enable"] and
        p["ws_reverse_port"] == 6199 and len(p["ws_reverse_token"]) >= 16):
    sys.exit("请核对 AstrBot 的 QQ 接入设置。")
qq = getpass.getpass("请输入你将扫码登录的 QQ 号（输入隐藏），按 Enter 确认 >> ").strip()
if not re.fullmatch("[1-9][0-9]{4,10}", qq):
    sys.exit("未设置。请用 5 到 11 位数字重试。")
if input("将仅接入尾号 " + qq[-4:] + "，核对后按 Y 再回车，其他键取消 >> ").lower() != "y":
    sys.exit("已取消，未写入账号。")
# No sending, deleting, admin or quick-operation actions for this node.
node = dict(name="astrbot", enabled=True, url="ws://astrbot:6199/ws",
    role="Universal", accessToken=p["ws_reverse_token"], messageFormat="array",
    reportSelfMessage=False, reconnectIntervalMs=5000,
    actionPolicy={"allow": {k: {} for k in ("get_login_info", "get_status", "get_version_info")}})
profile = dict(mode="snapshot",
    networks=dict(httpServers=[], httpClients=[], wsServers=[], wsClients=[node]),
    statusCommand=dict(enabled=False, swallow=True, cooldownSeconds=5, trigger="#状态"),
    messages=dict(backfill=dict(enabled=False)), notifications=dict(channelIds=[]))
def create(path, obj):
    with path.open("x", encoding="utf-8") as f:
        json.dump(obj, f, ensure_ascii=False, indent=2)
        f.write("\n")
create(config / ("onebot_" + qq + ".json"), profile)
create(binding, dict(uin=qq, enrolledPid=None))
print("已设置单账号和只读连接，正在重新启动登录页。")
sys.exit(10)

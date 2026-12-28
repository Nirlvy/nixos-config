"""Run once in the pinned image, offline, before the first service start."""
import json
import os
import runpy
import secrets
from pathlib import Path

os.umask(0o077)
auth = runpy.run_path("/AstrBot/astrbot/core/utils/auth_password.py")
password = auth["generate_dashboard_password"]()
auth["validate_dashboard_password"](password)
cfg = {
    "config_version": 6,
    "dashboard": {
        "username": "astrbot",
        "pbkdf2_password": auth["hash_dashboard_password"](password),
        "password": auth["hash_md5_dashboard_password"](password),
        "password_storage_upgraded": True,
        "password_change_required": True,
        "onboarding_pending": False,
        "jwt_secret": secrets.token_urlsafe(48),
    },
    "platform": [{
        "id": "qq",
        "type": "aiocqhttp",
        "enable": True,
        "ws_reverse_host": "0.0.0.0",
        "ws_reverse_port": 6199,
        "ws_reverse_token": secrets.token_urlsafe(36),
    }],
    "platform_settings": {
        "enable_id_white_list": True,
        "id_whitelist": ["qq:FriendMessage:0"],
        "id_whitelist_log": False,
        "wl_ignore_admin_on_group": False,
        "wl_ignore_admin_on_friend": False,
        "friend_message_needs_wake_prefix": True,
        "empty_mention_waiting": False,
        "empty_mention_waiting_need_reply": False,
        "no_permission_reply": False,
        "ignore_bot_self_message": True,
        "ignore_at_all": True,
    },
    "provider_settings": {"enable": False, "computer_use_runtime": "none"},
    "provider": [], "provider_sources": [], "admins_id": [],
    "disable_builtin_commands": True, "plugin_set": [],
    "disable_metrics": True, "log_level": "WARNING",
    "temp_dir_max_size": 128,
}
with Path("/AstrBot/data/cmd_config.json").open("x", encoding="utf-8") as out:
    json.dump(cfg, out, indent=2)
# stdout is redirected to a root-only file outside the data mount.
print(password)

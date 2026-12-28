#!/usr/bin/env python3
"""MFL 固定牌室服务管理员工具。

默认无参数启动交互式终端菜单。命令行子命令保留给脚本和自动化使用。
工具直接维护服务端 JSON 快照，使用锁文件和原子替换。服务进程会在请求边界
检测外部快照变化，因此发行邀请码后无需重启服务。
"""

from __future__ import annotations

import argparse
import fcntl
import hashlib
import json
import os
import pwd
import secrets
import shutil
import tempfile
import time
from pathlib import Path
from typing import Any


DATA_PATH = "/var/lib/mfl-ddz/house-server.json"
ADMIN_ACTOR = "server-admin"
SERVICE_USER = os.environ.get("MFL_SERVICE_USER", "deploy")


def now() -> int:
    return int(time.time())


def random_id(prefix: str, size: int = 16) -> str:
    return f"{prefix}-{secrets.token_hex(size)}"


def empty_state() -> dict[str, Any]:
    timestamp = now()
    return {
        "schemaVersion": 1,
        "createdAt": timestamp,
        "updatedAt": timestamp,
        "eventRoot": "",
        "serverHouseId": "",
        "accounts": {},
        "sessions": {},
        "houses": {},
        "matches": {},
        "events": [],
        "computeTasks": {},
        "ledgerEntries": [],
        "auditLogs": [],
    }


def load(path: Path) -> dict[str, Any]:
    if not path.exists():
        return empty_state()
    try:
        with path.open(encoding="utf-8") as source:
            value = json.load(source)
    except (OSError, json.JSONDecodeError) as error:
        raise SystemExit(f"无法读取牌室数据：{error}") from error
    if not isinstance(value, dict):
        raise SystemExit(f"数据文件不是 JSON 对象：{path}")
    state = empty_state()
    state.update(value)
    for key in ("accounts", "houses", "sessions", "matches", "computeTasks"):
        if not isinstance(state.get(key), dict):
            raise SystemExit(f"数据字段 {key} 应为对象。")
    for key in ("events", "ledgerEntries", "auditLogs"):
        if not isinstance(state.get(key), list):
            raise SystemExit(f"数据字段 {key} 应为列表。")
    return state


def save(path: Path, state: dict[str, Any]) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    state["updatedAt"] = now()
    fd, temporary_name = tempfile.mkstemp(prefix=f".{path.name}.", dir=path.parent)
    try:
        with os.fdopen(fd, "w", encoding="utf-8") as output:
            json.dump(state, output, ensure_ascii=False, indent="\t", separators=(",", ": "))
            output.write("\n")
            output.flush()
            os.fsync(output.fileno())
        ensure_data_permissions(Path(temporary_name))
        os.replace(temporary_name, path)
    finally:
        if os.path.exists(temporary_name):
            os.unlink(temporary_name)


def ensure_data_permissions(path: Path) -> None:
    """Keep the snapshot private and readable by the dedicated service user.

    The production administrator command is commonly run through sudo. Without
    restoring ownership, an atomic replacement would leave a root-owned 0600
    file that the deploy-owned Godot service could no longer read.
    """
    os.chmod(path, 0o600)
    if os.geteuid() != 0:
        return
    try:
        service_account = pwd.getpwnam(SERVICE_USER)
    except KeyError:
        return
    os.chown(path, service_account.pw_uid, service_account.pw_gid)


def event(state: dict[str, Any], event_type: str, actor: str, payload: dict[str, Any]) -> None:
    entry = {
        "type": event_type,
        "actorId": actor,
        "payload": payload,
        "previousHash": state.get("eventRoot", ""),
        "createdAt": now(),
    }
    digest_input = json.dumps(entry, ensure_ascii=False, separators=(",", ":")).encode()
    entry["hash"] = hashlib.sha256(digest_input).hexdigest()
    state.setdefault("events", []).append(entry)
    state["eventRoot"] = entry["hash"]


def with_lock(path: Path):
    lock_path = Path(f"{path}.lock")
    lock_path.parent.mkdir(parents=True, exist_ok=True)
    handle = lock_path.open("a+", encoding="utf-8")
    fcntl.flock(handle.fileno(), fcntl.LOCK_EX)
    return handle


def print_json(value: Any) -> None:
    print(json.dumps(value, ensure_ascii=False, indent=2))


def account_view(account_id: str, account: dict[str, Any]) -> dict[str, Any]:
    return {
        "accountId": account_id,
        "displayName": account.get("displayName", ""),
        "createdAt": account.get("createdAt", 0),
        "revoked": bool(account.get("revoked", False)),
        "devices": len(account.get("devices", [])),
    }


def resolve_house(state: dict[str, Any], requested: str = "") -> tuple[str, dict[str, Any]]:
    houses = state.get("houses", {})
    server_id = state.get("serverHouseId")
    if server_id not in houses:
        server_id = next(iter(houses), "")
    if not server_id or not isinstance(houses[server_id], dict):
        raise SystemExit("尚未初始化服务器牌室。")
    if requested and requested != server_id:
        raise SystemExit("仅可管理当前服务器牌室。")
    return server_id, houses[server_id]


def house_view(house_id: str, house: dict[str, Any]) -> dict[str, Any]:
    return {
        "houseId": house_id,
        "name": house.get("name", ""),
        "ownerAccountId": house.get("ownerAccountId", ""),
        "members": len(house.get("members", [])),
        "invites": len(house.get("invites", [])),
        "pendingMatches": len(house.get("pendingMatches", [])),
        "confirmedMatches": len(house.get("confirmedMatches", [])),
    }


def invite_view(invite: dict[str, Any]) -> dict[str, Any]:
    return {
        "inviteId": invite.get("inviteId", ""),
        "code": invite.get("code", ""),
        "createdBy": invite.get("createdBy", ADMIN_ACTOR),
        "createdAt": invite.get("createdAt", 0),
        "expiresAt": invite.get("expiresAt", 0),
        "remainingUses": invite.get("remainingUses", 0),
        "revoked": bool(invite.get("revoked", False)),
    }


def create_invites(state: dict[str, Any], house_id: str, count: int, uses: int, expires: int) -> list[dict[str, Any]]:
    if not 1 <= count <= 1000:
        raise SystemExit("count 需在 1..1000。")
    if not 1 <= uses <= 100000:
        raise SystemExit("uses 需在 1..100000。")
    house = state.get("houses", {}).get(house_id)
    if not isinstance(house, dict):
        raise SystemExit("牌室不存在。")
    invites = house.setdefault("invites", [])
    created: list[dict[str, Any]] = []
    for _ in range(count):
        invite = {
            "inviteId": random_id("invite", 12),
            "code": random_id("join", 10).replace("-", "").upper(),
            "createdBy": ADMIN_ACTOR,
            "createdAt": now(),
            "expiresAt": max(0, expires),
            "remainingUses": uses,
            "revoked": False,
        }
        invites.append(invite)
        created.append(invite)
    house["updatedAt"] = now()
    event(state, "adminInvitesCreated", ADMIN_ACTOR, {"houseId": house_id, "count": count})
    return created


def require_yes(yes: bool) -> None:
    if not yes:
        raise SystemExit("此操作会修改数据，请追加 --yes。")


def select_invite(house: dict[str, Any], key: str) -> dict[str, Any]:
    matches = [item for item in house.get("invites", [])
               if key and (item.get("inviteId") == key or item.get("code") == key.upper())]
    if len(matches) != 1:
        raise SystemExit("邀请码不存在或不唯一，请核对 ID。")
    return matches[0]


def change_invite(state: dict[str, Any], house_id: str, key: str, delete: bool) -> None:
    house = state["houses"][house_id]
    invite = select_invite(house, key)
    if delete:
        house["invites"].remove(invite)
    else:
        invite["revoked"] = True
    house["updatedAt"] = now()
    event(state, "adminInviteDeleted" if delete else "adminInviteRevoked", ADMIN_ACTOR,
          {"houseId": house_id, "inviteId": invite["inviteId"]})


def delete_or_revoke_account(state: dict[str, Any], account_id: str, delete: bool) -> None:
    accounts = state.get("accounts", {})
    account = accounts.get(account_id)
    if not isinstance(account, dict):
        raise SystemExit("账号不存在。")
    if delete:
        del accounts[account_id]
        for house in state["houses"].values():
            members = house.get("members", [])
            remaining = [member for member in members if member.get("accountId") != account_id]
            if len(remaining) != len(members):
                house["members"] = remaining
                house["updatedAt"] = now()
            if house.get("ownerAccountId") == account_id:
                house["ownerAccountId"] = ADMIN_ACTOR
                house["updatedAt"] = now()
        event(state, "accountDeleted", ADMIN_ACTOR, {"accountId": account_id})
    else:
        account["revoked"] = True
        event(state, "accountRevoked", ADMIN_ACTOR, {"accountId": account_id})
    state["sessions"] = {
        token: session for token, session in state.get("sessions", {}).items()
        if session.get("accountId") != account_id
    }


def parser() -> argparse.ArgumentParser:
    result = argparse.ArgumentParser(description="MFL 固定牌室服务端管理工具")
    result.add_argument("--data", default=DATA_PATH, help="牌室 JSON 数据文件")
    sub = result.add_subparsers(dest="command")
    sub.add_parser("status", help="显示固定牌室状态")
    sub.add_parser("list-accounts", help="列出账号")
    sub.add_parser("list-houses", help="列出牌室（兼容旧数据）")
    sub.add_parser("show-house", help="显示当前服务器牌室详情")
    invite = sub.add_parser("create-invites", help="批量生成服务器邀请码")
    invite.add_argument("--house", default="", help=argparse.SUPPRESS)
    invite.add_argument("--count", type=int, default=1)
    invite.add_argument("--uses", type=int, default=1)
    invite.add_argument("--expires", type=int, default=0, help="Unix 时间戳，0 表示不过期")
    list_invites = sub.add_parser("list-invites", help="列出邀请码")
    list_invites.add_argument("--house", default="", help=argparse.SUPPRESS)
    for command, help_text in (("revoke-invite", "撤销邀请码"), ("delete-invite", "删除邀请码")):
        action = sub.add_parser(command, help=help_text)
        action.add_argument("invite_id", help="邀请码或邀请码 ID")
        action.add_argument("--house", default="", help=argparse.SUPPRESS)
        action.add_argument("--yes", action="store_true")
    delete = sub.add_parser("delete-account", help="删除账号并移除登录会话")
    delete.add_argument("account_id")
    delete.add_argument("--yes", action="store_true")
    revoke = sub.add_parser("revoke-account", help="撤销账号但保留记录")
    revoke.add_argument("account_id")
    revoke.add_argument("--yes", action="store_true")
    backup = sub.add_parser("backup", help="创建数据文件备份")
    backup.add_argument("--output", default="")
    return result


def run_command(args: argparse.Namespace, path: Path, state: dict[str, Any]) -> int:
    command = args.command
    if command == "status":
        house_id, house = resolve_house(state)
        print_json({"data": str(path), "schemaVersion": state.get("schemaVersion", 1), "house": house_view(house_id, house), "accounts": len(state.get("accounts", {})), "eventRoot": state.get("eventRoot", "")})
        return 0
    if command == "list-accounts":
        print_json([account_view(account_id, account) for account_id, account in state.get("accounts", {}).items()])
        return 0
    if command == "list-houses":
        print_json([house_view(*resolve_house(state))])
        return 0
    if command == "show-house":
        house_id, house = resolve_house(state)
        print_json({**house_view(house_id, house), "settings": house.get("settings", {})})
        return 0
    if command in ("create-invites", "list-invites", "revoke-invite", "delete-invite"):
        house_id, house = resolve_house(state, getattr(args, "house", ""))
        if command == "create-invites":
            created = create_invites(state, house_id, args.count, args.uses, args.expires)
            save(path, state)
            print_json(created)
            return 0
        if command == "list-invites":
            print_json([invite_view(invite) for invite in house.get("invites", [])])
            return 0
        require_yes(args.yes)
        change_invite(state, house_id, args.invite_id, command == "delete-invite")
        save(path, state)
        print("已删除邀请码。" if command == "delete-invite" else "已撤销邀请码。")
        return 0
    if command in ("delete-account", "revoke-account"):
        require_yes(args.yes)
        delete_or_revoke_account(state, args.account_id, command == "delete-account")
        save(path, state)
        print("已完成。")
        return 0
    if command == "backup":
        destination = Path(args.output).expanduser() if args.output else path.with_name(f"{path.name}.backup-{now()}")
        if path.exists():
            shutil.copy2(path, destination)
            os.chmod(destination, 0o600)
        else:
            save(destination, state)
        print(destination)
        return 0
    raise SystemExit("未知命令。")


def prompt(text: str, default: str = "") -> str:
    suffix = f" [{default}]" if default else ""
    value = input(f"{text}{suffix}: ").strip()
    return value or default


def confirm(text: str) -> bool:
    return prompt(f"{text}，输入 YES 确认") == "YES"


def show_tui_dashboard(state: dict[str, Any], path: Path) -> None:
    house_id, house = resolve_house(state)
    print("\n=== MFL 牌室管理 ===")
    print(f"数据文件：{path}")
    print(f"牌室：{house.get('name', '未命名')}  ({house_id})")
    print(f"账号：{len(state.get('accounts', {}))}  成员：{len(house.get('members', []))}  邀请：{len(house.get('invites', []))}")
    print(f"待确认对局：{len(house.get('pendingMatches', []))}  已确认对局：{len(house.get('confirmedMatches', []))}")


def manage_items(state: dict[str, Any], accounts: bool) -> list[str]:
    house_id, house = resolve_house(state)
    rows = []
    if accounts:
        roles = {member["accountId"]: member.get("role", "member") for member in house.get("members", [])}
        for key, account in state["accounts"].items():
            status = "已撤销" if account.get("revoked") else roles.get(key, "未加入")
            rows.append((key, account.get("displayName", ""), status))
    else:
        for invite in house.get("invites", []):
            status = f"剩余 {int(invite['remainingUses'])} 次"
            if invite.get("revoked"):
                status = "已撤销"
            elif 0 < invite.get("expiresAt", 0) <= now():
                status = "已过期"
            rows.append((invite["inviteId"], invite["code"], status))
    if not rows:
        print("暂无记录。")
        return []
    for index, (key, label, status) in enumerate(rows, 1):
        print(f"{index}. {label} | {status} | {key}")
    value = prompt("选择序号操作，回车返回")
    if not value:
        return []
    index = int(value)
    if not 1 <= index <= len(rows):
        raise ValueError("序号超出范围。")
    key, label, _ = rows[index - 1]
    action = prompt("1 删除  2 撤销  回车返回")
    if action not in ("1", "2"):
        return []
    operation = "删除" if action == "1" else "撤销"
    target = "账号" if accounts else "邀请码"
    if not confirm(f"{operation}{target} {label} ({key})"):
        return []
    verb = "delete" if action == "1" else "revoke"
    if accounts:
        return [verb + "-account", key, "--yes"]
    return [verb + "-invite", key, "--house", house_id, "--yes"]


def run_tui(path: Path) -> int:
    while True:
        state = load(path)
        show_tui_dashboard(state, path)
        try:
            print("\n1 账号与成员  2 邀请码  3 发行邀请码  4 备份  0 退出")
            choice = prompt("选择")
            if choice in ("0", "q", "Q"):
                return 0
            if choice in ("1", "2"):
                command = manage_items(state, choice == "1")
            elif choice == "3":
                count = int(prompt("数量", "1"))
                uses = int(prompt("每个邀请码可用次数", "1"))
                expires = int(prompt("过期 Unix 时间戳，0 为不过期", "0"))
                command = ["create-invites", "--count", str(count), "--uses", str(uses),
                           "--expires", str(expires), "--house", resolve_house(state)[0]]
            elif choice == "4":
                command = ["backup"]
            else:
                continue
            if command:
                # 不在用户输入期间持锁。只把已确认的稳定 ID 带入最新快照。
                execute(parser().parse_args(command), path)
        except (EOFError, KeyboardInterrupt):
            return 0
        except (ValueError, OSError, SystemExit) as error:
            print(f"操作失败：{error}")


def execute(args: argparse.Namespace, path: Path) -> int:
    with with_lock(path):
        return run_command(args, path, load(path))


def main() -> int:
    args = parser().parse_args()
    path = Path(args.data).expanduser().resolve()
    if args.command is None:
        return run_tui(path)
    return execute(args, path)


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except BrokenPipeError:
        raise SystemExit(0)

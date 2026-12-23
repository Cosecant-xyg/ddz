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
import sys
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
            state[key] = {}
    for key in ("events", "ledgerEntries", "auditLogs"):
        if not isinstance(state.get(key), list):
            state[key] = []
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
        os.chmod(temporary_name, 0o600)
        os.replace(temporary_name, path)
        ensure_data_permissions(path)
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
    if requested:
        house = houses.get(requested)
        if not isinstance(house, dict):
            raise SystemExit("牌室不存在。")
        return requested, house
    server_id = str(state.get("serverHouseId", ""))
    if server_id and isinstance(houses.get(server_id), dict):
        return server_id, houses[server_id]
    if len(houses) == 1:
        house_id, house = next(iter(houses.items()))
        return str(house_id), house
    if not houses:
        raise SystemExit("尚未初始化服务器牌室。")
    raise SystemExit("检测到多个历史牌室，请使用 --house 指定要维护的牌室。")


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


def revoke_invite(state: dict[str, Any], house_id: str, invite_id: str) -> None:
    house = state["houses"][house_id]
    for invite in house.get("invites", []):
        if str(invite.get("inviteId", "")) == invite_id:
            invite["revoked"] = True
            house["updatedAt"] = now()
            event(state, "adminInviteRevoked", ADMIN_ACTOR, {"houseId": house_id, "inviteId": invite_id})
            return
    raise SystemExit("邀请码不存在。")


def delete_or_revoke_account(state: dict[str, Any], account_id: str, delete: bool) -> None:
    accounts = state.get("accounts", {})
    account = accounts.get(account_id)
    if not isinstance(account, dict):
        raise SystemExit("账号不存在。")
    owned = [house_id for house_id, house in state.get("houses", {}).items() if house.get("ownerAccountId") == account_id]
    if delete and owned:
        raise SystemExit(f"账号仍拥有牌室，不能删除：{', '.join(owned)}")
    if delete:
        del accounts[account_id]
        for house in state.get("houses", {}).values():
            house["members"] = [member for member in house.get("members", []) if member.get("accountId") != account_id]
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
    invite.add_argument("--house", default="", help="兼容旧数据时指定牌室 ID")
    invite.add_argument("--count", type=int, default=1)
    invite.add_argument("--uses", type=int, default=1)
    invite.add_argument("--expires", type=int, default=0, help="Unix 时间戳，0 表示不过期")
    list_invites = sub.add_parser("list-invites", help="列出邀请码")
    list_invites.add_argument("--house", default="")
    revoke_invite_parser = sub.add_parser("revoke-invite", help="撤销邀请码")
    revoke_invite_parser.add_argument("invite_id")
    revoke_invite_parser.add_argument("--house", default="")
    revoke_invite_parser.add_argument("--yes", action="store_true")
    delete = sub.add_parser("delete-account", help="删除账号并移除登录会话")
    delete.add_argument("account_id")
    delete.add_argument("--yes", action="store_true")
    revoke = sub.add_parser("revoke-account", help="撤销账号但保留记录")
    revoke.add_argument("account_id")
    revoke.add_argument("--yes", action="store_true")
    delete_house = sub.add_parser("delete-house", help="删除没有成员和对局数据的历史牌室")
    delete_house.add_argument("house_id")
    delete_house.add_argument("--yes", action="store_true")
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
        print_json([house_view(str(house_id), house) for house_id, house in state.get("houses", {}).items()])
        return 0
    if command == "show-house":
        house_id, house = resolve_house(state)
        print_json({**house_view(house_id, house), "settings": house.get("settings", {})})
        return 0
    if command in ("create-invites", "list-invites", "revoke-invite"):
        house_id, house = resolve_house(state, getattr(args, "house", ""))
        if command == "create-invites":
            print_json(create_invites(state, house_id, args.count, args.uses, args.expires))
            save(path, state)
            return 0
        if command == "list-invites":
            print_json([invite_view(invite) for invite in house.get("invites", [])])
            return 0
        require_yes(args.yes)
        revoke_invite(state, house_id, args.invite_id)
        save(path, state)
        print("已撤销邀请码。")
        return 0
    if command in ("delete-account", "revoke-account"):
        require_yes(args.yes)
        delete_or_revoke_account(state, args.account_id, command == "delete-account")
        save(path, state)
        print("已完成。")
        return 0
    if command == "delete-house":
        require_yes(args.yes)
        house = state.get("houses", {}).get(args.house_id)
        if not isinstance(house, dict):
            raise SystemExit("牌室不存在。")
        if len(house.get("members", [])) > 1 or house.get("confirmedMatches") or house.get("pendingMatches"):
            raise SystemExit("牌室仍有其他成员或对局记录，拒绝删除。")
        del state["houses"][args.house_id]
        if str(state.get("serverHouseId", "")) == args.house_id:
            state["serverHouseId"] = ""
        event(state, "houseDeleted", ADMIN_ACTOR, {"houseId": args.house_id})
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


def run_tui(path: Path) -> int:
    lock = with_lock(path)
    try:
        state = load(path)
        while True:
            show_tui_dashboard(state, path)
            print("\n1 账号列表")
            print("2 成员列表")
            print("3 发行邀请码")
            print("4 查看邀请码")
            print("5 撤销邀请码")
            print("6 撤销账号")
            print("7 删除账号")
            print("8 创建备份")
            print("9 重新读取数据")
            print("0 退出")
            choice = prompt("请选择")
            try:
                house_id, house = resolve_house(state)
                if choice == "0":
                    return 0
                if choice == "1":
                    for account_id, account in state.get("accounts", {}).items():
                        view = account_view(account_id, account)
                        print(f"- {view['displayName']} | {account_id} | {'已撤销' if view['revoked'] else '正常'} | 设备 {view['devices']}")
                    input("回车继续")
                elif choice == "2":
                    for member in house.get("members", []):
                        account_id = str(member.get("accountId", ""))
                        account = state.get("accounts", {}).get(account_id, {})
                        print(f"- {member.get('displayName', account.get('displayName', '成员'))} | {account_id} | {member.get('role', 'member')}")
                    input("回车继续")
                elif choice == "3":
                    count = int(prompt("数量", "1"))
                    uses = int(prompt("每个邀请码可用次数", "1"))
                    expires = int(prompt("过期 Unix 时间戳，0 为不过期", "0"))
                    created = create_invites(state, house_id, count, uses, expires)
                    save(path, state)
                    print("已发行邀请码：")
                    for invite in created:
                        print(f"  {invite['code']}  （剩余 {invite['remainingUses']} 次）")
                    input("回车继续")
                elif choice == "4":
                    for invite in house.get("invites", []):
                        view = invite_view(invite)
                        status = "已撤销" if view["revoked"] else f"剩余 {view['remainingUses']} 次"
                        print(f"- {view['code']} | {view['inviteId']} | {status}")
                    input("回车继续")
                elif choice == "5":
                    invite_id = prompt("邀请码 ID")
                    if confirm("撤销这个邀请码"):
                        revoke_invite(state, house_id, invite_id)
                        save(path, state)
                        print("已撤销。")
                elif choice in ("6", "7"):
                    account_id = prompt("账号 ID")
                    if confirm("删除账号" if choice == "7" else "撤销账号"):
                        delete_or_revoke_account(state, account_id, choice == "7")
                        save(path, state)
                        print("已完成。")
                elif choice == "8":
                    destination = Path(prompt("备份路径", str(path.with_name(f'{path.name}.backup-{now()}')))).expanduser()
                    shutil.copy2(path, destination)
                    os.chmod(destination, 0o600)
                    print(f"备份已创建：{destination}")
                    input("回车继续")
                elif choice == "9":
                    state = load(path)
                    print("已重新读取数据。")
                else:
                    print("无效选项。")
            except (ValueError, SystemExit) as error:
                print(f"操作失败：{error}")
                input("回车继续")
    finally:
        lock.close()


def main() -> int:
    args = parser().parse_args()
    path = Path(args.data).expanduser().resolve()
    if args.command is None:
        return run_tui(path)
    lock = with_lock(path)
    try:
        return run_command(args, path, load(path))
    finally:
        lock.close()


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except BrokenPipeError:
        raise SystemExit(0)

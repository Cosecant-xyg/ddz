#!/usr/bin/env python3
"""Small, local-only administrator for the MFL house JSON store.

The service keeps the data file under the deploy account. This tool uses an
exclusive lock and atomic replacement so it can be run while the service is
stopped during maintenance.
"""

from __future__ import annotations

import argparse
import fcntl
import hashlib
import json
import os
import secrets
import shutil
import sys
import tempfile
import time
from pathlib import Path
from typing import Any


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
    with path.open(encoding="utf-8") as source:
        value = json.load(source)
    if not isinstance(value, dict):
        raise SystemExit(f"数据文件不是 JSON 对象：{path}")
    state = empty_state()
    state.update(value)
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
        os.replace(temporary_name, path)
    finally:
        if os.path.exists(temporary_name):
            os.unlink(temporary_name)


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


def account_view(account_id: str, account: dict[str, Any]) -> dict[str, Any]:
    return {
        "accountId": account_id,
        "displayName": account.get("displayName", ""),
        "createdAt": account.get("createdAt", 0),
        "revoked": bool(account.get("revoked", False)),
        "devices": len(account.get("devices", [])),
    }


def print_json(value: Any) -> None:
    print(json.dumps(value, ensure_ascii=False, indent=2))


def parser() -> argparse.ArgumentParser:
    result = argparse.ArgumentParser(description="MFL 牌室服务端账号管理")
    result.add_argument("--data", default="/var/lib/mfl-ddz/house-server.json", help="牌室 JSON 数据文件")
    sub = result.add_subparsers(dest="command", required=True)
    sub.add_parser("list-accounts", help="列出账号")
    sub.add_parser("list-houses", help="列出牌室")
    invite = sub.add_parser("create-invites", help="为牌室创建批量邀请码")
    invite.add_argument("--house", required=True, help="牌室 ID")
    invite.add_argument("--count", type=int, default=1)
    invite.add_argument("--uses", type=int, default=1)
    invite.add_argument("--expires", type=int, default=0, help="Unix 时间戳，0 表示不过期")
    delete = sub.add_parser("delete-account", help="删除账号并移除其登录会话")
    delete.add_argument("account_id")
    delete.add_argument("--yes", action="store_true", help="确认删除")
    delete_house = sub.add_parser("delete-house", help="删除没有成员对局数据的牌室")
    delete_house.add_argument("house_id")
    delete_house.add_argument("--yes", action="store_true", help="确认删除")
    revoke = sub.add_parser("revoke-account", help="撤销账号但保留记录")
    revoke.add_argument("account_id")
    revoke.add_argument("--yes", action="store_true", help="确认撤销")
    backup = sub.add_parser("backup", help="创建数据文件备份")
    backup.add_argument("--output", default="")
    return result


def main() -> int:
    args = parser().parse_args()
    path = Path(args.data).expanduser().resolve()
    lock = with_lock(path)
    try:
        state = load(path)
        if args.command == "list-accounts":
            print_json([account_view(account_id, account) for account_id, account in state.get("accounts", {}).items()])
            return 0
        if args.command == "list-houses":
            print_json([{"houseId": house_id, "name": house.get("name", ""), "ownerAccountId": house.get("ownerAccountId", ""), "members": len(house.get("members", [])), "invites": len(house.get("invites", []))} for house_id, house in state.get("houses", {}).items()])
            return 0
        if args.command == "backup":
            destination = Path(args.output) if args.output else path.with_name(f"{path.name}.backup-{now()}")
            if path.exists():
                shutil.copy2(path, destination)
            else:
                save(destination, state)
            print(destination)
            return 0
        if args.command == "create-invites":
            if not 1 <= args.count <= 1000 or not 1 <= args.uses <= 100000:
                raise SystemExit("count 需在 1..1000，uses 需在 1..100000。")
            house = state.get("houses", {}).get(args.house)
            if not isinstance(house, dict):
                raise SystemExit("牌室不存在。")
            invites = house.setdefault("invites", [])
            created = []
            for _ in range(args.count):
                invite = {"inviteId": random_id("invite", 12), "code": random_id("join", 10).replace("-", "").upper(), "createdBy": "server-admin", "createdAt": now(), "expiresAt": max(0, args.expires), "remainingUses": args.uses, "revoked": False}
                invites.append(invite)
                created.append(invite)
            house["updatedAt"] = now()
            event(state, "adminInvitesCreated", "server-admin", {"houseId": args.house, "count": args.count})
            save(path, state)
            print_json(created)
            return 0
        if args.command in ("delete-account", "revoke-account"):
            if not args.yes:
                raise SystemExit("此操作会修改账号数据，请追加 --yes。")
            accounts = state.get("accounts", {})
            account = accounts.get(args.account_id)
            if not isinstance(account, dict):
                raise SystemExit("账号不存在。")
            if args.command == "revoke-account":
                account["revoked"] = True
                state["sessions"] = {token: session for token, session in state.get("sessions", {}).items() if session.get("accountId") != args.account_id}
                event(state, "accountRevoked", "server-admin", {"accountId": args.account_id})
            else:
                owned = [house_id for house_id, house in state.get("houses", {}).items() if house.get("ownerAccountId") == args.account_id]
                if owned:
                    raise SystemExit(f"账号仍拥有牌室，先转移或删除牌室：{', '.join(owned)}")
                del accounts[args.account_id]
                state["sessions"] = {token: session for token, session in state.get("sessions", {}).items() if session.get("accountId") != args.account_id}
                for house in state.get("houses", {}).values():
                    house["members"] = [member for member in house.get("members", []) if member.get("accountId") != args.account_id]
                event(state, "accountDeleted", "server-admin", {"accountId": args.account_id})
            save(path, state)
            print("已完成。")
            return 0
        if args.command == "delete-house":
            if not args.yes:
                raise SystemExit("此操作会删除牌室数据，请追加 --yes。")
            house = state.get("houses", {}).get(args.house_id)
            if not isinstance(house, dict):
                raise SystemExit("牌室不存在。")
            if len(house.get("members", [])) > 1 or house.get("confirmedMatches") or house.get("pendingMatches"):
                raise SystemExit("牌室仍有其他成员或对局记录，拒绝删除。")
            del state["houses"][args.house_id]
            event(state, "houseDeleted", "server-admin", {"houseId": args.house_id})
            save(path, state)
            print("已完成。")
            return 0
        raise SystemExit("未知命令。")
    finally:
        lock.close()


if __name__ == "__main__":
    main()

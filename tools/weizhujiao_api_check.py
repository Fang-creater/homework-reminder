#!/usr/bin/env python3
"""用微助教学生端链接验证「直接调接口」能不能读到作业（不需要装 App）。

用法：
  python tools/weizhujiao_api_check.py "https://v18.teachermate.cn/wechat-pro-ssr/student/homework?openid=xxxx"

它会：
  1. 从链接里取出 openid；
  2. 调 /wechat-api/v1/homework/courses 和 /wechat-api/v1/homework?courseId=…；
  3. 按 App 的规则（只要 status 1 未完成 / 3 已超时）打印作业、课程、截止时间。

如果这里能读到、App 读不到，把输出发给开发者；如果这里报「登录信息失效」，说明 openid 过期，重新从微信复制链接。
"""
from __future__ import annotations

import datetime as dt
import json
import sys
import urllib.error
import urllib.parse
import urllib.request

UA = (
    "Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 "
    "(KHTML, like Gecko) Mobile/15E148 MicroMessenger/8.0.50(0x1800322c) NetType/WIFI Language/zh_CN"
)
COURSES = "https://v18.teachermate.cn/wechat-api/v1/homework/courses"
HOMEWORK = "https://v18.teachermate.cn/wechat-api/v1/homework"


def openid_from(url: str) -> str:
    query = urllib.parse.urlparse(url).query
    values = urllib.parse.parse_qs(query)
    if "openid" not in values or not values["openid"]:
        raise SystemExit("链接里没有 openid 参数")
    return values["openid"][0]


def call(url: str, openid: str) -> dict:
    request = urllib.request.Request(url, headers={
        "openid": openid,
        "Accept": "application/json",
        "User-Agent": UA,
        "Referer": "https://v18.teachermate.cn/wechat-pro-ssr/student/homework?openid=" + openid,
    })
    try:
        with urllib.request.urlopen(request, timeout=20) as response:
            body = response.read().decode("utf-8", errors="replace")
    except urllib.error.HTTPError as error:
        body = error.read().decode("utf-8", errors="replace")
        if "登录信息失效" in body:
            raise SystemExit("登录信息失效：openid 已过期，请重新从微信复制学生端链接") from error
        raise SystemExit(f"HTTP {error.code}: {body[:200]}") from error
    if "登录信息失效" in body:
        raise SystemExit("登录信息失效：openid 已过期，请重新从微信复制学生端链接")
    return json.loads(body)


def main() -> None:
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    openid = openid_from(sys.argv[1])
    print("openid:", openid[:8] + "…")

    courses = call(COURSES, openid).get("courses", [])
    print(f"课堂：{len(courses)} 个")
    total = 0
    for course in courses:
        course_id = course.get("id")
        name = course.get("name", "")
        homework = call(f"{HOMEWORK}?courseId={course_id}", openid).get("homeworkList", [])
        pending = [item for item in homework if item.get("status") in (1, 3)]
        if pending:
            print(f"\n《{name}》（id={course_id}）待办 {len(pending)} 项")
        for item in pending:
            status = "已超时" if item.get("status") == 3 else "未完成"
            deadline = item.get("deadline", "")
            local = ""
            try:
                parsed = dt.datetime.fromisoformat(deadline.replace("Z", "+00:00"))
                local = parsed.astimezone().strftime("%Y-%m-%d %H:%M")
            except ValueError:
                local = deadline
            print(f"  · {item.get('name')}｜{status}｜截止 {local}（原始 {deadline}）")
            total += 1
    print(f"\n合计待办 {total} 项")


if __name__ == "__main__":
    main()

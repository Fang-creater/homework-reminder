#!/usr/bin/env python3
"""查 GitHub 上的同类实现（前人智慧），用于评估有哪些做法可以借鉴。

用法：
  $env:GITHUB_TOKEN="..."  (可选；不设也能查，但会限流)
  python tools/github_research.py
"""
from __future__ import annotations

import json
import os
import urllib.parse
import urllib.request

QUERIES = [
    "微助教",
    "weizhujiao",
    "teachermate",
    "学在华科大",
    "smartcourse hust",
    "hust cas 登录",
    "hust 课程平台 爬虫",
    "作业提醒 ios",
    "作业 ddl 提醒",
    "学习通 作业 提醒",
    "WKWebsiteDataStore cookie 持久化",
    "iOS 验证码 识别 Vision 登录",
]
CODE_QUERIES = [
    "smartcourse.hust.edu.cn",
    "wechat-api/v1/homework",
    "pass.hust.edu.cn/cas",
]


def get(url: str) -> dict:
    headers = {"Accept": "application/vnd.github+json", "User-Agent": "hw-reminder-research"}
    token = os.environ.get("GITHUB_TOKEN", "").strip()
    if token:
        headers["Authorization"] = "token " + token
    request = urllib.request.Request(url, headers=headers)
    with urllib.request.urlopen(request, timeout=25) as response:
        return json.loads(response.read().decode("utf-8", errors="replace"))


def search_repos(query: str) -> None:
    url = "https://api.github.com/search/repositories?q=" + urllib.parse.quote(query) + "&sort=stars&order=desc&per_page=6"
    try:
        data = get(url)
    except Exception as error:  # noqa: BLE001
        print(f"\n## {query}: 查询失败 {error}")
        return
    print(f"\n## {query}（{data.get('total_count', 0)} 个结果）")
    for item in data.get("items", [])[:6]:
        desc = (item.get("description") or "")[:110]
        print(f"  - {item['full_name']}  ★{item['stargazers_count']}  {item.get('language') or '-'}  {item.get('pushed_at','')[:10]}")
        if desc:
            print(f"      {desc}")


def search_code(query: str) -> None:
    url = "https://api.github.com/search/code?q=" + urllib.parse.quote(query) + "&per_page=8"
    try:
        data = get(url)
    except Exception as error:  # noqa: BLE001
        print(f"\n## code:{query}: 失败（可能需要登录/权限）{error}")
        return
    print(f"\n## code:{query}（{data.get('total_count', 0)} 个文件）")
    for item in data.get("items", [])[:8]:
        print(f"  - {item['repository']['full_name']} :: {item['path']}")


def main() -> None:
    for query in QUERIES:
        search_repos(query)
    for query in CODE_QUERIES:
        search_code(query)


if __name__ == "__main__":
    main()

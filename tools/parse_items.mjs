// 把「网页提取出的原始文本」转成桥接协议里的作业 JSON。
//
// 输入：{ "sources": [ { "platform": "微助教", "items": [ { "text": "...", "href": "..." } ] } ] }
// 输出：{ "items": [ { id, title, course, platform, deadline, notes, reminders } ] }
//
// 与 App 内的 Swift 解析器同规则（本文件复用 tools/parser_check.mjs 里的实现）。
import { readFileSync, writeFileSync } from "node:fs";
import { parse } from "./parser_check.mjs";

const inputPath = process.argv[2];
const outputPath = process.argv[3];
if (!inputPath || !outputPath) {
  console.error("用法：node tools/parse_items.mjs <输入.json> <输出.json>");
  process.exit(2);
}

const payload = JSON.parse(readFileSync(inputPath, "utf-8").replace(/^\uFEFF/, ""));
const sources = payload.sources || [{ platform: payload.platform || "个人", items: payload.items || [] }];
const reminders = payload.reminders || [2880, 720, 120];

function toIso(local) {
  // 解析器输出形如 "2026-12-12 23:59"（本地时间）
  const match = /^(\d{4})-(\d{2})-(\d{2}) (\d{2}):(\d{2})$/.exec(String(local).trim());
  if (!match) return null;
  const [, year, month, day, hour, minute] = match;
  const date = new Date(Number(year), Number(month) - 1, Number(day), Number(hour), Number(minute));
  const offsetMinutes = -date.getTimezoneOffset();
  const sign = offsetMinutes >= 0 ? "+" : "-";
  const absolute = Math.abs(offsetMinutes);
  const offset = `${sign}${String(Math.floor(absolute / 60)).padStart(2, "0")}:${String(absolute % 60).padStart(2, "0")}`;
  return `${year}-${month}-${day}T${hour}:${minute}:00${offset}`;
}

const results = [];
const seen = new Set();
let skipped = 0;

for (const source of sources) {
  const platform = source.platform || "个人";
  for (const item of source.items || []) {
    const text = String(item.text || "").trim();
    if (text.length < 4) {
      skipped += 1;
      continue;
    }
    const parsedList = parse(text);
    if (!parsedList.length) {
      skipped += 1;
      continue;
    }
    for (const parsed of parsedList) {
      const deadline = toIso(parsed.deadline);
      if (!deadline) {
        skipped += 1;
        continue;
      }
      const id = `web|${platform}|${parsed.title}|${deadline}`;
      if (seen.has(id)) continue;
      seen.add(id);
      results.push({
        id,
        title: parsed.title,
        course: parsed.course || "",
        platform,
        deadline,
        notes: text.slice(0, 600),
        reminders,
      });
    }
  }
}

writeFileSync(outputPath, JSON.stringify({ items: results }, null, 2), "utf-8");
console.log(`解析出 ${results.length} 项作业，跳过 ${skipped} 条无法识别的内容`);

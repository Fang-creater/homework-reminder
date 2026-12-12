// 解析器规则验证：用与 Swift 版完全相同的正则和优先级逻辑跑一遍样例消息。
// 目的：在没有 Xcode 的 Windows 上先验证「消息 → 作业」的识别规则是否正确。
// 用法：node tools/parser_check.mjs

import { pathToFileURL } from "node:url";

let NOW = new Date();

/** 测试用：把「现在」固定成某一天。 */
export function setNow(date) {
  NOW = date;
}

const isMain =
  Boolean(process.argv[1]) && import.meta.url === pathToFileURL(process.argv[1]).href;

const pad = (n) => String(n).padStart(2, "0");
const fmt = (d) =>
  `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())} ${pad(d.getHours())}:${pad(d.getMinutes())}`;

function normalize(text) {
  let out = "";
  for (const ch of text) {
    const code = ch.codePointAt(0);
    if (code >= 0xff10 && code <= 0xff19) out += String.fromCharCode(code - 0xfee0);
    else if (code === 0xff0f) out += "/";
    else if (code === 0xff0d || code === 0x2013 || code === 0x2014 || code === 0x2212) out += "-";
    else if (code === 0xff0e) out += ".";
    else if (code === 0x3000) out += " ";
    else if (code >= 0x200b && code <= 0x200f) continue;
    else if (code === 0xfeff) continue;
    else out += ch;
  }
  return out.replace(/\r\n/g, "\n").replace(/\r/g, "\n");
}

function match(pattern, text) {
  const re = new RegExp(pattern, "i");
  const m = re.exec(text);
  if (!m) return null;
  return Array.from(m, (g) => (g === undefined ? "" : g));
}

function clock(groups, hourIndex, minuteIndex) {
  if (groups.length <= Math.max(hourIndex, minuteIndex)) return { hour: null, minute: null };
  const h = parseInt(groups[hourIndex], 10);
  const m = parseInt(groups[minuteIndex], 10);
  return { hour: Number.isNaN(h) ? null : h, minute: Number.isNaN(m) ? null : m };
}

function makeDate(year, month, day, hour, minute, rollYear) {
  if (!(month >= 1 && month <= 12) || !(day >= 1 && day <= 31)) return null;
  let h = hour === null ? 23 : hour;
  let mi = minute === null ? 59 : minute;
  if (h >= 24) { h = 23; mi = 59; }
  if (h === 0 && mi === 0) { h = 23; mi = 59; }
  if (h < 0 || h > 23 || mi < 0 || mi > 59) return null;
  const d = new Date(year, month - 1, day, h, mi, 0, 0);
  if (d.getMonth() !== month - 1 || d.getDate() !== day) return null;
  if (rollYear && d.getTime() < NOW.getTime() - 30 * 24 * 3600 * 1000) {
    return new Date(year + 1, month - 1, day, h, mi, 0, 0);
  }
  return d;
}

function dayOffset(token, hour, minute) {
  let offset = 0;
  if (token === "今天" || token === "今晚" || token === "今早") offset = 0;
  else if (token === "明天" || token === "明晚" || token === "明早") offset = 1;
  else if (token === "后天") offset = 2;
  else if (token === "大后天") offset = 3;
  const d = new Date(NOW);
  d.setDate(d.getDate() + offset);
  return makeDate(d.getFullYear(), d.getMonth() + 1, d.getDate(), hour, minute, false);
}

function daysLater(days) {
  const d = new Date(NOW);
  d.setDate(d.getDate() + days);
  return makeDate(d.getFullYear(), d.getMonth() + 1, d.getDate(), 23, 59, false);
}

/** 「剩余 X 天 Y 小时 Z 分钟」→ 截止时间（按当前时刻推算）。 */
function countdownDate(days, hours, minutes) {
  const interval = (days * 86400 + hours * 3600 + minutes * 60) * 1000;
  return new Date(NOW.getTime() + interval);
}

function nextWeekday(token, hour, minute) {
  const map = { 日: 0, 天: 0, 一: 1, 二: 2, 三: 3, 四: 4, 五: 5, 六: 6 };
  if (!(token in map)) return null;
  let delta = map[token] - NOW.getDay();
  if (delta <= 0) delta += 7;
  const d = new Date(NOW);
  d.setDate(d.getDate() + delta);
  return makeDate(d.getFullYear(), d.getMonth() + 1, d.getDate(), hour, minute, false);
}

function parseDate(text) {
  let g;

  if ((g = match("(\\d{4})\\s*[-/.年]\\s*(\\d{1,2})\\s*[-/.月]\\s*(\\d{1,2})\\s*日?(?:\\s*(\\d{1,2})\\s*[:：]\\s*(\\d{2}))?", text))) {
    const t = clock(g, 4, 5);
    const d = makeDate(+g[1], +g[2], +g[3], t.hour, t.minute, false);
    if (d) return d;
  }

  if ((g = match("(今天|明天|后天|大后天|今晚|明晚|今早|明早)[^\\d]{0,6}(\\d{1,2})\\s*[:：]\\s*(\\d{2})", text))) {
    let h = +g[2];
    if (["今晚", "明晚"].includes(g[1]) && h < 12) h += 12;
    const d = dayOffset(g[1], h, +g[3]);
    if (d) return d;
  }

  if ((g = match("(今天|明天|后天|大后天|今晚|明晚)[^\\d]{0,4}(\\d{1,2})\\s*点(?:(\\d{1,2})\\s*分)?", text))) {
    let h = +g[2];
    if (["今晚", "明晚"].includes(g[1]) && h < 12) h += 12;
    const d = dayOffset(g[1], h, g[3] ? +g[3] : 0);
    if (d) return d;
  }

  if ((g = match("(\\d{1,2})\\s*月\\s*(\\d{1,2})\\s*日?(?:\\s*(\\d{1,2})\\s*[:：]\\s*(\\d{2}))?", text))) {
    const t = clock(g, 3, 4);
    const d = makeDate(NOW.getFullYear(), +g[1], +g[2], t.hour, t.minute, true);
    if (d) return d;
  }

  if ((g = match("(?:周|星期|礼拜)([一二三四五六日天])\\s*[^\\d]{0,4}(\\d{1,2})\\s*[:：]\\s*(\\d{2})", text))) {
    const d = nextWeekday(g[1], +g[2], +g[3]);
    if (d) return d;
  }

  if ((g = match("(\\d{1,2})\\s*天(?:后|以后|之后)", text))) {
    const d = daysLater(+g[1]);
    if (d) return d;
  }

  if ((g = match("(?:剩余|还剩|还有|尚有|剩余时间|倒计时)\\s*(\\d{1,3})\\s*天(?:\\s*(\\d{1,2})\\s*小时)?(?:\\s*(\\d{1,2})\\s*分(?:钟)?)?", text))) {
    const d = countdownDate(+g[1] || 0, g[2] ? +g[2] : 0, g[3] ? +g[3] : 0);
    if (d) return d;
  }

  if ((g = match("(?:剩余|还剩|还有|尚有|剩余时间|倒计时)\\s*(\\d{1,3})\\s*小时(?:\\s*(\\d{1,2})\\s*分(?:钟)?)?", text))) {
    const d = countdownDate(0, +g[1] || 0, g[2] ? +g[2] : 0);
    if (d) return d;
  }

  if ((g = match("(?:剩余|还剩|还有|尚有|剩余时间|倒计时)\\s*(\\d{1,3})\\s*分(?:钟)?", text))) {
    const d = countdownDate(0, 0, +g[1] || 0);
    if (d) return d;
  }

  if ((g = match("(\\d{1,2})\\s*[-/]\\s*(\\d{1,2})(?!\\d)(?:\\s*日)?(?:\\s*(\\d{1,2})\\s*[:：]\\s*(\\d{2}))?", text))) {
    const t = clock(g, 3, 4);
    const d = makeDate(NOW.getFullYear(), +g[1], +g[2], t.hour, t.minute, true);
    if (d) return d;
  }

  if ((g = match("(今天|明天|后天|大后天|今晚|明晚)", text))) {
    const d = dayOffset(g[1], 23, 59);
    if (d) return d;
  }

  return null;
}

function lastDate(text) {
  const re = /(?:\d{4}\s*[-/.年]\s*\d{1,2}\s*[-/.月]\s*\d{1,2}|\d{1,2}\s*月\s*\d{1,2}\s*日?|\d{1,2}\s*[-/]\s*\d{1,2}|\d{1,2}\s*天(?:后|以后|之后))(?:(?!\d)[\s\S]){0,4}?\d{1,2}\s*[:：]\s*\d{2}/g;
  const limit = NOW.getTime() + 400 * 24 * 3600 * 1000;
  let best = null;
  for (const m of text.matchAll(re)) {
    const d = parseDate(m[0]);
    if (d && d.getTime() <= limit && (!best || d.getTime() > best.getTime())) best = d;
  }
  return best;
}

function deadline(text) {
  const markers = ["截止时间", "截止日期", "提交截止", "提交时间", "结束时间", "截止", "截至", "ddl", "deadline", "到期", "due", "请于", "请在"];
  const lower = text.toLowerCase();
  for (const marker of markers) {
    let start = 0;
    while (start < text.length) {
      const idx = lower.indexOf(marker.toLowerCase(), start);
      if (idx < 0) break;
      const tail = text.slice(idx + marker.length, idx + marker.length + 48);
      const d = parseDate(tail);
      if (d) return d;
      start = idx + marker.length;
    }
  }
  const whole = parseDate(text);
  if (whole) return whole;
  return lastDate(text);
}

function extractTitle(text) {
  const labelled = match(
    "(?:^|\\n)\\s*(?:作业名称|作业标题|作业题目|标题|任务名称|任务标题|任务|作业)\\s*[:：]\\s*([^\\n]{1,60})",
    text
  );
  if (labelled) return cleanTitle(labelled[1]);

  // 「还有 2 天截止：物理实验报告」→ 冒号后面才是标题（排除时间里的冒号）
  const ca = text.indexOf("：");
  const cb = text.indexOf(":");
  const colonIndex = ca < 0 ? cb : cb < 0 ? ca : Math.min(ca, cb);
  if (colonIndex > 0) {
    const pre = text.slice(0, colonIndex).split("\n").pop().trim();
    const post = text.slice(colonIndex + 1).split("\n")[0].trim();
    if (
      pre.length <= 14 &&
      !/\d\s*$/.test(pre) &&
      post.length >= 2 &&
      !/^\d/.test(post) &&
      !/^(?:剩余|还剩|还有|尚有|倒计时)/.test(post) &&
      /截止|还剩|还有|剩余|提交|ddl|时间|提醒|通知|作业/i.test(pre) &&
      !isDateOnly(post)
    ) {
      return cleanTitle(post);
    }
  }

  const lines = text.split("\n").map((l) => l.trim()).filter(Boolean);
  const candidates = lines.filter(
    (l) => l.length >= 2 && !isDateOnly(l) && !isPlatformOnly(l) && !isStatusOnly(l) && !/(课程群|群聊|群$)/.test(l)
  );
  const preferred =
    candidates.find((l) => /作业|任务|习题|报告|实验|练习|论文|期末|自测|测验|课后题/.test(l)) ||
    candidates.find((l) => /提交|请/.test(l)) ||
    candidates[0] ||
    "";
  return cleanTitle(preferred);
}

function isStatusOnly(line) {
  const trimmed = line.trim();
  if (trimmed.length > 12) return false;
  return ["未提交", "已提交", "已完成", "未完成", "进行中", "已结束", "未开始", "待提交", "已过期", "已批阅", "待批阅", "补交", "查看详情"].some(
    (word) => trimmed.includes(word)
  );
}

function cleanTitle(raw) {
  let title = raw.trim();

  // 列表序号：1. / 1、/ （1）
  title = title.replace(/^(?:\d{1,2}[.、)）]|（\d{1,2}）|\(\d{1,2}\))\s*/, "");

  // 开头的【…】/[…]
  while (title.length && (title[0] === "【" || title[0] === "[")) {
    const end = title.search(/[】\]]/);
    if (end < 0) break;
    title = title.slice(end + 1).trim();
  }

  // 说话人：王老师：/ 班主任：
  title = title.replace(/^[^\s，,。:：]{1,10}(?:老师|班主任|助教|班长)\s*[:：]?\s*/, "");

  const prefixes = ["@所有人", "@全体成员", "微助教作业提醒", "微助教", "企业微信", "企微", "智慧课程平台", "课程平台", "作业通知", "作业提醒", "通知", "注意", "提醒", "本周", "这周", "今日", "本次", "作业", "任务"];
  let changed = true;
  while (changed) {
    changed = false;
    for (const prefix of prefixes) {
      if (title.startsWith(prefix)) {
        title = title.slice(prefix.length).trim();
        for (const mark of ["：", ":", "-", "—", "，", ",", " "]) {
          if (title.startsWith(mark)) title = title.slice(mark.length).trim();
        }
        changed = true;
      }
    }
  }

  // 截止/说明性信息不放进标题
  for (const marker of ["截止时间", "截止日期", "提交截止", "提交时间", "结束时间", "截止", "ddl", "DDL", "请于", "请在", "前提交", "前完成", "前上传", "发布", "更新", "，", "；", "。", "|", "未提交", "待批阅", "已批阅", "已提交", "已完成", "未完成", "进行中", "已结束", "剩余", "还剩", "倒计时"]) {
    const idx = title.indexOf(marker);
    if (idx >= 0) title = title.slice(0, idx);
  }

  // 去掉尾部的日期时间碎片
  for (let i = 0; i < 3; i += 1) title = stripTrailingDateTime(title);
  title = title.replace(/\s*(?:未提交|已提交|已完成|未完成|进行中|已结束|未开始|待提交|已过期|已批阅)\s*$/, "");
  title = title.replace(/\s+(?:作业|任务|考试)\s*$/, "");

  title = title.replace(/^[\s：:，,。;；\-—|｜]+|[\s：:，,。;；\-—|｜]+$/g, "");

  if (!title) return "未命名作业";
  if (/^[\d\s:：.\-]+$/.test(title)) return "未命名作业";
  if (/^[^\s]{1,12}(?:老师|班主任|助教)$/.test(title)) return "未命名作业";
  return title.slice(0, 40);
}

function stripTrailingDateTime(text) {
  const patterns = [
    /[\s，,]*(?:(?:今天|明天|后天|今晚|明晚|本周|这周|周[一二三四五六日天]|星期[一二三四五六日天]|礼拜[一二三四五六日天])\s*)?\d{1,2}\s*[:：]\s*\d{2}\s*$/,
    /[\s，,]*\d{4}\s*[-/.年]\s*\d{1,2}\s*[-/.月]\s*\d{1,2}\s*日?\s*$/,
    /[\s，,]*(?:(?:今天|明天|后天|今晚|明晚|周[一二三四五六日天])\s*)?\d{1,2}\s*月\s*\d{1,2}\s*日?\s*$/,
    /[\s，,]*\d{1,2}\s*[-/]\s*\d{1,2}\s*$/,
    /[\s，,]*\d{1,2}\s*天\s*$/,
    /[\s，,]*(?:今晚|明晚|今天|明天)\s*\d{1,2}\s*点(?:半|\d{1,2}\s*分)?\s*$/,
    /[\s，,]*(?:于|在|从)\s*$/,
    /[\s，,]*(?:还有|还剩|剩余|仅剩|剩余时间)\s*$/,
    /[\s，,]*(?:前|之前)\s*$/,
  ];
  let result = text;
  for (const pattern of patterns) result = result.replace(pattern, "");
  return result;
}

function extractCourse(text) {
  let g = match("《([^》]{1,30})》", text);
  if (g) return g[1].trim();
  g = match("(?:课程名称|课程名|课程)\\s*[:：]\\s*([^\\n，,。;；|｜]{1,30})", text);
  if (g) return g[1].trim().slice(0, 20);
  return "";
}

const DATETIME_RE =
  /(?:\d{4}\s*[-/.年]\s*\d{1,2}\s*[-/.月]\s*\d{1,2}\s*日?|(?:今天|明天|后天|大后天|今晚|明晚|周[一二三四五六日天]|星期[一二三四五六日天])?[\s，,]*\d{1,2}\s*月\s*\d{1,2}\s*日?|(?:今天|明天|后天|大后天|今晚|明晚)[\s，,]*\d{1,2}\s*[:：]\s*\d{1,2}|(?:周[一二三四五六日天]|星期[一二三四五六日天])?[\s，,]*\d{1,2}\s*[:：]\s*\d{2}|\d{1,2}\s*[-/]\s*\d{1,2}(?!\d)|\d{1,2}\s*点(?:半|\d{1,2}\s*分)?)/g;

function isDateOnly(line) {
  if (!parseDate(line)) return false;
  const rest = line
    .replace(DATETIME_RE, "")
    .replace(/[\s:：，,。;；.\-—|｜()（）「」【】]/g, "");
  return rest.length < 2;
}

function isPlatformOnly(line) {
  return ["微助教", "企业微信", "企微", "课程平台", "作业通知", "作业提醒", "通知", "作业", "任务", "考试", "作业列表", "我的作业", "返回", "全部", "待提交", "已提交"].includes(line.trim());
}

function detectSource(text) {
  const lower = text.toLowerCase();
  if (lower.includes("微助教") || lower.includes("weizhujiao") || lower.includes("wezhujiao")) return "微助教";
  if (lower.includes("企业微信") || lower.includes("企微") || lower.includes("wecom") || lower.includes("wxwork") || lower.includes("课程平台") || lower.includes("作业通知")) return "企业微信";
  return "个人";
}

export function parse(raw) {
  const trimmed = normalize(raw).trim();
  if (trimmed.length < 2) return [];
  const lines = trimmed.split("\n").map((l) => l.trim()).filter(Boolean);
  const datedLines = lines.filter((l) => deadline(l));
  const make = (text, fallback) => {
    const d = deadline(text);
    if (!d) return null;
    const detected = detectSource(text);
    const course = extractCourse(text);
    let title = extractTitle(text);
    if (course && title.includes(`《${course}》`)) {
      title = title.split(`《${course}》`).join(course).trim();
    }
    return {
      title,
      course,
      source: detected === "个人" ? fallback : detected,
      deadline: fmt(d),
    };
  };
  if (datedLines.length >= 2 && lines.length >= 2) {
    return datedLines.map((l) => make(l, detectSource(trimmed))).filter(Boolean);
  }
  const one = make(trimmed, detectSource(trimmed));
  return one ? [one] : [];
}

if (isMain && process.argv[2] === "--items") {
  const fs = await import("node:fs");
  const payload = JSON.parse(fs.readFileSync(process.argv[3], "utf-8"));
  let ok = 0;
  let fail = 0;
  for (const item of payload.items || []) {
    const text = String(item.text || "");
    const parsed = parse(text);
    if (!parsed.length) {
      // 平台上没有截止日期的行：补一个占位日期，借解析器拆出标题/课程（与 App 兜底一致）
      const probe = parse(text + "\n截止时间：2099-12-31 23:59");
      const first = probe[0];
      if (first && first.title && first.title !== "未命名作业") {
        ok += 1;
        console.log(`  → [无截止日期] 《${first.title}》 课程=${first.course || "-"}`);
        continue;
      }
      fail += 1;
      console.log("  ✗ 未能识别:", text.replace(/\n/g, " / ").slice(0, 90));
      continue;
    }
    ok += 1;
    for (const one of parsed) {
      console.log(`  → [${one.source}] 《${one.title}》 课程=${one.course || "-"} 截止=${one.deadline}`);
    }
  }
  console.log(`\n提取条目 ${ok + fail} 条，识别成功 ${ok}，失败 ${fail}`);
  process.exit(fail ? 1 : 0);
}

if (isMain) {
setNow(new Date(2026, 11, 10, 18, 20, 0)); // 2026-12-10 18:20 周四

const samples = [
  "【微助教】王老师 在《高等数学》中发布了新作业\n作业标题：第 3 章习题\n截止时间：2026-12-12 23:59\n请及时完成",
  "微助教作业提醒：大学物理实验报告 截止 12月15日 23:59",
  "【作业通知】课程：工程训练\n作业：工程训练报告\n提交截止：2026-12-12 12:00",
  "@所有人 本周作业《线性代数》第三章，周五 23:59 前提交",
  "高数作业 明天 23:59 截止，记得交",
  "【微助教】李老师 于 12月9日 发布作业，请在 12月12日 23:59 前完成",
  "【微助教】今日作业\n1. 英语听力 Unit 5 截止 12月11日 23:59\n2. 数学练习册 P30 截止 12月12日 12:00",
  "作业：课程报告\n提交时间：12/20 18:00",
  "还有 2 天截止：物理实验报告",
  "【企业微信】课程平台 作业提醒\n课程名称：大学英语\n作业截止：今晚 9 点",
  "【企业微信】高等数学 课程群\n王老师：第三章习题请于本周日 20:00 前提交",
  "【微助教】王老师 在《大学物理》中发布了新作业\n作业标题：实验预习报告\n提交截止时间：2026/12/15 18:00",
  "本周作业《概率论》第四章 周一 23:59 前提交",
  "作业：小组展示 PPT\n截止：12-18 20:00",
  "微助教：高等数学作业 还有 3 天截止",
];

let failed = 0;
for (const [index, message] of samples.entries()) {
  const result = parse(message);
  console.log(`\n#${index + 1} ${message.replace(/\n/g, " ⏎ ").slice(0, 60)}`);
  if (result.length === 0) {
    failed += 1;
    console.log("   ✗ 未能识别");
    continue;
  }
  for (const item of result) {
    console.log(`   → [${item.source}] 《${item.title}》 课程=${item.course || "-"} 截止=${item.deadline}`);
  }
}
console.log("\n样例数:", samples.length, failed ? `失败: ${failed}` : "全部识别成功");
process.exitCode = failed ? 1 : 0;
}

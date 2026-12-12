import Foundation

/// 网页提取 / 接口抓取脚本。
///
/// ⚠️ 本文件由 `tools/generate_extractor_swift.py` 从
/// `Resources/extractor.js`、`Resources/netcapture.js` 生成，请改 js 后重新生成，不要手改这里。
///
/// 为什么要嵌进 Swift：js 同时给 PC 采集器和测试脚本用，但 App 侧不能
/// 依赖「.js 是否被拷进 App 包」，所以生成字符串常量，保证一定可用。
enum WebExtractor {
    /// 在页面加载完成后执行：DOM 卡片 → 接口 JSON → 兜底整页文本。
    static let script: String = #"""
/**
 * 通用「作业列表页」提取脚本。
 *
 * 运行环境：WKWebView（App 内）或 Playwright（PC 采集器），二者共用这一份文件。
 * 返回：字符串形式的 JSON —— { title, url, items: [{ text, href }] }
 *
 * 思路（不针对任何单一平台，所以各校页面都能用）：
 *   1. 找出「自身文本里含截止/日期/时间」且不是靠子元素命中的节点，作为候选；
 *   2. 按父节点分组，取候选最多的那一组（列表页里通常就是作业卡片组）；
 *   3. 从候选向上收敛到「一张卡片」的范围，取它的可见文本；
 *   4. 去重后交给 App 的中文解析器识别标题 / 课程 / 截止时间。
 */
(function () {
  "use strict";

  var DATE_RE = /(截止|截至|ddl|deadline|提交截止|提交时间|提交日期|结束时间|开始时间|月\s*\d{1,2}\s*日|\d{4}\s*[-/.年]\s*\d{1,2}\s*[-/.月]\s*\d{1,2}|\d{1,2}\s*[-/]\s*\d{1,2}|\d{1,2}\s*[:：]\s*\d{2}|今天|明天|后天|剩余|还剩|倒计时)/i;
  // 没有截止日期的作业行（例如课程平台「全部作业」列表）：靠关键词 + 状态词识别
  var HOMEWORK_RE = /(作业|实验|报告|习题|练习|测验|任务|论文|训练)/;
  var STATUS_RE = /(未提交|已提交|已完成|待批阅|已批阅|已超时|已公布成绩|补交|已评分)/;
  var ROW_CLASS_RE = /(row|item|list|task|work)/i;

  function normalize(text) {
    return String(text || "")
      .replace(/\u00a0/g, " ")
      .replace(/[ \t]+/g, " ")
      .replace(/\n{2,}/g, "\n")
      .replace(/^\s+|\s+$/g, "");
  }

  function textOf(el) {
    if (!el) return "";
    var text = el.innerText;
    if (text === undefined || text === null) text = el.textContent || "";
    return normalize(text);
  }

  function isVisible(el) {
    if (!el || !el.getBoundingClientRect) return false;
    var rect = el.getBoundingClientRect();
    if (rect.width <= 0 || rect.height <= 0) return false;
    var style = window.getComputedStyle(el);
    if (!style) return true;
    return style.display !== "none" && style.visibility !== "hidden" && style.opacity !== "0";
  }

  /** 从命中日期的节点向上收敛到「一张卡片」，但不越过列表容器。 */
  function cardOf(el) {
    // 表格行 / 列表行本身就是一条记录，不要再往上爬到整张表
    var className = typeof el.className === "string" ? el.className : "";
    if (el.tagName === "TR" || el.tagName === "LI" || el.getAttribute("role") === "row" || ROW_CLASS_RE.test(className)) {
      return el;
    }

    var node = el;
    var guard = 0;
    while (node && node.parentElement && guard < 4) {
      var parent = node.parentElement;
      if (!parent || parent.tagName === "BODY" || parent.tagName === "HTML") break;

      // 父节点本身就是列表（有 2 个以上直接子节点各自带日期）→ 不要再往上爬
      var datedChildren = 0;
      for (var i = 0; i < parent.children.length; i += 1) {
        if (DATE_RE.test(textOf(parent.children[i]))) datedChildren += 1;
        if (datedChildren >= 2) break;
      }
      if (datedChildren >= 2) break;

      var parentText = textOf(parent);
      if (parentText.length > 200) break;
      if (parent.children && parent.children.length > 6) break;
      node = parent;
      guard += 1;
    }
    return node;
  }

  /** 卡片文本：直接子元素各占一行，解析器更好区分「标题 / 截止 / 状态」。 */
  function cardText(el) {
    if (!el) return "";
    var kids = el.children;
    if (kids && kids.length >= 2 && kids.length <= 8) {
      var parts = [];
      for (var i = 0; i < kids.length; i += 1) {
        var text = textOf(kids[i]);
        if (text) parts.push(text);
      }
      if (parts.length >= 2) return normalize(parts.join("\n"));
    }
    return textOf(el);
  }

  function signatureOf(el) {
    var cls = "";
    if (el && typeof el.className === "string") {
      cls = el.className.split(/\s+/).slice(0, 2).join(".");
    }
    return [el ? el.tagName : "?", cls, el ? el.childElementCount : 0].join("|");
  }

  function collectCandidates() {
    var candidates = [];
    if (!document.body) return candidates;
    var nodes = document.body.querySelectorAll("li, tr, article, section, div, a, dd, dt, td, p, span");
    for (var i = 0; i < nodes.length; i += 1) {
      var el = nodes[i];
      if (!isVisible(el)) continue;
      var text = textOf(el);
      if (text.length < 4 || text.length > 260) continue;

      var hasDate = DATE_RE.test(text);
      if (!hasDate) {
        // 没有截止日期也收：必须是「作业行」——有作业关键词 + 状态词，且是行级元素，
        // 并且不能是包住多行的容器。
        var className = typeof el.className === "string" ? el.className : "";
        var rowLike = el.tagName === "TR" || el.tagName === "LI"
          || el.getAttribute("role") === "row" || ROW_CLASS_RE.test(className);
        if (!rowLike) continue;
        if (!HOMEWORK_RE.test(text) || !STATUS_RE.test(text)) continue;
        if (text.length > 160) continue;

        var containerHit = false;
        for (var k = 0; k < el.children.length; k += 1) {
          var childText = textOf(el.children[k]);
          if (childText.length > 40 && HOMEWORK_RE.test(childText)) {
            containerHit = true;
            break;
          }
        }
        if (containerHit) continue;
      }

      // 只要「叶子级」候选：子元素里再没有日期命中，否则交给子元素
      var descendantHit = false;
      if (hasDate) {
        for (var j = 0; j < el.children.length; j += 1) {
          if (DATE_RE.test(textOf(el.children[j]))) {
            descendantHit = true;
            break;
          }
        }
      }
      if (descendantHit) continue;
      candidates.push(el);
    }
    return candidates;
  }

  /** 取候选最多的那类父节点（同一张列表里卡片结构通常一致）。 */
  function bestGroup(candidates) {
    var keys = [];
    var counts = [];
    for (var i = 0; i < candidates.length; i += 1) {
      var parent = candidates[i].parentElement;
      if (!parent) continue;
      var key = signatureOf(parent);
      var index = keys.indexOf(key);
      if (index === -1) {
        keys.push(key);
        counts.push(0);
        index = keys.length - 1;
      }
      counts[index] += 1;
    }
    if (!keys.length) return null;
    var bestIndex = 0;
    for (var k = 1; k < counts.length; k += 1) {
      if (counts[k] > counts[bestIndex]) bestIndex = k;
    }
    var bestKey = keys[bestIndex];
    return candidates.filter(function (el) {
      return signatureOf(el.parentElement) === bestKey;
    });
  }

  /** 取所有「≥2 条」的卡片组（列表可能被拆成多个容器），没有就取最大的一组。 */
  function groupedCandidates(candidates) {
    var groups = [];
    var map = {};
    for (var i = 0; i < candidates.length; i += 1) {
      var parent = candidates[i].parentElement;
      if (!parent) continue;
      var key = signatureOf(parent);
      if (!map[key]) {
        map[key] = { count: 0, items: [] };
        groups.push(map[key]);
      }
      map[key].count += 1;
      map[key].items.push(candidates[i]);
    }
    var merged = [];
    for (var j = 0; j < groups.length; j += 1) {
      if (groups[j].count >= 2) merged = merged.concat(groups[j].items);
    }
    if (merged.length) return merged;
    var bestIndex = 0;
    for (var k = 1; k < groups.length; k += 1) {
      if (groups[k].count > groups[bestIndex].count) bestIndex = k;
    }
    return groups.length ? groups[bestIndex].items : candidates;
  }

  function statusOf(text) {
    if (/(已完成|已批阅|已公布成绩|待批阅|已提交)/.test(text)) return "submitted";
    if (/已超时/.test(text)) return "overdue";
    if (/未提交|待提交/.test(text)) return "pending";
    return "unknown";
  }

  function buildItems() {
    var candidates = collectCandidates();
    if (!candidates.length) return [];
    var grouped = groupedCandidates(candidates) || candidates;
    var items = [];
    var seen = {};

    grouped.slice(0, 80).forEach(function (el) {
      var card = cardOf(el);
      var text = cardText(card);
      if (!text || text.length < 4) return;

      var link = null;
      if (card.querySelector) link = card.querySelector("a[href]");
      if (!link && card.tagName === "A") link = card;
      var href = link ? link.getAttribute("href") || "" : "";
      if (href && href.indexOf("http") !== 0) {
        try {
          href = new URL(href, location.href).href;
        } catch (error) {
          href = "";
        }
      }

      var key = text.slice(0, 80);
      if (seen[key]) return;
      seen[key] = true;
      items.push({ text: text, href: href, status: statusOf(text) });
    });
    return items;
  }

  // ---- 从网络 JSON 里找作业（SPA 平台的主要来源）----

  var NET_TITLE_KEYS = ["homeworkName", "workName", "workTitle", "taskName", "taskTitle", "assignmentName", "assignmentTitle", "paperName", "examName", "activityName", "subject", "title", "name"];
  var NET_COURSE_KEYS = ["courseName", "courseTitle", "className", "teamName", "course", "class"];
  var NET_TIME_KEYS = ["endTime", "end_time", "endDate", "end_date", "deadline", "deadlineTime", "dueTime", "dueDate", "due_time", "finishTime", "finish_time", "closeTime", "close_time", "expireTime", "expire_time", "expiredTime", "limitTime", "submitEndTime", "stopTime", "workEndTime", "endTimestamp", "expireAt", "closedAt"];

  function pad2(value) {
    return (value < 10 ? "0" : "") + value;
  }

  function pickStringValue(node, keys) {
    for (var i = 0; i < keys.length; i += 1) {
      var value = node[keys[i]];
      if (typeof value === "string") {
        var trimmed = value.trim();
        if (trimmed.length >= 2 && trimmed.length <= 100) return trimmed;
      }
    }
    return "";
  }

  function normalizeTimeValue(value) {
    if (value === null || value === undefined) return "";
    if (typeof value === "number" && isFinite(value)) {
      var stamp = value < 100000000000 ? value * 1000 : value;
      var date = new Date(stamp);
      if (isNaN(date.getTime())) return "";
      return date.getFullYear() + "-" + pad2(date.getMonth() + 1) + "-" + pad2(date.getDate()) + " " + pad2(date.getHours()) + ":" + pad2(date.getMinutes());
    }
    if (typeof value === "object") {
      return normalizeTimeValue(value.time || value.value || value.date || value.timestamp || value.seconds);
    }
    var text = String(value).trim();
    if (!text) return "";
    if (/^\d{10,13}$/.test(text)) return normalizeTimeValue(Number(text));
    var iso = /^(\d{4})-(\d{1,2})-(\d{1,2})[T\s](\d{1,2}):(\d{2})/.exec(text);
    if (iso) return iso[1] + "-" + pad2(Number(iso[2])) + "-" + pad2(Number(iso[3])) + " " + pad2(Number(iso[4])) + ":" + iso[5];
    if (/^\d{4}[-/年]\d{1,2}[-/月]\d{1,2}/.test(text)) return text;
    if (/\d{1,2}\s*月\s*\d{1,2}\s*日?/.test(text)) return text;
    return "";
  }

  function pickTimeValue(node, keys) {
    for (var i = 0; i < keys.length; i += 1) {
      if (!Object.prototype.hasOwnProperty.call(node, keys[i])) continue;
      var normalized = normalizeTimeValue(node[keys[i]]);
      if (normalized) return normalized;
    }
    return "";
  }

  function walkJson(node, depth, out, inheritedCourse) {
    if (!node || depth > 7 || out.length > 80) return;
    if (Array.isArray(node)) {
      for (var i = 0; i < node.length; i += 1) walkJson(node[i], depth + 1, out, inheritedCourse);
      return;
    }
    if (typeof node !== "object") return;

    var ownCourse = pickStringValue(node, NET_COURSE_KEYS);
    var course = ownCourse || inheritedCourse || "";
    var title = pickStringValue(node, NET_TITLE_KEYS);
    if (title) {
      var deadline = pickTimeValue(node, NET_TIME_KEYS);
      if (deadline) {
        out.push({
          title: title,
          course: course,
          deadline: deadline,
          href: typeof node.url === "string" ? node.url : ""
        });
      }
    }

    for (var key in node) {
      if (!Object.prototype.hasOwnProperty.call(node, key)) continue;
      if (key === "answer" || key === "answers" || key === "content" || key === "attachments") continue;
      walkJson(node[key], depth + 1, out, course);
    }
  }

  /** 主页面 + 同源 iframe 里记录到的接口数据。 */
  function allNetEntries() {
    var lists = [];
    function push(list) {
      if (list && list.length) lists.push(list);
    }
    push(window.__hwNet);
    try {
      for (var i = 0; i < window.frames.length; i += 1) {
        try {
          push(window.frames[i].__hwNet);
        } catch (error) {
          /* 跨域 iframe 拿不到 */
        }
      }
    } catch (error) {
      /* ignore */
    }
    var merged = [];
    for (var j = 0; j < lists.length; j += 1) {
      for (var k = 0; k < lists[j].length; k += 1) merged.push(lists[j][k]);
    }
    return merged;
  }

  function jsonItemsFromNet() {
    var net = allNetEntries();
    var items = [];
    var seen = {};
    for (var i = 0; i < net.length; i += 1) {
      var root = net[i].json;
      if (!root) continue;
      var found = [];
      walkJson(root, 0, found);
      for (var j = 0; j < found.length; j += 1) {
        var key = found[j].title + "|" + found[j].deadline;
        if (seen[key]) continue;
        seen[key] = true;
        items.push({
          text: found[j].title + "\n课程：" + (found[j].course || "未分类") + "\n截止时间：" + found[j].deadline,
          href: found[j].href,
          source: "json",
          status: "unknown"
        });
        if (items.length >= 80) return items;
      }
    }
    return items;
  }

  function fallbackItems() {
    var text = textOf(document.body);
    try {
      for (var i = 0; i < window.frames.length; i += 1) {
        try {
          var frameText = textOf(window.frames[i].document.body);
          if (frameText && frameText.length > 20) text += "\n" + frameText;
        } catch (error) {
          /* 跨域 iframe */
        }
      }
    } catch (error) {
      /* ignore */
    }
    if (!text) return [];
    // 「加载中…」这类占位文本不算内容，避免把空页面当成一条作业
    var meaningful = text.replace(/加载中|加载失败|loading|请稍候/gi, "").replace(/\s+/g, "");
    if (meaningful.length < 120) return [];
    return [{ text: text.slice(0, 1500), href: location.href }];
  }

  function debugPayload(domItems, jsonItems, chosen) {
    var bodyText = textOf(document.body);
    var net = allNetEntries();
    return {
      readyState: document.readyState,
      textLength: bodyText.length,
      textSnippet: bodyText.slice(0, 300),
      domCount: domItems.length,
      jsonCount: jsonItems.length,
      chosen: chosen,
      netCount: net.length,
      netUrls: net.slice(0, 8).map(function (entry) {
        return String(entry.url || "").slice(0, 160);
      })
    };
  }

  try {
    var domItems = buildItems();
    var jsonItems = jsonItemsFromNet();
    // DOM 抓到就用 DOM；DOM 没抓到、或 JSON 明显更全时用 JSON。
    var items = domItems;
    var chosen = "dom";
    if (!domItems.length || jsonItems.length >= domItems.length + 3) {
      if (jsonItems.length) {
        items = jsonItems;
        chosen = "json";
      }
    }
    if (!items.length) items = fallbackItems();
    return JSON.stringify({
      title: document.title || "",
      url: location.href,
      items: items,
      debug: debugPayload(domItems, jsonItems, chosen)
    });
  } catch (error) {
    return JSON.stringify({
      title: document.title || "",
      url: location.href,
      items: [],
      debug: { readyState: document.readyState, error: String(error) }
    });
  }
})();
"""#

    /// 在页面脚本执行之前注入：记录 XHR / fetch 返回的作业相关 JSON。
    static let netCapture: String = #"""
/**
 * 网络请求记录器：在页面脚本执行之前注入（WKUserScript .atDocumentStart）。
 *
 * 目的：微助教、课程平台这类 SPA 的作业数据其实都来自 XHR/fetch 返回的 JSON。
 * 直接抓 DOM 容易受懒加载、虚拟列表、iframe 影响；把 JSON 记下来再提取更稳。
 *
 * 只记录「URL 或内容里含作业相关关键词」的 JSON，最多 60 条，避免吃内存/隐私面过大。
 */
(function () {
  "use strict";
  if (window.__hwNetInstalled) return;
  window.__hwNetInstalled = true;

  var KEYWORD = /(work|homework|task|assignment|course|exam|paper|deadline|作业|课程|考试|任务)/i;
  var MAX_ITEMS = 60;
  var MAX_TEXT = 400000;

  window.__hwNet = [];

  function record(url, text, contentType) {
    try {
      if (!text || text.length < 20 || text.length > MAX_TEXT) return;
      var looksJson = /json/i.test(contentType || "") || /^\s*[\[{]/.test(text);
      if (!looksJson) return;
      var head = text.slice(0, 2000);
      if (!KEYWORD.test(String(url || "")) && !KEYWORD.test(head)) return;
      var json = JSON.parse(text);
      window.__hwNet.push({ url: String(url || "").slice(0, 300), json: json });
      if (window.__hwNet.length > MAX_ITEMS) window.__hwNet.shift();
    } catch (error) {
      /* 忽略非 JSON / 解析失败 */
    }
  }

  // fetch
  var originalFetch = window.fetch;
  if (typeof originalFetch === "function") {
    window.fetch = function (input, init) {
      var url = "";
      try {
        url = typeof input === "string" ? input : (input && input.url) || "";
      } catch (error) {
        url = "";
      }
      var promise = originalFetch.apply(this, arguments);
      try {
        promise.then(function (response) {
          try {
            var type = response.headers ? response.headers.get("content-type") : "";
            response
              .clone()
              .text()
              .then(function (text) {
                record(url || (response.url || ""), text, type);
              })
              .catch(function () {});
          } catch (error) {
            /* 某些响应不能 clone */
          }
          return response;
        });
      } catch (error) {
        /* ignore */
      }
      return promise;
    };
  }

  // XMLHttpRequest
  var proto = window.XMLHttpRequest && window.XMLHttpRequest.prototype;
  if (proto && proto.open && proto.send) {
    var originalOpen = proto.open;
    var originalSend = proto.send;
    proto.open = function (method, url) {
      try {
        this.__hwUrl = url;
      } catch (error) {
        /* ignore */
      }
      return originalOpen.apply(this, arguments);
    };
    proto.send = function () {
      var xhr = this;
      try {
        xhr.addEventListener("load", function () {
          try {
            if (typeof xhr.responseText === "string") {
              record(xhr.__hwUrl || xhr.responseURL, xhr.responseText, xhr.getResponseHeader("content-type"));
            }
          } catch (error) {
            /* 二进制响应 */
          }
        });
      } catch (error) {
        /* ignore */
      }
      return originalSend.apply(this, arguments);
    };
  }
})();
"""#
}

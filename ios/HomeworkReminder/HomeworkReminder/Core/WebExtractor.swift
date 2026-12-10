import Foundation

/// 网页提取脚本。
///
/// ⚠️ 本文件由 `tools/generate_extractor_swift.py` 从
/// `Resources/extractor.js` 生成，请改 js 后重新生成，不要手改这里。
///
/// 为什么要嵌进 Swift：`extractor.js` 同时给 PC 采集器用，但 App 侧不能
/// 依赖「.js 是否被拷进 App 包」，所以生成一份字符串常量，保证一定可用。
enum WebExtractor {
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
      if (!DATE_RE.test(text)) continue;

      // 只要「叶子级」候选：子元素里再没有日期命中，否则交给子元素
      var descendantHit = false;
      for (var j = 0; j < el.children.length; j += 1) {
        if (DATE_RE.test(textOf(el.children[j]))) {
          descendantHit = true;
          break;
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

  function buildItems() {
    var candidates = collectCandidates();
    if (!candidates.length) return [];
    var grouped = bestGroup(candidates) || candidates;
    var items = [];
    var seen = {};

    grouped.slice(0, 60).forEach(function (el) {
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
      items.push({ text: text, href: href });
    });
    return items;
  }

  function fallbackItems() {
    var text = textOf(document.body);
    if (!text) return [];
    return [{ text: text.slice(0, 1500), href: location.href }];
  }

  try {
    var found = buildItems();
    if (!found.length) found = fallbackItems();
    return JSON.stringify({
      title: document.title || "",
      url: location.href,
      items: found
    });
  } catch (error) {
    return JSON.stringify({
      title: document.title || "",
      url: location.href,
      items: [],
      error: String(error)
    });
  }
})();
"""#
}

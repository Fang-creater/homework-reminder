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

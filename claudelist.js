// 聊天页右下角的快捷菜单。可以直接修改，保存后刷新聊天页生效；
// 没有变化时，在部署目录执行 docker compose restart claude-share。
//
// - 增减按钮：改下面的 MENU_ITEMS；
// - 改颜色、大小、位置：改 createRadialMenu 里的样式；
// - 加公告等其他内容：写在最后的 boot 里。
//
// 这个文件会在每个用户的聊天页里运行，内容任何人都能看到，不要写密码、API Key。
// 改坏了想恢复：git checkout claudelist.js
//
// 「返回首页」读取 ?shareUrl=、跨站 referrer，或之前记下的地址。
(function () {
  if (window.__gatewayListBooted) return;
  window.__gatewayListBooted = true;
  var core = window.ClaudeGatewayCore;
  if (!core) return;

  var HOME_URL_KEY = "gateway_home_url";
  var THEME_KEY = "claude-gateway-theme";
  var POSITION_KEY = "radial-menu-position";

  function isSafeUrl(value) {
    return typeof value === "string" && /^https?:\/\//i.test(value);
  }

  (function captureHomeOnLoad() {
    try {
      var param = new URLSearchParams(window.location.search).get("shareUrl");
      if (isSafeUrl(param)) {
        localStorage.setItem(HOME_URL_KEY, param);
        return;
      }
    } catch (_) {}
    try {
      var cached = localStorage.getItem(HOME_URL_KEY);
      if (cached && isSafeUrl(cached)) return;
      if (!document.referrer) return;
      var referrer = new URL(document.referrer);
      if (referrer.origin === window.location.origin) return;
      if (referrer.protocol !== "http:" && referrer.protocol !== "https:") return;
      localStorage.setItem(HOME_URL_KEY, referrer.origin);
    } catch (_) {}
  })();

  function toast(text) {
    var el = document.createElement("div");
    el.textContent = text;
    el.style.cssText = "position:fixed;left:50%;bottom:28px;transform:translateX(-50%);background:rgba(17,17,17,.92);color:#fff;padding:10px 14px;border-radius:8px;z-index:2147483647;font:13px/1.4 system-ui,sans-serif";
    (document.body || document.documentElement).appendChild(el);
    setTimeout(function () { if (el.parentNode) el.parentNode.removeChild(el); }, 2200);
  }

  function homeUrl() {
    try {
      var value = localStorage.getItem(HOME_URL_KEY);
      if (isSafeUrl(value)) return value;
    } catch (_) {}
    return "";
  }

  function backToHome() {
    var url = homeUrl();
    if (!url) {
      toast("未识别到首页地址，请从用户中心重新进入");
      return;
    }
    window.location.href = url;
  }

  function toggleTheme() {
    var root = document.documentElement;
    var current = "";
    try { current = localStorage.getItem(THEME_KEY) || ""; } catch (_) {}
    var next = "dark";
    if (current === "dark" || (!current && root.classList.contains("dark"))) next = "light";
    root.classList.toggle("dark", next === "dark");
    root.style.colorScheme = next;
    try { localStorage.setItem(THEME_KEY, next); } catch (_) {}
    toast(next === "light" ? "已切换到浅色" : "已切换到深色");
  }

  // 每个按钮一行：label 是名称，icon 是 SVG 图标。点击后做什么，二选一：
  //   action：执行一个函数；
  //   href：打开链接，加上 newTab: true 会在新标签页打开。
  // 不想要的按钮删掉那一行即可，总数建议不超过 10 个。加按钮的例子：
  //   { label: "购买套餐", href: "https://www.example.com/buy", newTab: true, icon: LINK_ICON },
  //   { label: "联系客服", action: function () { alert("客服微信：xxxx"); }, icon: LINK_ICON },
  var LINK_ICON = '<svg viewBox="0 0 24 24"><path d="M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71"/><path d="M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71"/></svg>';
  var MENU_ITEMS = [
    { label: "一键换车", action: core.oneClickSwitch, icon: '<svg viewBox="0 0 24 24"><path d="M17 1l4 4-4 4"/><path d="M3 11V9a4 4 0 0 1 4-4h14"/><path d="M7 23l-4-4 4-4"/><path d="M21 13v2a4 4 0 0 1-4 4H3"/></svg>' },
    { label: "API 续聊", action: core.takeoverToAPICar, icon: '<svg viewBox="0 0 24 24"><polygon points="13 2 3 14 12 14 11 22 21 10 12 10 13 2"/></svg>' },
    { label: "返回选车", action: core.backToSelect, icon: '<svg viewBox="0 0 24 24"><path d="M19 12H5"/><path d="M12 19l-7-7 7-7"/></svg>' },
    { label: "返回首页", action: backToHome, icon: '<svg viewBox="0 0 24 24"><path d="M3 9l9-7 9 7v11a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/><polyline points="9 22 9 12 15 12 15 22"/></svg>' },
    { label: "导出对话", action: core.exportMarkdown, icon: '<svg viewBox="0 0 24 24"><path d="M21 15v4a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2v-4"/><polyline points="7 10 12 15 17 10"/><line x1="12" y1="15" x2="12" y2="3"/></svg>' },
    { label: "切换主题", action: toggleTheme, icon: '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="5"/><line x1="12" y1="1" x2="12" y2="3"/><line x1="12" y1="21" x2="12" y2="23"/><line x1="4.22" y1="4.22" x2="5.64" y2="5.64"/><line x1="18.36" y1="18.36" x2="19.78" y2="19.78"/><line x1="1" y1="12" x2="3" y2="12"/><line x1="21" y1="12" x2="23" y2="12"/><line x1="4.22" y1="19.78" x2="5.64" y2="18.36"/><line x1="18.36" y1="5.64" x2="19.78" y2="4.22"/></svg>' },
    { label: "删除对话", action: core.deleteConversation, icon: '<svg viewBox="0 0 24 24"><polyline points="3 6 5 6 21 6"/><path d="M19 6l-1 14a2 2 0 0 1-2 2H8a2 2 0 0 1-2-2L5 6"/><path d="M10 11v6"/><path d="M14 11v6"/><path d="M9 6V4a2 2 0 0 1 2-2h2a2 2 0 0 1 2 2v2"/></svg>' }
  ];

  function createRadialMenu() {
    if (document.querySelector(".radial-menu-container")) return;
    var style = document.createElement("style");
    style.id = "radial-menu-styles";
    style.textContent = [
      ".radial-menu-container{position:fixed;right:20px;bottom:100px;z-index:2147483000;user-select:none}",
      ".radial-menu-trigger{width:50px;height:50px;border-radius:50%;border:0;cursor:pointer;display:flex;align-items:center;justify-content:center;position:relative;z-index:10;background:linear-gradient(135deg,#667eea 0%,#764ba2 100%);box-shadow:0 4px 15px rgba(102,126,234,.4);transition:transform .3s ease,box-shadow .3s ease}",
      ".radial-menu-trigger:hover{transform:scale(1.1)}",
      ".radial-menu-trigger.open{transform:rotate(45deg)}",
      ".radial-menu-trigger svg{width:24px;height:24px;stroke:#fff;stroke-width:2;fill:none}",
      ".radial-menu-items{position:absolute;top:50%;left:50%;transform:translate(-50%,-50%);pointer-events:none;z-index:2147483001}",
      ".radial-menu-items.open{pointer-events:auto}",
      ".radial-menu-item{position:absolute;width:40px;height:40px;border-radius:50%;background:#393939;border:2px solid transparent;cursor:pointer;display:flex;align-items:center;justify-content:center;box-shadow:0 2px 10px rgba(0,0,0,.3);opacity:0;transform:translate(-50%,-50%) scale(0);transition:transform .3s cubic-bezier(.68,-.55,.265,1.55),opacity .3s}",
      ".radial-menu-items.open .radial-menu-item{opacity:1;transform:translate(-50%,-50%) scale(1)}",
      ".radial-menu-item svg{width:18px;height:18px;stroke:#c9c6be;stroke-width:2;fill:none;stroke-linecap:round;stroke-linejoin:round}",
      ".radial-menu-item:hover{background:#4a4a4a}",
      ".radial-menu-tooltip,.radial-menu-trigger-tooltip{position:absolute;right:calc(100% + 10px);top:50%;transform:translateY(-50%);background:rgba(0,0,0,.9);color:#fff;padding:6px 12px;border-radius:4px;font:12px/1.3 system-ui,sans-serif;white-space:nowrap;pointer-events:none;opacity:0;transition:opacity .12s}",
      ".radial-menu-item:hover .radial-menu-tooltip,.radial-menu-trigger:hover .radial-menu-trigger-tooltip{opacity:1}",
      ".radial-menu-trigger.open .radial-menu-trigger-tooltip{opacity:0}",
      ".radial-menu-backdrop{position:fixed;inset:0;z-index:2147482999;display:none}",
      ".radial-menu-backdrop.open{display:block}"
    ].join("");
    document.head.appendChild(style);

    var container = document.createElement("div");
    container.className = "radial-menu-container";
    var backdrop = document.createElement("div");
    backdrop.className = "radial-menu-backdrop";
    var items = document.createElement("div");
    items.className = "radial-menu-items";
    var trigger = document.createElement("button");
    trigger.type = "button";
    trigger.className = "radial-menu-trigger";
    trigger.innerHTML = '<svg viewBox="0 0 24 24"><circle cx="12" cy="12" r="3"/><path d="M19.4 15a1.65 1.65 0 0 0 .33 1.82l.06.06a2 2 0 0 1 0 2.83 2 2 0 0 1-2.83 0l-.06-.06a1.65 1.65 0 0 0-1.82-.33 1.65 1.65 0 0 0-1 1.51V21a2 2 0 0 1-2 2 2 2 0 0 1-2-2v-.09A1.65 1.65 0 0 0 9 19.4a1.65 1.65 0 0 0-1.82.33l-.06.06a2 2 0 0 1-2.83 0 2 2 0 0 1 0-2.83l.06-.06a1.65 1.65 0 0 0 .33-1.82 1.65 1.65 0 0 0-1.51-1H3a2 2 0 0 1-2-2 2 2 0 0 1 2-2h.09A1.65 1.65 0 0 0 4.6 9a1.65 1.65 0 0 0-.33-1.82l-.06-.06a2 2 0 0 1 0-2.83 2 2 0 0 1 2.83 0l.06.06a1.65 1.65 0 0 0 1.82.33H9a1.65 1.65 0 0 0 1-1.51V3a2 2 0 0 1 2-2 2 2 0 0 1 2 2v.09a1.65 1.65 0 0 0 1 1.51 1.65 1.65 0 0 0 1.82-.33l.06-.06a2 2 0 0 1 2.83 0 2 2 0 0 1 0 2.83l-.06.06a1.65 1.65 0 0 0-.33 1.82V9a1.65 1.65 0 0 0 1.51 1H21a2 2 0 0 1 2 2 2 2 0 0 1-2 2h-.09a1.65 1.65 0 0 0-1.51 1z"/></svg>';
    var triggerTip = document.createElement("span");
    triggerTip.className = "radial-menu-trigger-tooltip";
    triggerTip.textContent = "快捷菜单";
    trigger.appendChild(triggerTip);

    var open = false;
    var suppressClick = false;
    function toggleMenu() {
      open = !open;
      trigger.classList.toggle("open", open);
      items.classList.toggle("open", open);
      backdrop.classList.toggle("open", open);
    }
    trigger.addEventListener("click", function (event) {
      event.stopPropagation();
      if (suppressClick) {
        suppressClick = false;
        return;
      }
      toggleMenu();
    });
    backdrop.addEventListener("click", function () { if (open) toggleMenu(); });

    var startAngle = -90;
    var totalAngle = 180;
    // 按钮多时加大半径并整体上移，避免按钮重叠或超出屏幕
    var radius = Math.max(96, (MENU_ITEMS.length - 1) * 42 / (totalAngle * Math.PI / 180));
    container.style.bottom = Math.max(100, Math.ceil(radius) + 4) + "px";
    MENU_ITEMS.forEach(function (item, index) {
      var button = document.createElement("button");
      button.type = "button";
      button.className = "radial-menu-item";
      button.innerHTML = item.icon || LINK_ICON;
      var step = MENU_ITEMS.length > 1 ? totalAngle / (MENU_ITEMS.length - 1) : 0;
      var angle = (startAngle - index * step) * Math.PI / 180;
      button.style.left = Math.cos(angle) * radius + "px";
      button.style.top = Math.sin(angle) * radius + "px";
      button.style.transitionDelay = index * 0.03 + "s";
      var tip = document.createElement("span");
      tip.className = "radial-menu-tooltip";
      tip.textContent = item.label;
      button.appendChild(tip);
      button.addEventListener("click", function (event) {
        event.preventDefault();
        event.stopPropagation();
        if (open) toggleMenu();
        if (typeof item.action === "function") item.action();
        else if (item.href && item.newTab) window.open(item.href, "_blank", "noopener");
        else if (item.href) window.location.assign(item.href);
      });
      items.appendChild(button);
    });

    container.appendChild(backdrop);
    container.appendChild(items);
    container.appendChild(trigger);
    enableDrag(container, trigger, function () { suppressClick = true; });
    (document.body || document.documentElement).appendChild(container);
  }

  function enableDrag(container, handle, onDragged) {
    var dragging = false;
    var moved = false;
    var startX = 0;
    var startY = 0;
    var startRight = 0;
    var startBottom = 0;
    function point(event) { return event.touches ? event.touches[0] : event; }
    function onStart(event) {
      if (event.target !== handle && !handle.contains(event.target)) return;
      dragging = true;
      moved = false;
      var p = point(event);
      startX = p.clientX;
      startY = p.clientY;
      var rect = container.getBoundingClientRect();
      startRight = window.innerWidth - rect.right;
      startBottom = window.innerHeight - rect.bottom;
    }
    function onMove(event) {
      if (!dragging) return;
      var p = point(event);
      var dx = startX - p.clientX;
      var dy = startY - p.clientY;
      if (Math.abs(dx) > 5 || Math.abs(dy) > 5) moved = true;
      if (!moved) return;
      container.style.right = Math.max(10, Math.min(startRight + dx, window.innerWidth - 60)) + "px";
      container.style.bottom = Math.max(10, Math.min(startBottom + dy, window.innerHeight - 60)) + "px";
    }
    function onEnd() {
      if (!dragging) return;
      dragging = false;
      if (moved && typeof onDragged === "function") onDragged();
      if (!moved) return;
      try {
        localStorage.setItem(POSITION_KEY, JSON.stringify({
          right: parseInt(container.style.right, 10),
          bottom: parseInt(container.style.bottom, 10)
        }));
      } catch (_) {}
    }
    handle.addEventListener("mousedown", onStart);
    document.addEventListener("mousemove", onMove);
    document.addEventListener("mouseup", onEnd);
    handle.addEventListener("touchstart", onStart, { passive: true });
    document.addEventListener("touchmove", onMove, { passive: false });
    document.addEventListener("touchend", onEnd);
    try {
      var saved = JSON.parse(localStorage.getItem(POSITION_KEY) || "null");
      if (saved && typeof saved.right === "number" && typeof saved.bottom === "number") {
        container.style.right = saved.right + "px";
        container.style.bottom = saved.bottom + "px";
      }
    } catch (_) {}
  }

  function boot() {
    try {
      var savedTheme = localStorage.getItem(THEME_KEY);
      if (savedTheme === "light" || savedTheme === "dark") {
        document.documentElement.classList.toggle("dark", savedTheme === "dark");
        document.documentElement.style.colorScheme = savedTheme;
      }
    } catch (_) {}
    createRadialMenu();
    try {
      var observer = new MutationObserver(function () {
        if (!document.querySelector(".radial-menu-container")) createRadialMenu();
      });
      observer.observe(document.documentElement, { childList: true, subtree: true });
    } catch (_) {}
  }
  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", boot);
  else boot();
})();

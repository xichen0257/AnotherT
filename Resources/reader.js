"use strict";
(() => {
  const $ = id => document.getElementById(id);
  const article = $("article");
  const viewport = $("viewport");
  let id = "", root = "", currentPath = "", tab = "outline";
  let matches = [], selected = -1, failedFolder = false;
  const branches = new Map();
  const post = (action, fields = {}) => window.webkit.messageHandlers.reader.postMessage({
    action, id, root, scroll: viewport.scrollTop, ...fields
  });
  const make = (tag, text, cls) => {
    const el = document.createElement(tag);
    if (text !== undefined) el.textContent = text;
    if (cls) el.className = cls;
    return el;
  };
  function icon(name) {
    const svg = document.createElementNS("http://www.w3.org/2000/svg", "svg");
    const use = document.createElementNS(svg.namespaceURI, "use");
    use.setAttribute("href", "#i-" + name);
    svg.append(use);
    return svg;
  }
  const markdown = window.markdownit({html: false, linkify: false, highlight(code, language) {
    if (language && hljs.getLanguage(language)) return hljs.highlight(code, {language, ignoreIllegals: true}).value;
    return "";
  }});
  const escape = markdown.utils.escapeHtml;
  markdown.renderer.rules.image = (tokens, i, options, env, renderer) => {
    const token = tokens[i], src = token.attrGet("src") || "";
    const alt = renderer.renderInlineAsText(token.children || [], options, env);
    if (/^(?:[a-z][\w+.-]*:|\/\/)/i.test(src)) return '<span class="missing">' + escape(alt || "外部图片") + '</span>';
    const url = "reader://image/" + id + "?src=" + encodeURIComponent(src);
    return '<img src="' + escape(url) + '" alt="' + escape(alt) + '">';
  };
  for (const type of ["th_open", "td_open"]) markdown.renderer.rules[type] = (tokens, i, options, env, renderer) => {
    const token = tokens[i], alignment = token.attrGet("style")?.match(/^text-align:(left|center|right)$/);
    if (alignment) token.attrs = [["class", "align-" + alignment[1]]];
    return renderer.renderToken(tokens, i, options);
  };
  function setTab(value) {
    tab = value;
    $("files").hidden = tab !== "files";
    $("outline").hidden = tab !== "outline";
    $("filesTab").setAttribute("aria-pressed", tab === "files");
    $("outlineTab").setAttribute("aria-pressed", tab === "outline");
  }
  function side(show) {
    $("sidebar").hidden = !show;
    $("side").setAttribute("aria-expanded", show);
  }
  function treeRows(container, entries) {
    container.replaceChildren();
    if (!entries.length) container.append(make("p", "此目录没有可浏览的文档。", "hint"));
    for (const entry of entries) {
      const row = make("button", undefined, "row");
      row.append(icon(entry.folder ? "folder" : "file"), make("span", entry.name));
      row.title = entry.path;
      container.append(row);
      if (!entry.folder) {
        row.dataset.path = entry.path;
        row.setAttribute("aria-current", currentPath === entry.path);
        row.onclick = () => post("select", {path: entry.path});
        continue;
      }
      const children = make("div", undefined, "branch");
      children.hidden = true;
      container.append(children);
      branches.set(entry.path, children);
      row.setAttribute("aria-expanded", false);
      row.onclick = () => {
        children.hidden = !children.hidden;
        row.setAttribute("aria-expanded", !children.hidden);
        if (!children.hidden && !children.hasChildNodes()) post("entries", {path: entry.path});
      };
    }
  }
  function jump(anchor) {
    const heading = Array.from(article.querySelectorAll("[id]")).find(el => el.id === anchor || el.id === anchor.toLowerCase());
    if (heading) heading.scrollIntoView({block: "start"});
  }
  function decorate() {
    const used = new Set();
    $("headings").replaceChildren();
    article.querySelectorAll("h1,h2,h3,h4,h5,h6").forEach(h => {
      const title = h.textContent;
      const base = title.toLowerCase().trim().replace(/[^\p{L}\p{N}\p{M}\s_-]/gu, "").replace(/\s+/g, "-") || "section";
      let slug = base, suffix = 0;
      while (used.has(slug)) slug = base + "-" + ++suffix;
      used.add(slug);
      h.id = slug;
      const row = make("button", title, "row depth-" + h.tagName.slice(1));
      row.onclick = () => jump(slug);
      $("headings").append(row);
    });
    if (!used.size) $("headings").append(make("p", "这篇文档没有标题。", "hint"));
    article.querySelectorAll("li").forEach(li => {
      const block = li.firstElementChild?.tagName === "P" ? li.firstElementChild : li;
      const node = block.firstChild;
      if (node?.nodeType !== Node.TEXT_NODE) return;
      const task = node.data.match(/^\[([ xX])\]\s+/);
      if (!task) return;
      node.deleteData(0, task[0].length);
      const box = make("input");
      box.type = "checkbox"; box.checked = task[1] !== " "; box.disabled = true;
      box.setAttribute("aria-label", box.checked ? "已完成" : "未完成");
      li.classList.add("task"); block.prepend(box);
    });
    article.querySelectorAll("pre").forEach((pre, index) => {
      const code = pre.querySelector("code"), box = make("div", undefined, "codebox");
      const bar = make("div", undefined, "codebar"), button = make("button", "复制");
      const source = code.textContent;
      code.classList.add("hljs");
      button.prepend(icon("copy"));
      button.onclick = () => post("copy", {text: source, index});
      bar.append(make("span", code.className.match(/language-(\S+)/)?.[1] || "纯文本"), button);
      pre.replaceWith(box); box.append(bar, pre);
    });
    article.querySelectorAll("table").forEach(table => {
      const wrap = make("div", undefined, "tablebox");
      table.replaceWith(wrap); wrap.append(table);
    });
  }

  function clearMatches() {
    article.querySelectorAll("mark").forEach(mark => {
      const parent = mark.parentNode;
      mark.replaceWith(document.createTextNode(mark.textContent));
      parent.normalize();
    });
    matches = []; selected = -1;
    $("count").value = "";
  }
  function selectMatch(index) {
    if (!matches.length) return;
    if (selected >= 0) matches[selected].forEach(node => node.classList.remove("active"));
    selected = (index + matches.length) % matches.length;
    matches[selected].forEach(node => node.classList.add("active"));
    matches[selected][0].scrollIntoView({block: "center"});
    $("count").value = (selected + 1) + " / " + matches.length;
  }
  function search() {
    clearMatches();
    const query = $("query").value;
    if (!query) return;
    // Group adjacent inline text by block so a match can cross emphasis or code highlighting.
    const walker = document.createTreeWalker(article, NodeFilter.SHOW_TEXT);
    const groups = [];
    while (walker.nextNode()) {
      const node = walker.currentNode;
      if (node.parentElement.closest(".codebar")) continue;
      const block = node.parentElement.closest("p,li,h1,h2,h3,h4,h5,h6,td,th,pre,blockquote") || article;
      let group = groups.at(-1);
      if (!group || group.block !== block) {
        group = {block, nodes: [], text: ""}; groups.push(group);
      }
      group.nodes.push({node, start: group.text.length});
      group.text += node.data;
    }
    const pattern = new RegExp(Array.from(query, c => "\\u{" + c.codePointAt(0).toString(16) + "}").join(""), "giu");
    for (const group of groups) {
      let cursor = 0;
      const slices = new Map();
      for (const hit of group.text.matchAll(pattern)) {
        const start = hit.index, end = start + hit[0].length, marks = [];
        matches.push(marks);
        while (cursor < group.nodes.length && group.nodes[cursor].start + group.nodes[cursor].node.length <= start) cursor++;
        for (let i = cursor; i < group.nodes.length && group.nodes[i].start < end; i++) {
          const item = group.nodes[i];
          if (!item.node.length) continue;
          if (!slices.has(item.node)) slices.set(item.node, []);
          slices.get(item.node).push({from: Math.max(0, start - item.start), to: Math.min(item.node.length, end - item.start), marks});
        }
      }
      for (const [node, pieces] of slices) {
        const fragment = document.createDocumentFragment(); let prev = 0;
        for (const {from, to, marks} of pieces) {
          const mark = make("mark", node.data.slice(from, to));
          fragment.append(node.data.slice(prev, from), mark); marks.push(mark); prev = to;
        }
        fragment.append(node.data.slice(prev)); node.replaceWith(fragment);
      }
    }
    if (matches.length) selectMatch(0); else $("count").value = "无匹配";
  }
  function closeFind() {
    clearMatches();
    $("query").value = ""; $("findbar").hidden = true;
  }
  function command(name) {
    if (name === "find" && !article.hidden) {
      $("findbar").hidden = false; $("query").focus(); $("query").select();
    } else if (name === "next") selectMatch(selected + 1);
    else if (name === "previous") selectMatch(selected - 1);
    else if (name === "sidebar") side($("sidebar").hidden);
    else if (name === "back" || name === "reload") post(name);
  }
  function receive(event, data) {
    if (event === "command") { command(data.name); return; }
    if (event === "entries") {
      const branch = branches.get(data.path);
      if (branch && root === data.root) {
        if (data.error) branch.replaceChildren(make("p", data.error, "hint")); else treeRows(branch, data.entries);
      }
      return;
    }
    if (event === "copied") {
      if (data.id !== id) return;
      const button = article.querySelectorAll(".codebar button")[data.index];
      if (button) {
        button.textContent = "已复制";
        setTimeout(() => button.replaceChildren(icon("copy"), "复制"), 1300);
      }
      return;
    }
    closeFind();
    id = data.id;
    $("back").disabled = !data.back;
    $("search").disabled = event !== "document";
    article.hidden = event !== "document";
    $("welcome").hidden = event !== "folder";
    $("failure").hidden = event !== "error";
    article.replaceChildren(); $("headings").replaceChildren();
    viewport.scrollTop = 0;
    if (event === "folder") {
      root = data.path; currentPath = ""; branches.clear();
      $("rootName").textContent = $("location").textContent = data.name;
      $("welcomeTitle").textContent = data.name;
      $("intro").textContent = "从左侧文件树选择一篇 Markdown 文档。";
      treeRows($("tree"), data.entries); setTab("files"); side(true);
      return;
    }
    currentPath = data.path;
    $("location").textContent = root ? $("rootName").textContent + "  /  " + (data.name || data.path) : data.name || data.path;
    $("tree").querySelectorAll("[data-path]").forEach(row => row.setAttribute("aria-current", row.dataset.path === data.path));
    if (event === "error") {
      failedFolder = root === data.path;
      $("failedPath").textContent = data.path; $("reason").textContent = data.message; return;
    }
    article.innerHTML = markdown.render(data.source);
    decorate();
    const position = () => { if (data.anchor) jump(data.anchor); else viewport.scrollTop = data.scroll || 0; };
    position();
    if ((data.anchor || data.scroll) && article.querySelector("img")) {
      const initial = viewport.scrollTop;
      Promise.allSettled(Array.from(article.querySelectorAll("img"), img => img.decode())).then(() => {
        if (id === data.id && Math.abs(viewport.scrollTop - initial) < 2) position();
      });
    }
  }
  article.addEventListener("error", event => {
    if (event.target.tagName === "IMG") event.target.replaceWith(make("span", "图片未找到 · " + (event.target.alt || "本地图片"), "missing"));
  }, true);
  article.addEventListener("click", event => {
    const link = event.target.closest("a");
    if (!link) return;
    event.preventDefault();
    const href = link.getAttribute("href") || "";
    if (href.startsWith("#")) { try { jump(decodeURIComponent(href.slice(1))); } catch {} }
    else post("link", {href});
  });
  $("side").onclick = () => command("sidebar"); $("back").onclick = () => command("back");
  $("filesTab").onclick = () => setTab("files"); $("outlineTab").onclick = () => setTab("outline");
  $("pick").onclick = $("welcomeFile").onclick = () => post("pickFile");
  $("pickFolder").onclick = $("welcomeFolder").onclick = () => post("pickFolder");
  $("retry").onclick = () => post(failedFolder ? "pickFolder" : "pickFile");
  $("search").onclick = () => command("find"); $("query").oninput = search;
  $("query").onkeydown = e => {
    if (e.key === "Enter") { e.preventDefault(); command(e.shiftKey ? "previous" : "next"); }
    if (e.key === "Escape") { e.preventDefault(); closeFind(); viewport.focus(); }
  };
  $("prev").onclick = () => command("previous"); $("next").onclick = () => command("next");
  $("closeFind").onclick = () => { closeFind(); viewport.focus(); };
  $("tree").append(make("p", "打开文件夹后，可在这里切换文档。", "hint"));
  setTab(tab); side(false);
  window.reader = {receive};
  post("ready");
})();

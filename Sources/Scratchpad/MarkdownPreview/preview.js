(() => {
  const article = document.querySelector("article");
  const md = window.markdownit({ html: false, linkify: true,
    highlight(code, language) {
      const id = language.toLowerCase();
      if (!id) return code.length < 6000 ? hljs.highlightAuto(code).value : "";
      const name = ({ "c++": "cpp", "c#": "csharp", "kt": "kotlin", "kts": "kotlin", "objective-c": "objectivec", "objc": "objectivec" })[id] || id;
      return hljs.getLanguage(name) ? hljs.highlight(code, { language: name, ignoreIllegals: true }).value : "";
    }
  });
  const renderFence = md.renderer.rules.fence;
  const renderImage = md.renderer.rules.image;
  const renderListItem = md.renderer.rules.list_item_open || ((tokens, index, options, env, self) =>
    self.renderToken(tokens, index, options));
  md.renderer.rules.list_item_open = (tokens, index, options, env, self) => {
    const item = tokens[index + 2];
    const marker = item?.type === "inline" && item.children?.[0];
    const task = marker?.type === "text" && /^\[([ xX])\][ \t]+/.exec(marker.content);
    if (!task) return renderListItem(tokens, index, options, env, self);
    marker.content = marker.content.slice(task[0].length);
    tokens[index].attrJoin("class", "task");
    const status = task[1] === " " ? "☐" : "☑";
    if (tokens[index + 1].hidden) {
      return renderListItem(tokens, index, options, env, self) + `<span class="checkbox">${status}</span>`;
    }
    const checkbox = new tokens[index].constructor("html_inline", "", 0);
    checkbox.content = `<span class="checkbox">${status}</span>`;
    item.children.unshift(checkbox);
    return renderListItem(tokens, index, options, env, self);
  };
  md.renderer.rules.fence = (tokens, index, options, env, self) => {
    const token = tokens[index];
    const language = token.info.trim().split(/\s+/, 1)[0].toLowerCase();
    if (language !== "mermaid") return renderFence(tokens, index, options, env, self);
    return '<figure class="diagram"><pre>' + md.utils.escapeHtml(token.content) + '</pre></figure>';
  };
  md.renderer.rules.image = (tokens, index, options, env, self) => {
    const token = tokens[index];
    const match = /^scratchpad-attachment:(\d+)$/.exec(token.attrGet("src"));
    const bundleImage = match && env.images[Number(match[1])];
    if (bundleImage) {
      token.attrSet("src", bundleImage);
      return renderImage(tokens, index, options, env, self);
    }
    return '<span class="image-label">' + md.utils.escapeHtml(token.content || "图片") + '</span>';
  };

  let revision = 0;
  let diagramQueue = Promise.resolve();
  window.renderScratchpad = (source, images, palette, isDark, reset) => {
    const current = ++revision;
    const anchor = Array.from(article.children).findIndex(node => node.getBoundingClientRect().bottom > 0);
    const top = anchor < 0 ? null : article.children[anchor].getBoundingClientRect().top;
    for (const [name, value] of Object.entries(palette)) {
      document.documentElement.style.setProperty("--" + name, value);
    }
    article.innerHTML = md.render(source, { images });
    if (!reset && top !== null && article.children[anchor]) {
      window.scrollBy(0, article.children[anchor].getBoundingClientRect().top - top);
    }

    diagramQueue = diagramQueue.catch(() => {}).then(async () => {
      if (current !== revision) return;
      const figures = article.querySelectorAll("figure.diagram");
      if (!figures.length) return;
      mermaid.initialize({ startOnLoad: false, securityLevel: "strict", theme: isDark ? "dark" : "default",
        suppressErrorRendering: true, flowchart: { htmlLabels: false } });
      for (const [index, figure] of figures.entries()) {
        if (current !== revision) return;
        try {
          const id = `scratchpad-preview-${current}-${index}`;
          const source = figure.textContent;
          // Remove in-diagram configuration so the preview owns sanitization and the theme.
          const diagram = source.replace(/%%\{[\s\S]*?\}%%/g, "")
            .replace(/^\s*---[ \t]*\r?\n[\s\S]*?\r?\n---[ \t]*(?:\r?\n|$)/, "");
          const { svg } = await mermaid.render(id, diagram);
          if (current === revision && figure.isConnected) figure.innerHTML = svg;
        } catch {
          if (current === revision) figure.classList.add("diagram-error");
        }
      }
    });
  };
})();

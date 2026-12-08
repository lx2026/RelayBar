/// Text positions shared by find and comments inside WebKit's isolated client world.
public enum DocumentPageText {
  public static let script = #"""
  (() => {
    const SKIP = new Set(['SCRIPT', 'STYLE', 'NOSCRIPT', 'TEMPLATE', 'TEXTAREA', 'SELECT', 'OPTION', 'IFRAME', 'OBJECT', 'HEAD', 'TITLE']);
    const BLOCK = new Set(['ADDRESS', 'ARTICLE', 'ASIDE', 'BLOCKQUOTE', 'BODY', 'CAPTION', 'DD', 'DETAILS', 'DIV', 'DL', 'DT',
      'FIELDSET', 'FIGCAPTION', 'FIGURE', 'FOOTER', 'FORM', 'H1', 'H2', 'H3', 'H4', 'H5', 'H6', 'HEADER', 'HR', 'HTML', 'LI',
      'MAIN', 'NAV', 'OL', 'P', 'PRE', 'SECTION', 'SUMMARY', 'TABLE', 'TBODY', 'TD', 'TFOOT', 'TH', 'THEAD', 'TR', 'UL']);
    const white = c => c === 32 || c === 10 || c === 9 || c === 12 || c === 13 || c === 160;
    // The same six kinds of white space as the page's text below, so a quote read from the page is found in it again:
    // U+3000, thin and other spaces are text here, as they are in the page's text.
    const collapse = s => String(s || '').replace(/[ \n\t\f\r\u00a0]+/g, ' ').replace(/^ | $/g, '');
    let index = null;
    new MutationObserver(() => { index = null; }).observe(document, { subtree: true, childList: true, characterData: true, attributes: true, attributeFilter: ['class', 'style', 'hidden', 'open'] });

    // The page's text with every run of white space read as one space and a space between blocks, as it reads,
    // and the way back from a position in it to a point in the page.
    function build() {
      const root = document.body || document.documentElement;
      const nodes = [], firstSeg = [], segT = [], segNode = [], segRaw = [], parts = [];
      let length = 0, lastSpace = true, lastBlock = null;
      const visible = new WeakMap();
      function participates(element) {
        if (!element) return true;
        if (visible.has(element)) return visible.get(element);
        const shown = !SKIP.has(element.tagName) && getComputedStyle(element).display !== 'none'
          && participates(element.parentElement);
        visible.set(element, shown);
        return shown;
      }
      const walker = document.createTreeWalker(root, NodeFilter.SHOW_TEXT, { acceptNode(node) {
        if (!participates(node.parentElement) || getComputedStyle(node.parentElement).visibility !== 'visible')
          return NodeFilter.FILTER_REJECT;
        return NodeFilter.FILTER_ACCEPT;
      } });
      for (let node = walker.nextNode(); node; node = walker.nextNode()) {
        const n = nodes.length, data = node.data;
        nodes.push(node); firstSeg.push(segT.length);
        let block = node.parentElement;
        while (block && !BLOCK.has(block.tagName)) block = block.parentElement;
        if (block !== lastBlock && !lastSpace) { segT.push(length); segNode.push(n); segRaw.push(0); parts.push(' '); length++; lastSpace = true; }
        lastBlock = block;
        let i = 0, open = false;
        while (i < data.length) {
          const c = data.charCodeAt(i);
          if (white(c)) {
            let j = i; while (j < data.length && white(data.charCodeAt(j))) j++;
            const plain = j - i === 1 && c === 32;
            if (!lastSpace) {
              if (!(plain && open)) { segT.push(length); segNode.push(n); segRaw.push(i); }
              parts.push(' '); length++; lastSpace = true;
              open = plain && open;
            } else open = false;
            i = j;
          } else {
            if (!open) { segT.push(length); segNode.push(n); segRaw.push(i); open = true; }
            let j = i; while (j < data.length && !white(data.charCodeAt(j))) j++;
            parts.push(data.slice(i, j)); length += j - i; lastSpace = false; i = j;
          }
        }
      }
      firstSeg.push(segT.length);
      // A plain-text page is one `pre`; a `pre` on a page whose blocks carry their file lines is one of those blocks.
      const first = document.querySelector('article > pre');
      const pre = first && !first.closest('[data-sourcepos]') ? first : null;
      let breaks = null, preText = null;
      if (pre && pre.textContent !== null) {
        preText = pre.textContent; breaks = [];
        for (let i = preText.indexOf('\n'); i >= 0; i = preText.indexOf('\n', i + 1)) breaks.push(i);
      }
      return { text: parts.join(''), nodes, firstSeg, segT, segNode, segRaw, pre, breaks };
    }
    const current = () => index || (index = build());

    function lastAtOrBefore(array, value, low = 0, high = array.length) {
      let found = -1;
      while (low < high) { const m = (low + high) >> 1; if (array[m] <= value) { found = m; low = m + 1; } else high = m; }
      return found;
    }
    // A position in the text to a point in the page.
    function point(ix, p) {
      const k = Math.max(0, lastAtOrBefore(ix.segT, p));
      if (!ix.segT.length) return null;
      const node = ix.nodes[ix.segNode[k]];
      return [node, Math.min(node.length, ix.segRaw[k] + (p - ix.segT[k]))];
    }
    // A point in a text node to a position in the text.
    function position(ix, n, raw) {
      const from = ix.firstSeg[n], to = ix.firstSeg[n + 1];
      if (from === to) return from < ix.segT.length ? ix.segT[from] : ix.text.length;
      let k = from;
      for (let s = from; s < to && ix.segRaw[s] <= raw; s++) k = s;
      const limit = k + 1 < ix.segT.length ? ix.segT[k + 1] : ix.text.length;
      return Math.min(limit, ix.segT[k] + Math.max(0, raw - ix.segRaw[k]));
    }
    // The text positions a selection covers. Nodes are in page order, so each end is found by halving.
    function span(ix, range) {
      const nodes = ix.nodes;
      if (!nodes.length) return null;
      let low = 0, high = nodes.length;
      while (low < high) { const m = (low + high) >> 1; if (range.comparePoint(nodes[m], nodes[m].length) < 0) low = m + 1; else high = m; }
      if (low >= nodes.length) return null;
      const startNode = low;
      low = 0; high = nodes.length;
      while (low < high) { const m = (low + high) >> 1; if (range.comparePoint(nodes[m], 0) <= 0) low = m + 1; else high = m; }
      const endNode = low - 1;
      if (endNode < startNode) return null;
      const a = position(ix, startNode, nodes[startNode] === range.startContainer ? range.startOffset : 0);
      const b = position(ix, endNode, nodes[endNode] === range.endContainer ? range.endOffset : nodes[endNode].length);
      let s = a, e = b;
      while (s < e && ix.text.charCodeAt(s) === 32) s++;
      while (e > s && ix.text.charCodeAt(e - 1) === 32) e--;
      [s, e] = whole(ix.text, s, e);
      return e > s ? [s, e] : null;
    }
    // Widens a stretch so that neither end falls between the two halves of a character outside the BMP.
    const high = c => c >= 0xD800 && c <= 0xDBFF, low = c => c >= 0xDC00 && c <= 0xDFFF;
    function whole(text, s, e) {
      if (s > 0 && low(text.charCodeAt(s)) && high(text.charCodeAt(s - 1))) s--;
      if (e > s && e < text.length && high(text.charCodeAt(e - 1)) && low(text.charCodeAt(e))) e++;
      return [s, e];
    }
    function rangeFor(ix, s, e) {
      const a = point(ix, s), b = point(ix, e - 1);
      if (!a || !b) return null;
      const range = document.createRange();
      try { range.setStart(a[0], a[1]); range.setEnd(b[0], Math.min(b[0].length, b[1] + 1)); } catch (_) { return null; }
      return range;
    }
    function sourcepos(node) {
      const element = node && (node.nodeType === 1 ? node : node.parentElement);
      const block = element && element.closest('[data-sourcepos]');
      return block ? block.getAttribute('data-sourcepos') : null;
    }
    function textLine(ix, node, raw) {
      if (!ix.pre || !ix.pre.contains(node)) return null;
      let offset = raw;
      const walker = document.createTreeWalker(ix.pre, NodeFilter.SHOW_TEXT);
      for (let t = walker.nextNode(); t && t !== node; t = walker.nextNode()) offset += t.length;
      return lastAtOrBefore(ix.breaks, offset - 1) + 2;
    }
    // Where a stretch of text is, in the terms the reader maps to lines.
    function place(ix, s, e) {
      const a = point(ix, s), b = point(ix, e - 1);
      if (!a || !b) return {};
      const first = textLine(ix, a[0], a[1]), last = textLine(ix, b[0], b[1]);
      return { start: sourcepos(a[0]), end: sourcepos(b[0]), lines: first && last ? [first, last] : null };
    }
    const pageLine = info => {
      if (info.lines) return info.lines[0];
      const match = /^(\d+):\d+-(\d+):\d+$/.exec(info.start || '');
      return match ? [Number(match[1]), Number(match[2])] : null;
    };
    window.readerPageText = { current, rangeFor, span, place, pageLine, collapse };
  })();
  """#
}

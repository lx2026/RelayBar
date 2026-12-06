import Foundation

/// The reader's comments script. It runs only in WebKit's isolated client world: the page's own scripts cannot call
/// it, read its state or post to its message handler. It never receives a comment's body, only the quoted text,
/// the text around it and a line hint, and it adds no element or attribute to the page. Marks are drawn with the
/// CSS Custom Highlight API and a constructed style sheet; without that API (macOS 14.0 and 14.1) nothing is marked.
public enum CommentsScript {
  public static let message = "readerComments"
  /// Longest quote the script reports in full; the reader counts characters and refuses above 2,000.
  public static let reportLimit = 4_000

  public static let source = #"""
  (() => {
    const channel = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\#(message);
    if (!channel || window.readerComments) return;
    const CONTEXT = 64, REPORT = \#(reportLimit), MAX_HITS = 500;
    const canMark = typeof CSS !== 'undefined' && !!CSS.highlights && typeof Highlight === 'function';
    const {current, rangeFor, span, place, pageLine, collapse} = window.readerPageText;
    let sheet = null, marked = [], byKey = new Map(), active = null;
    const rectOf = range => { const r = range.getBoundingClientRect(); return [r.left, r.top, r.width, r.height]; };

    // Selection reports, after the selection has settled.
    let timer = null, last = '';
    function report() {
      timer = null;
      const selection = getSelection();
      let body = { type: 'selection' };
      if (selection && selection.rangeCount && !selection.isCollapsed) {
        const range = selection.getRangeAt(0), ix = current(), found = span(ix, range);
        if (found) {
          const [s, e] = found;
          body.rect = rectOf(range);
          if (e - s > REPORT) body.tooLong = true;
          else {
            body.exact = ix.text.slice(s, e);
            body.prefix = ix.text.slice(Math.max(0, s - CONTEXT), s);
            body.suffix = ix.text.slice(e, e + CONTEXT);
            Object.assign(body, place(ix, s, e));
          }
        }
      }
      const text = JSON.stringify(body);
      if (text !== last) { last = text; channel.postMessage(body); }
    }
    const schedule = () => { if (timer) clearTimeout(timer); timer = setTimeout(report, 120); };
    document.addEventListener('selectionchange', schedule);
    addEventListener('scroll', () => { if (last.indexOf('"rect"') >= 0) schedule(); }, { passive: true });
    addEventListener('resize', schedule);
    addEventListener('contextmenu', () => { if (timer) { clearTimeout(timer); } report(); }, true);

    function paint() {
      if (!canMark) return;
      const all = marked.filter(([k]) => k !== active).map(([, r]) => r);
      const on = marked.filter(([k]) => k === active).map(([, r]) => r);
      CSS.highlights.set('reader-comment', new Highlight(...all));
      CSS.highlights.set('reader-comment-active', new Highlight(...on));
      try {
        if (!sheet) {
          sheet = new CSSStyleSheet();
          sheet.replaceSync('::highlight(reader-comment){background-color:rgba(241,189,98,.34)}' +
            '::highlight(reader-comment-active){background-color:rgba(241,189,98,.7)}' +
            '@media(prefers-color-scheme:dark){::highlight(reader-comment){background-color:rgba(241,189,98,.26)}' +
            '::highlight(reader-comment-active){background-color:rgba(241,189,98,.5)}}');
        }
        if (!document.adoptedStyleSheets.includes(sheet)) document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
      } catch (_) {}
    }

    addEventListener('click', event => {
      if (!marked.length) return;
      const selection = getSelection();
      if (selection && !selection.isCollapsed) return;
      for (const [k, range] of marked) {
        for (const r of range.getClientRects()) {
          if (event.clientX >= r.left && event.clientX <= r.right && event.clientY >= r.top && event.clientY <= r.bottom) {
            channel.postMessage({ type: 'open', k }); return;
          }
        }
      }
    }, true);

    const common = (a, b, fromEnd) => {
      let n = 0;
      while (n < a.length && n < b.length &&
             (fromEnd ? a[a.length - 1 - n] === b[b.length - 1 - n] : a[n] === b[n])) n++;
      return n;
    };

    window.readerComments = {
      canMark,
      // Finds each quote, choosing between repeats by the text around it and then the line hint, and marks
      // those asked for. Returns where each found quote is.
      locate(anchors, activeKey) {
        const ix = anchors?.length ? current() : null, results = [];
        marked = []; byKey = new Map(); active = activeKey === undefined ? null : activeKey;
        for (const anchor of anchors || []) {
          const quote = collapse(anchor.exact);
          if (!quote) { results.push({ k: anchor.k, found: false }); continue; }
          const prefix = collapse(anchor.prefix) + (/\s$/.test(anchor.prefix || '') ? ' ' : '');
          const suffix = (/^\s/.test(anchor.suffix || '') ? ' ' : '') + collapse(anchor.suffix);
          let best = -1, bestScore = -1, bestDistance = Infinity, hits = 0;
          for (let at = ix.text.indexOf(quote); at >= 0 && hits < MAX_HITS; at = ix.text.indexOf(quote, at + 1), hits++) {
            const score = common(ix.text.slice(Math.max(0, at - CONTEXT), at), prefix, true) +
                          common(ix.text.slice(at + quote.length, at + quote.length + CONTEXT), suffix, false);
            let distance = 0;
            if (typeof anchor.hint === 'number') {
              const line = pageLine(place(ix, at, at + quote.length));
              if (Array.isArray(line)) distance = anchor.hint < line[0] ? line[0] - anchor.hint : anchor.hint > line[1] ? anchor.hint - line[1] : 0;
              else if (typeof line === 'number') distance = Math.abs(line - anchor.hint);
            }
            if (score > bestScore || (score === bestScore && distance < bestDistance)) { best = at; bestScore = score; bestDistance = distance; }
          }
          const range = best >= 0 ? rangeFor(ix, best, best + quote.length) : null;
          if (!range) { results.push({ k: anchor.k, found: false }); continue; }
          byKey.set(anchor.k, range);
          if (anchor.mark) marked.push([anchor.k, range]);
          results.push(Object.assign({ k: anchor.k, found: true }, place(ix, best, best + quote.length)));
        }
        paint();
        return results;
      },
      // Scrolls a found passage into view and marks it as the one chosen.
      reveal(k) {
        const range = byKey.get(k);
        if (!range) return false;
        const r = range.getBoundingClientRect();
        scrollTo({ top: Math.max(0, r.top + scrollY - innerHeight * 0.3), behavior: 'auto' });
        active = k; paint();
        return true;
      },
      setActive(k) { active = k === undefined ? null : k; paint(); return true; },
      // Where a found passage is now, in the view's coordinates, for anchoring the editor.
      rect(k) { const range = byKey.get(k); return range ? rectOf(range) : null; },
      clear() { marked = []; byKey = new Map(); active = null; paint(); return true; }
    };
  })();
  """#
}

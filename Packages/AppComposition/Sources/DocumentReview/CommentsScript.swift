import Foundation

/// The reader's comments script. It runs only in WebKit's isolated client world: the page's own scripts cannot call
/// it, read its state or post to its message handler. It never receives a comment's body, only the quoted text,
/// the text around it, where the passage was and a line hint, and it adds no element or attribute to the page. Marks are drawn with the
/// CSS Custom Highlight API and a constructed style sheet; without that API (macOS 14.0 and 14.1) nothing is marked.
public enum CommentsScript {
  public static let message = "readerComments"
  /// Longest quote the script reports in full; the reader counts characters and refuses above 2,000.
  public static let reportLimit = 4_000

  public static let source = #"""
  (() => {
    const channel = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.\#(message);
    if (!channel || window.readerComments) return;
    const CONTEXT = 64, REPORT = \#(reportLimit);
    const canMark = typeof CSS !== 'undefined' && !!CSS.highlights && typeof Highlight === 'function';
    const {current, rangeFor, span, place, pageLine, collapse} = window.readerPageText;
    let sheet = null, marked = [], byKey = new Map(), active = null, flashed = null, flashTimer = null;
    let draft = null, draftAnchor = null;
    // The mark after Save fades in and out over the plain mark (`window.readerMotion.fade`, set by the app).
    const FLASH = 'reader-comment-flash';
    let flashSheet = null, flashFrame = null;
    const rectOf = r => [r.left, r.top, r.width, r.height];
    // Runs of the page text's own white space read as one space, without trimming: the text around a passage.
    const squeeze = s => String(s || '').replace(/[ \n\t\f\r ]+/g, ' ');
    const high = c => c >= 0xD800 && c <= 0xDBFF, low = c => c >= 0xDC00 && c <= 0xDFFF;

    // How many characters of the recorded text before and after a passage the page repeats around `at`.
    function agreement(text, at, length, prefix, suffix) {
      let p = 0, q = 0;
      while (p < prefix.length && at - 1 - p >= 0 && text.charCodeAt(at - 1 - p) === prefix.charCodeAt(prefix.length - 1 - p)) p++;
      const end = at + length;
      while (q < suffix.length && end + q < text.length && text.charCodeAt(end + q) === suffix.charCodeAt(q)) q++;
      return [p, q];
    }
    // How far the text recorded around a stretch reaches before and after it: up to CONTEXT each, never starting or
    // ending inside half a character.
    function reach(text, s, e) {
      let a = Math.max(0, s - CONTEXT), b = Math.min(text.length, e + CONTEXT);
      if (a > 0 && low(text.charCodeAt(a))) a++;
      if (b < text.length && high(text.charCodeAt(b - 1))) b--;
      return [s - a, b - e];
    }
    function around(text, s, e) {
      const [before, after] = reach(text, s, e);
      return [text.slice(s - before, s), text.slice(e, e + after)];
    }
    // Whether the text recorded before and after a passage is all of the text around `at`, as it would be recorded
    // there, and how many of its characters agree.
    function sides(text, at, length, prefix, suffix) {
      const [p, q] = agreement(text, at, length, prefix, suffix), [before, after] = reach(text, at, at + length);
      return [p, q, p === prefix.length && before === p, q === suffix.length && after === q];
    }
    // Where a selected passage is: its position in the page's text, and, among the places with the same words and the
    // same text around them, how many there are and which one it is.
    function position(text, s, e, prefix, suffix) {
      const quote = text.slice(s, e);
      let matches = 0, match = 0;
      for (let at = text.indexOf(quote); at >= 0; at = text.indexOf(quote, at + 1)) {
        const [, , before, after] = sides(text, at, quote.length, prefix, suffix);
        if (before && after) { if (at === s) match = matches; matches++; }
      }
      return [s, e, Math.max(1, matches), match];
    }

    // Finds a passage. Where it was is tried first; otherwise every occurrence of its words is weighed by the text
    // around it. A comment made in the view on show (`strict`) only fits where the text recorded on one side still
    // surrounds it; for a comment that recorded its position that side must be the whole text recorded there, as it
    // would be recorded now. When places fit equally well, or the passage had twins with the same text around them,
    // only the recorded order among the twins or the recorded position may decide, then the line; otherwise nothing
    // is found: a mark never goes to another occurrence by a guess.
    function find(ix, anchor) {
      const quote = collapse(anchor.exact), text = ix.text;
      if (!quote) return -1;
      const prefix = squeeze(anchor.prefix), suffix = squeeze(anchor.suffix), P = prefix.length, S = suffix.length, n = quote.length;
      const was = Array.isArray(anchor.at) && anchor.at.length === 4 && anchor.at.every(Number.isInteger) ? anchor.at : null;
      const pos = was && was[1] - was[0] === n && was[0] >= 0 && text.startsWith(quote, was[0]) ? was[0] : -1;
      const matches = was ? was[2] : 1, match = was ? was[3] : 0;
      const fits = at => {
        const [p, q, before, after] = sides(text, at, n, prefix, suffix);
        return was ? [p + q, before, after] : [p + q, P > 0 && p === P, S > 0 && q === S];
      };
      if (pos >= 0 && matches <= 1) {
        const [, before, after] = fits(pos);
        if (before && after) return pos;
      }
      const strict = anchor.strict === true && (was || P > 0 || S > 0);
      let best = -1, tied = [];
      const twins = [];
      for (let at = text.indexOf(quote); at >= 0; at = text.indexOf(quote, at + 1)) {
        const [score, before, after] = fits(at);
        if (before && after) twins.push(at);
        if (strict && at !== pos && !before && !after) continue;
        if (score > best) { best = score; tied = [at]; } else if (score === best) tied.push(at);
      }
      if (matches > 1) {
        if (twins.length === matches && match >= 0 && match < matches) return twins[match];
        return pos >= 0 && twins.includes(pos) ? pos : -1;
      }
      if (tied.length <= 1) return tied.length ? tied[0] : -1;
      if (pos >= 0 && tied.includes(pos)) return pos;
      if (typeof anchor.hint === 'number') {
        let nearest = Infinity, at = -1, count = 0;
        for (const candidate of tied) {
          const line = pageLine(place(ix, candidate, candidate + n));
          let distance = Infinity;
          if (Array.isArray(line)) distance = anchor.hint < line[0] ? line[0] - anchor.hint : anchor.hint > line[1] ? anchor.hint - line[1] : 0;
          else if (typeof line === 'number') distance = Math.abs(line - anchor.hint);
          if (distance < nearest) { nearest = distance; at = candidate; count = 1; } else if (distance === nearest) count++;
        }
        if (count === 1 && nearest < Infinity) return at;
      }
      return -1;
    }

    // Where a passage is on screen: all of it, its first and last lines, and the right edge of the text column, in
    // the view's coordinates.
    function geometry(range) {
      const lines = [...range.getClientRects()].filter(r => r.width > 0 && r.height > 0);
      const all = range.getBoundingClientRect();
      const column = document.querySelector('article') || document.body;
      let edge = null;
      if (column) {
        const box = column.getBoundingClientRect(), style = getComputedStyle(column);
        edge = box.right - (parseFloat(style.paddingRight) || 0) - (parseFloat(style.borderRightWidth) || 0);
      }
      return { rect: rectOf(all), first: rectOf(lines[0] || all), last: rectOf(lines[lines.length - 1] || all), edge,
               width: document.documentElement.clientWidth };
    }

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
          Object.assign(body, geometry(range));
          if (e - s > REPORT) body.tooLong = true;
          else {
            const [prefix, suffix] = around(ix.text, s, e);
            body.exact = ix.text.slice(s, e);
            body.prefix = prefix;
            body.suffix = suffix;
            body.at = position(ix.text, s, e, prefix, suffix);
            Object.assign(body, place(ix, s, e));
          }
        }
      }
      const text = JSON.stringify(body);
      if (text !== last) { last = text; channel.postMessage(body); }
    }
    const schedule = () => { if (timer) clearTimeout(timer); timer = setTimeout(report, 120); };
    // The editor follows its passage when the page scrolls or reflows.
    let draftTimer = null, lastDraft = '';
    function reportDraft() {
      draftTimer = null;
      if (!draft) return;
      const body = Object.assign({ type: 'draft' }, geometry(draft)), text = JSON.stringify(body);
      if (text !== lastDraft) { lastDraft = text; channel.postMessage(body); }
    }
    const moved = () => {
      if (last.indexOf('"rect"') >= 0) schedule();
      if (draft && !draftTimer) draftTimer = setTimeout(reportDraft, 16);
    };
    document.addEventListener('selectionchange', schedule);
    addEventListener('scroll', moved, { passive: true });
    addEventListener('resize', () => { schedule(); moved(); });
    addEventListener('contextmenu', () => { if (timer) { clearTimeout(timer); } report(); }, true);

    function paint() {
      if (!canMark) return;
      const lit = k => k === active || k === flashed;
      const all = marked.filter(([k]) => !lit(k)).map(([, r]) => r);
      const on = marked.filter(([k]) => lit(k)).map(([, r]) => r);
      if (draft) all.push(draft);
      CSS.highlights.set('reader-comment', new Highlight(...all));
      CSS.highlights.set('reader-comment-active', new Highlight(...on));
      try {
        if (!sheet) {
          sheet = new CSSStyleSheet();
          sheet.replaceSync(\#(markStyle));
        }
        if (!document.adoptedStyleSheets.includes(sheet)) document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
      } catch (_) {}
    }

    // A press on the page while a comment is being written puts the editor away; the reader keeps its text.
    addEventListener('mousedown', () => { if (draftAnchor) channel.postMessage({ type: 'away' }); }, true);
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

    // The chosen tint laid over the plain one: at level 1 the two make exactly the chosen tint, in light and dark.
    function flashTint(level) {
      const css = '::highlight(' + FLASH + '){background-color:rgba(241,189,98,' + (0.569 * level).toFixed(3) + ')}'
        + '@media(prefers-color-scheme:dark){::highlight(' + FLASH + '){background-color:rgba(241,189,98,' + (0.216 * level).toFixed(3) + ')}}';
      try {
        if (!flashSheet) flashSheet = new CSSStyleSheet();
        flashSheet.replaceSync(css);
        if (!document.adoptedStyleSheets.includes(flashSheet)) document.adoptedStyleSheets = [...document.adoptedStyleSheets, flashSheet];
      } catch (_) {}
    }
    function stopFlash() {
      if (flashFrame !== null) cancelAnimationFrame(flashFrame);
      clearTimeout(flashTimer);
      flashFrame = flashTimer = flashed = null;
      if (canMark) CSS.highlights.delete(FLASH);
    }
    // Follow the display's cadence. A single deadline completes the fade
    // even if WebKit suspends animation frames in a hidden window.
    function ramp(range, from, to, ms, then) {
      const start = performance.now();
      CSS.highlights.set(FLASH, new Highlight(range));
      const step = () => {
        const t = Math.min(1, (performance.now() - start) / ms);
        const eased = to > from ? 1 - (1 - t) * (1 - t) : t * t;
        flashTint(from + (to - from) * eased);
        if (t < 1) flashFrame = requestAnimationFrame(step);
      };
      step();
      flashTimer = setTimeout(() => {
        if (flashFrame !== null) cancelAnimationFrame(flashFrame);
        flashFrame = flashTimer = null;
        then();
      }, ms);
    }

    function showDraft(ix) {
      draft = null;
      if (!draftAnchor) return null;
      const at = find(ix, draftAnchor), quote = collapse(draftAnchor.exact);
      draft = at >= 0 ? rangeFor(ix, at, at + quote.length) : null;
      return draft ? geometry(draft) : null;
    }

    window.readerComments = {
      canMark,
      // Finds each passage and marks those asked for. Returns where each found passage is.
      locate(anchors, activeKey) {
        const ix = anchors?.length || draftAnchor ? current() : null, results = [];
        marked = []; byKey = new Map(); active = activeKey === undefined ? null : activeKey;
        for (const anchor of anchors || []) {
          const at = find(ix, anchor), quote = collapse(anchor.exact);
          const range = at >= 0 ? rangeFor(ix, at, at + quote.length) : null;
          if (!range) { results.push({ k: anchor.k, found: false }); continue; }
          byKey.set(anchor.k, range);
          if (anchor.mark) marked.push([anchor.k, range]);
          results.push(Object.assign({ k: anchor.k, found: true, at: [at, at + quote.length] }, place(ix, at, at + quote.length)));
        }
        if (draftAnchor) showDraft(ix);
        paint();
        return results;
      },
      // Marks the passage a comment is being written for, as it will be marked once saved, in place of the
      // selection. Null takes the mark away and, with `restore`, selects the passage again.
      draft(anchor, restore) {
        const previous = draft;
        draftAnchor = anchor || null;
        lastDraft = '';
        const where = showDraft(current());
        if (draft) getSelection().removeAllRanges();
        else if (restore && previous) { try { const s = getSelection(); s.removeAllRanges(); s.addRange(previous); } catch (_) {} }
        paint();
        return where;
      },
      // Scrolls a found passage into view and marks it as the one chosen.
      reveal(k) {
        const range = byKey.get(k);
        if (!range) return false;
        const r = range.getBoundingClientRect();
        const motion = window.readerMotion || { smooth: false };
        scrollTo({ top: Math.max(0, r.top + scrollY - innerHeight * 0.3), behavior: motion.smooth ? 'smooth' : 'auto' });
        active = k; paint();
        return true;
      },
      setActive(k) { active = k === undefined ? null : k; paint(); return true; },
      // Shows a passage in the chosen tint for a moment, as a new comment's mark settles.
      flash(k, ms) {
        stopFlash();
        const hold = ms || 1200, fade = (window.readerMotion || {}).fade || 0, range = byKey.get(k);
        if (!fade || !range || !canMark || k === active) {
          flashed = k; paint();
          flashTimer = setTimeout(() => { flashTimer = null; flashed = null; paint(); }, hold);
          return byKey.has(k);
        }
        flashed = null; paint();
        ramp(range, 0, 1, fade, () => {
          CSS.highlights.delete(FLASH); flashed = k; paint();
          flashTimer = setTimeout(() => {
            flashTimer = null; flashed = null; paint();
            ramp(range, 1, 0, fade, () => CSS.highlights.delete(FLASH));
          }, Math.max(0, hold - 2 * fade));
        });
        return true;
      },
      // Where a found passage is now, in the view's coordinates, for anchoring the editor.
      rect(k) { const range = byKey.get(k); return range ? rectOf(range.getBoundingClientRect()) : null; },
      clear() { stopFlash(); marked = []; byKey = new Map(); active = null; draft = null; draftAnchor = null; paint(); return true; }
    };
  })();
  """#

  /// The marks: a tint with an underline, stronger for the comment chosen, in light and dark.
  public static let markStyle: String = {
    let light = "::highlight(reader-comment){background-color:rgba(241,189,98,.42);text-decoration-line:underline;"
      + "text-decoration-color:rgb(170,106,0);text-decoration-thickness:2px}"
      + "::highlight(reader-comment-active){background-color:rgba(241,189,98,.75);text-decoration-line:underline;"
      + "text-decoration-color:rgb(160,100,0);text-decoration-thickness:2px}"
    let dark = "@media(prefers-color-scheme:dark){::highlight(reader-comment){background-color:rgba(241,189,98,.26);"
      + "text-decoration-color:rgb(241,189,98)}::highlight(reader-comment-active){background-color:rgba(241,189,98,.42);"
      + "text-decoration-color:rgb(255,214,140)}}"
    let text = light + dark
    return "'" + text + "'"
  }()
}

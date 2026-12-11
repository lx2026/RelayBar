/// Installed in the main frame's client world. Native callers get counts, never document text.
public enum DocumentFindScript {
  public static let source = #"""
  (() => {
    const {current, rangeFor, place, pageLine} = window.readerPageText;
    const supported = !!window.CSS?.highlights && typeof Highlight === 'function';
    const limit = 5000;
    let sheet, matches = [], selected = -1, indexed, folded;
    const fold = s => s.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase().replace(/ß/g, 'ss').replace(/ς/g, 'σ');
    // Most characters keep their UTF-16 length when folded. Store only offsets that change.
    function index(text) {
      if (indexed === text) return folded;
      indexed = text;
      const changes = [];
      let difference = 0;
      for (const m of text.matchAll(/[^\x00-\x7f]\p{M}*|[\x00-\x7f]\p{M}+/gu)) {
        const size = fold(m[0]).length;
        if (size === m[0].length) continue;
        const from = m.index - difference;
        difference += m[0].length - size;
        changes.push({from, to: from + size, original: m.index, difference});
      }
      function offset(i, end) {
        let low = 0, high = changes.length;
        while (low < high) {
          const mid = (low + high) >>> 1;
          if (changes[mid].from <= i) low = mid + 1; else high = mid;
        }
        if (!low) return i;
        const c = changes[low - 1];
        if (i === c.from && i < c.to) return c.original;
        if (i < c.to) return end ? c.to + c.difference : c.original;
        return i + c.difference;
      }
      folded = {text: fold(text), offset};
      return folded;
    }
    function paint(name, ranges) {
      if (!supported) return;
      if (!ranges.length) { CSS.highlights.delete(name); return; }
      if (!sheet) {
        sheet = new CSSStyleSheet();
        sheet.replaceSync('::highlight(reader-library-hit){background:rgba(55,145,172,.20)}'
          + '@media(prefers-color-scheme:dark){::highlight(reader-library-hit){background:rgba(112,200,220,.22)}}'
          + '::highlight(reader-find){background:#ffe39a;color:#221e16}'
          + '::highlight(reader-find-current){background:#f59038;color:#1b1007}');
        document.adoptedStyleSheets = [...document.adoptedStyleSheets, sheet];
      }
      const mark = new Highlight(...ranges);
      mark.priority = name === 'reader-find-current' ? 2 : name === 'reader-find' ? 1 : 0;
      CSS.highlights.set(name, mark);
    }
    function hits(terms, literal) {
      // Source, plain text and JSON have one text node. Retain their exact spacing and newlines.
      const node = literal && document.querySelector('article > pre')?.firstChild;
      const direct = node && node.nodeType === Node.TEXT_NODE;
      const ix = direct ? null : current();
      const source = index(direct ? node.data : ix.text), found = [];
      function toRange(start, end) {
        if (!direct) return rangeFor(ix, start, end);
        const range = document.createRange();
        range.setStart(node, start);
        range.setEnd(node, end);
        return range;
      }
      for (const term of new Set(terms.map(fold))) {
        if (!term) continue;
        let at = source.text.indexOf(term);
        while (at >= 0 && found.length < limit) {
          const start = source.offset(at), end = source.offset(at + term.length, true);
          const range = toRange(start, end);
          if (range) found.push({range, start, end});
          at = source.text.indexOf(term, at + term.length);
        }
        if (found.length === limit) break;
      }
      return found;
    }
    // A match in view is marked where it is. One out of view is brought in: at once while typing, and with a smooth
    // scroll when stepping, unless motion is reduced (`window.readerMotion`, set by the app).
    function reveal(range, smooth) {
      if (!range) return;
      const r = range.getBoundingClientRect();
      const motion = window.readerMotion || {smooth: false};
      if (r.top < 8 || r.bottom > innerHeight - 8)
        scrollBy({top: r.top - innerHeight * 0.35, behavior: smooth && motion.smooth ? 'smooth' : 'instant'});
    }
    function select(smooth) {
      const range = matches[selected];
      paint('reader-find-current', range ? [range] : []);
      reveal(range, smooth);
      return [matches.length, selected + 1];
    }
    window.readerFind = {
      query(text, literal) {
        if (!supported) return [-1, 0];
        matches = text ? hits([text], literal).map(hit => hit.range) : [];
        paint('reader-find', matches);
        selected = matches.length ? 0 : -1;
        return select();
      },
      step(delta) {
        if (!supported) return [-1, 0];
        if (matches.length) selected = (selected + matches.length + delta) % matches.length;
        return select(true);
      },
      library(words, hint, literal, scroll) {
        if (!supported) return -1;
        const found = words.length ? hits(words, literal) : [];
        paint('reader-library-hit', found.map(hit => hit.range));
        if (!found.length || !scroll) return found.length;
        if (literal) {
          const source = found[0].range.startContainer.textContent;
          let offset = 0;
          for (let row = 1; row < hint; ++row) {
            const next = source.indexOf('\n', offset);
            if (next < 0) break;
            offset = next + 1;
          }
          found.sort((a, b) => a.start - b.start);
          if (!matches.length) reveal((found.find(hit => hit.start >= offset) || found[0]).range);
          return found.length;
        }
        const ix = current();
        let best, nearest = Infinity;
        for (const hit of found.sort((a, b) => a.start - b.start)) {
          const line = pageLine(place(ix, hit.start, hit.end));
          const [start, end] = Array.isArray(line) ? line : [line, line];
          const distance = start == null ? Infinity : Math.max(0, start - hint, hint - end);
          if (!best || distance < nearest) { best = hit; nearest = distance; }
          if (distance === 0) break;
        }
        if (!matches.length) reveal(best.range);
        return found.length;
      }
    };
  })();
  """#
}

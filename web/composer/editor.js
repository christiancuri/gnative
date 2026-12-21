/*
 * Composer editor (original work): a `contenteditable` with formatting commands, Markdown
 * substitutions and smart lists, and the bridge to the app. Runs in an isolated WKContentWorld, injected
 * by the app; exposes `window.gnComposer`. Depends on `serializer.js` (loaded before).
 *
 * Substitutions: each one is a single `insertHTML`, so one ⌘Z undoes it whole and gives back the Markdown
 * text as it was typed.
 */
(() => {
  'use strict';

  if (window.gnComposer) return;

  const HANDLER = 'gnComposer';
  const editor = document.getElementById('editor');
  const NBSP = ' ';
  const BLOCK_TAGS = new Set(['DIV', 'P', 'LI', 'BLOCKQUOTE', 'UL', 'OL', 'H1', 'H2', 'H3', 'H4', 'H5', 'H6']);
  // Scale of `execCommand('fontSize')`; Gmail only offers Small, Normal, Large and Huge (small, medium, large, x-large).
  const SIZE_STEPS = [2, 3, 4, 5];

  const post = (message) => {
    try {
      window.webkit.messageHandlers[HANDLER].postMessage(JSON.stringify(message));
    } catch (_error) {
      /* no bridge (for example, in a test outside the app): ignore */
    }
  };

  const escapeHtml = (text) => text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

  // ---------------------------------------------------------------- substitution rules (pure)

  // Each rule matches the end of the text before the cursor, right after the last character is typed.
  const INLINE_RULES = [
    { trigger: '*', pattern: /\*\*([^*\s](?:[^*]*[^*\s])?)\*\*$/, tag: 'b' },
    { trigger: '*', pattern: /(?<![*\w])\*([^*\s](?:[^*]*[^*\s])?)\*$/, tag: 'i' },
    { trigger: '_', pattern: /(?<![\w_])_([^_\s](?:[^_]*[^_\s])?)_$/, tag: 'i' },
    { trigger: '~', pattern: /~~([^~\s](?:[^~]*[^~\s])?)~~$/, tag: 'strike' },
    { trigger: '`', pattern: /`([^`]+)`$/, tag: 'code' },
  ];

  /** The inline rule that matches `before` (text up to the cursor) after `typed` was typed, or `null`. */
  const matchInline = (before, typed) => {
    for (const rule of INLINE_RULES) {
      if (rule.trigger !== typed) continue;
      const match = rule.pattern.exec(before);
      if (match) return { tag: rule.tag, text: match[1], length: match[0].length };
    }
    return null;
  };

  /** The block rule that matches `before` (text from the start of the block to the cursor), or `null`. */
  const matchBlock = (before) => {
    if (/^[-*•][  ]$/.test(before)) return { kind: 'ul' };
    const ordered = /^(\d{1,3})[.)][  ]$/.exec(before);
    if (ordered) return { kind: 'ol', start: Number.parseInt(ordered[1], 10) };
    if (/^>[  ]$/.test(before)) return { kind: 'quote' };
    return null;
  };

  // ---------------------------------------------------------------- selection and tree

  const selection = () => window.getSelection();

  const inEditor = (node) => !!node && editor.contains(node);

  const closest = (node, selector) => {
    const element = node && node.nodeType === Node.ELEMENT_NODE ? node : node && node.parentElement;
    const found = element && element.closest(selector);
    return found && editor.contains(found) ? found : null;
  };

  const blockOf = (node) => {
    let current = node.nodeType === Node.ELEMENT_NODE ? node : node.parentNode;
    while (current && current !== editor) {
      if (BLOCK_TAGS.has(current.tagName)) return current;
      current = current.parentNode;
    }
    return editor;
  };

  /** The text from the start of the block to the point (`node`, `offset`). */
  const textFromBlockStart = (block, node, offset) => {
    const range = document.createRange();
    range.setStart(block, 0);
    range.setEnd(node, offset);
    return range.toString();
  };

  const textAfter = (block, node, offset) => {
    const range = document.createRange();
    range.setStart(node, offset);
    range.setEnd(block, block.childNodes.length);
    return range.toString();
  };

  const replaceRange = (range, html) => {
    const current = selection();
    current.removeAllRanges();
    current.addRange(range);
    return document.execCommand('insertHTML', false, html);
  };

  // ---------------------------------------------------------------- substitutions

  let substituting = false;

  const applyInline = (textNode, caret, match) => {
    const range = document.createRange();
    range.setStart(textNode, caret - match.length);
    range.setEnd(textNode, caret);
    const text = escapeHtml(match.text);
    const html = match.tag === 'code'
      ? `<span style="font-family:monospace">${text}</span>`
      : `<${match.tag}>${text}</${match.tag}>`;
    substituting = true;
    try {
      replaceRange(range, html);
      // Whoever keeps typing after the closing marker does not write inside the formatted run.
      leaveInlineFormat(match.tag);
    } finally {
      substituting = false;
    }
  };

  const FORMAT_COMMAND = { b: 'bold', i: 'italic', strike: 'strikeThrough' };

  const leaveInlineFormat = (tag) => {
    const command = FORMAT_COMMAND[tag];
    if (command && document.queryCommandState(command)) {
      document.execCommand(command, false);
    } else if (tag === 'code') {
      // No command for monospace: put the cursor right after the run.
      const current = selection();
      const span = current.anchorNode && closest(current.anchorNode, 'span[style*="monospace"]');
      if (span && span.parentNode) {
        const after = document.createRange();
        after.setStartAfter(span);
        after.collapse(true);
        current.removeAllRanges();
        current.addRange(after);
      }
    }
  };

  const blockHtml = (match) => {
    if (match.kind === 'quote') return '<blockquote><div><br></div></blockquote>';
    if (match.kind === 'ol') return `<ol${match.start > 1 ? ` start="${match.start}"` : ''}><li><br></li></ol>`;
    return '<ul><li><br></li></ul>';
  };

  /** Replaces the typed marker (and the line, which only had it) with an empty list or quote. */
  const applyBlock = (block, node, offset, match) => {
    const range = document.createRange();
    if (block === editor) {
      // First line, loose in the editor: the "block" is the node's text up to the cursor.
      range.setStart(node, 0);
      range.setEnd(node, offset);
    } else {
      range.selectNodeContents(block);
    }
    substituting = true;
    try {
      replaceRange(range, blockHtml(match));
    } finally {
      substituting = false;
    }
  };

  /** Called on every typing `input`. Returns whether a substitution was applied. */
  const trySubstitute = (event) => {
    if (substituting || event.inputType !== 'insertText' || !event.data || event.data.length !== 1) return false;
    const current = selection();
    if (!current.rangeCount || !current.isCollapsed) return false;
    const { anchorNode: node, anchorOffset: offset } = current;
    if (!inEditor(node) || node.nodeType !== Node.TEXT_NODE) return false;
    // Nothing is substituted inside a code run.
    if (closest(node, 'span[style*="monospace"]')) return false;

    const typed = event.data;
    const block = blockOf(node);
    if ((typed === ' ' || typed === NBSP) && !closest(node, 'li')) {
      const before = textFromBlockStart(block, node, offset);
      const match = matchBlock(before);
      // Only at the end of the line: the rest of the line's text would be left behind.
      if (match && textAfter(block, node, offset) === '') {
        applyBlock(block, node, offset, match);
        return true;
      }
    }
    const before = (node.nodeValue || '').slice(0, offset);
    const match = matchInline(before, typed);
    if (match) {
      applyInline(node, offset, match);
      return true;
    }
    return false;
  };

  // ---------------------------------------------------------------- state and commands

  const state = () => {
    const current = selection();
    const anchor = current.rangeCount ? current.anchorNode : null;
    const inside = inEditor(anchor);
    const link = inside ? closest(anchor, 'a[href]') : null;
    const align = ['Left', 'Center', 'Right', 'Full'].find((name) => document.queryCommandState(`justify${name}`)) || 'Left';
    return {
      bold: inside && document.queryCommandState('bold'),
      italic: inside && document.queryCommandState('italic'),
      underline: inside && document.queryCommandState('underline'),
      strike: inside && document.queryCommandState('strikeThrough'),
      ul: inside && document.queryCommandState('insertUnorderedList'),
      ol: inside && document.queryCommandState('insertOrderedList'),
      quote: inside && !!closest(anchor, 'blockquote'),
      code: inside && !!closest(anchor, 'span[style*="monospace"]'),
      align: align === 'Full' ? 'justify' : align.toLowerCase(),
      link: link ? link.getAttribute('href') : null,
      collapsed: current.rangeCount ? current.isCollapsed : true,
    };
  };

  const toggleQuote = () => {
    const current = selection();
    if (current.anchorNode && closest(current.anchorNode, 'blockquote')) {
      // Leaving the quote is outdenting: WebKit unwraps the blockquote and keeps the content.
      document.execCommand('outdent', false);
    } else {
      document.execCommand('formatBlock', false, 'blockquote');
    }
  };

  /** Format ▸ Quote Level ▸ Increase: quotes the block; inside a quote, nests one more level. */
  const increaseQuote = () => {
    const current = selection();
    if (current.anchorNode && closest(current.anchorNode, 'blockquote')) document.execCommand('indent', false);
    else document.execCommand('formatBlock', false, 'blockquote');
  };

  /** Format ▸ Quote Level ▸ Decrease: goes up one level; outside a quote it does nothing. */
  const decreaseQuote = () => {
    const current = selection();
    if (current.anchorNode && closest(current.anchorNode, 'blockquote')) document.execCommand('outdent', false);
  };

  const toggleCode = () => {
    const current = selection();
    const existing = current.anchorNode && closest(current.anchorNode, 'span[style*="monospace"]');
    if (existing) {
      const range = document.createRange();
      range.selectNode(existing);
      replaceRange(range, escapeHtml(existing.textContent || ''));
    } else if (!current.isCollapsed) {
      const text = escapeHtml(current.toString());
      document.execCommand('insertHTML', false, `<span style="font-family:monospace">${text}</span>`);
    }
  };

  const changeSize = (direction) => {
    // The current size comes from the nearest `<font size>`; without it the text is at normal size (3).
    // (`queryCommandValue('fontSize')` measures the CSS, and the 14 px body falls on "2".)
    const current = selection();
    const font = current.anchorNode && closest(current.anchorNode, 'font[size]');
    const raw = font ? Number.parseInt(font.getAttribute('size'), 10) : 3;
    const index = SIZE_STEPS.findIndex((step) => step >= raw);
    const next = Math.min(SIZE_STEPS.length - 1, Math.max(0, (index < 0 ? 1 : index) + direction));
    document.execCommand('fontSize', false, String(SIZE_STEPS[next]));
  };

  const setLink = (url) => {
    const href = window.gnSerializer.safeHref(url || '');
    if (!url) {
      document.execCommand('unlink', false);
    } else if (href) {
      const current = selection();
      if (current.isCollapsed) {
        document.execCommand('insertHTML', false, `<a href="${escapeHtml(href).replace(/"/g, '&quot;')}">${escapeHtml(url)}</a>`);
      } else {
        document.execCommand('createLink', false, href);
      }
    }
  };

  // ----- Format menu items that Mimestream has: dashed list, code block, style, baseline

  const toggleDashedList = () => {
    const anchor = selection().anchorNode;
    const dashed = (list) => !!list && list.style.listStyleType.replace(/['"]/g, '') === '- ';
    const existing = anchor && closest(anchor, 'ul');
    if (dashed(existing)) {
      // Leaving the dashed list is undoing the list (`insertUnorderedList` toggles).
      document.execCommand('insertUnorderedList', false);
      return;
    }
    if (!document.queryCommandState('insertUnorderedList')) document.execCommand('insertUnorderedList', false);
    const list = selection().anchorNode && closest(selection().anchorNode, 'ul');
    if (list) list.style.listStyleType = '"- "';
  };

  const codeBlockOf = (node) => {
    let current = node && (node.nodeType === Node.ELEMENT_NODE ? node : node.parentNode);
    while (current && current !== editor) {
      if (current.tagName === 'DIV' && /monospace/.test(current.getAttribute('style') || '')
        && /pre-wrap/.test(current.getAttribute('style') || '')) return current;
      current = current.parentNode;
    }
    return null;
  };

  const toggleCodeBlock = () => {
    const anchor = selection().anchorNode;
    if (!anchor) return;
    const existing = codeBlockOf(anchor);
    if (existing) {
      existing.style.removeProperty('font-family');
      existing.style.removeProperty('white-space');
      if (!existing.getAttribute('style')) existing.removeAttribute('style');
      return;
    }
    if (blockOf(anchor) === editor) document.execCommand('formatBlock', false, 'div');
    const block = blockOf(selection().anchorNode);
    if (block && block !== editor) {
      block.style.fontFamily = 'monospace';
      block.style.whiteSpace = 'pre-wrap';
    }
  };

  let copiedStyle = null;

  const copyStyle = () => {
    copiedStyle = {
      bold: document.queryCommandState('bold'),
      italic: document.queryCommandState('italic'),
      underline: document.queryCommandState('underline'),
      strike: document.queryCommandState('strikeThrough'),
      color: document.queryCommandValue('foreColor'),
    };
  };

  const pasteStyle = () => {
    if (!copiedStyle) return;
    const toggle = (command, wanted) => {
      if (document.queryCommandState(command) !== wanted) document.execCommand(command, false);
    };
    toggle('bold', copiedStyle.bold);
    toggle('italic', copiedStyle.italic);
    toggle('underline', copiedStyle.underline);
    toggle('strikeThrough', copiedStyle.strike);
    if (copiedStyle.color) document.execCommand('foreColor', false, copiedStyle.color);
  };

  const useDefaultBaseline = () => {
    if (document.queryCommandState('superscript')) document.execCommand('superscript', false);
    if (document.queryCommandState('subscript')) document.execCommand('subscript', false);
  };

  const SIMPLE = {
    dashedList: toggleDashedList,
    codeBlock: toggleCodeBlock,
    copyStyle,
    pasteStyle,
    superscript: () => document.execCommand('superscript', false),
    subscript: () => document.execCommand('subscript', false),
    baselineDefault: useDefaultBaseline,
    bold: () => document.execCommand('bold', false),
    italic: () => document.execCommand('italic', false),
    underline: () => document.execCommand('underline', false),
    strike: () => document.execCommand('strikeThrough', false),
    ul: () => document.execCommand('insertUnorderedList', false),
    ol: () => document.execCommand('insertOrderedList', false),
    alignLeft: () => document.execCommand('justifyLeft', false),
    alignCenter: () => document.execCommand('justifyCenter', false),
    alignRight: () => document.execCommand('justifyRight', false),
    alignJustify: () => document.execCommand('justifyFull', false),
    indent: () => document.execCommand('indent', false),
    outdent: () => document.execCommand('outdent', false),
    undo: () => document.execCommand('undo', false),
    redo: () => document.execCommand('redo', false),
    removeFormat: () => document.execCommand('removeFormat', false),
    quote: toggleQuote,
    quoteIncrease: increaseQuote,
    quoteDecrease: decreaseQuote,
    code: toggleCode,
    bigger: () => changeSize(1),
    smaller: () => changeSize(-1),
  };

  /** Runs the command `name` (from the Format menu, the toolbar or a test). Returns the state afterwards. */
  const exec = (name, argument) => {
    editor.focus();
    const before = editor.innerHTML;
    if (name === 'link') setLink(argument);
    else if (name === 'insertText') document.execCommand('insertText', false, String(argument));
    else if (name === 'insertHTML') document.execCommand('insertHTML', false, window.gnSerializer.body(String(argument)).replace(/^<br>$/, ''));
    else if (SIMPLE[name]) SIMPLE[name]();
    else return null;
    refresh();
    if (editor.innerHTML !== before) post({ type: 'change' });
    return state();
  };

  // ---------------------------------------------------------------- content

  let lastEmpty = null;
  let lastImageBytes = -1;

  /** The weight of the body's `data:` images (decoded bytes), for the "Message Size:" line and the limit. */
  const imageBytes = () => {
    let total = 0;
    for (const image of editor.querySelectorAll('img[src^="data:image/"]')) {
      const src = image.getAttribute('src') || '';
      const at = src.indexOf(';base64,');
      if (at < 0) continue;
      const payload = src.length - at - 8;
      total += Math.floor((payload * 3) / 4);
    }
    return total;
  };

  const isEmpty = () => window.gnSerializer.plainText(editor.innerHTML) === '' && !editor.querySelector('img');

  const refresh = () => {
    const empty = isEmpty();
    editor.classList.toggle('gn-empty', empty);
    if (empty !== lastEmpty) {
      lastEmpty = empty;
      post({ type: 'empty', empty });
    }
    post({ type: 'state', state: state() });
    const bytes = imageBytes();
    if (bytes !== lastImageBytes) {
      lastImageBytes = bytes;
      post({ type: 'images', bytes });
    }
  };

  const setContent = (html) => {
    // The HTML goes through the same filter as the output: a body restored from a draft runs nothing.
    editor.innerHTML = html ? window.gnSerializer.body(html).replace(/^<br>$/, '') : '';
    refresh();
  };

  const serialize = (options) => window.gnSerializer.serialize(editor.innerHTML, options || {});

  editor.addEventListener('input', (event) => {
    trySubstitute(event);
    refresh();
    // Every `input` is a user edit (the app's `setContent` does not fire `input`): the app schedules the draft.
    post({ type: 'change' });
  });

  document.addEventListener('selectionchange', () => {
    if (inEditor(selection().anchorNode)) post({ type: 'state', state: state() });
  });

  // Paste: only clean HTML (the same allow list) or plain text; nothing remote, no script.
  editor.addEventListener('paste', (event) => {
    const data = event.clipboardData;
    if (!data) return;
    // Pasted image (screenshot, a copied image): goes into the body as `data:`; the app weighs it through `images`.
    const files = [...(data.files || [])].filter((file) => /^image\/(png|jpeg|gif|webp)$/.test(file.type));
    if (files.length) {
      event.preventDefault();
      files.forEach((file) => {
        const reader = new FileReader();
        reader.onload = () => {
          if (typeof reader.result === 'string') document.execCommand('insertHTML', false, `<img src="${reader.result}">`);
          post({ type: 'change' });
        };
        reader.readAsDataURL(file);
      });
      return;
    }
    event.preventDefault();
    const html = data.getData('text/html');
    if (html) {
      const clean = window.gnSerializer.body(html).replace(/^<br>$/, '');
      document.execCommand('insertHTML', false, clean);
    } else {
      document.execCommand('insertText', false, data.getData('text/plain'));
    }
  });

  // The app decides what to drag in; drags from outside do not insert raw HTML.
  editor.addEventListener('drop', (event) => {
    if (event.dataTransfer && event.dataTransfer.getData('text/html')) {
      event.preventDefault();
      const clean = window.gnSerializer.body(event.dataTransfer.getData('text/html')).replace(/^<br>$/, '');
      document.execCommand('insertHTML', false, clean);
    }
  });

  // ---------------------------------------------------------------- signature

  const SIGNATURE_PREFIX = '<div><br></div><span class="gmail_signature_prefix">-- </span><br>';

  /** Removes the current signature from the body, with the "--" line and the space before it. */
  const removeSignature = () => {
    for (const block of [...editor.querySelectorAll('div.gmail_signature')]) {
      let before = block.previousSibling;
      if (before && before.nodeType === Node.ELEMENT_NODE && before.tagName === 'BR'
        && before.previousSibling && before.previousSibling.className === 'gmail_signature_prefix') {
        const prefix = before.previousSibling;
        const gap = prefix.previousSibling;
        before.remove();
        prefix.remove();
        if (gap && gap.nodeType === Node.ELEMENT_NODE && gap.tagName === 'DIV' && gap.textContent === '' && gap.children.length <= 1) gap.remove();
      }
      block.remove();
    }
  };

  /**
   * Replaces the body's signature. An empty `html` only removes. The signature goes before the quote (if `beforeQuote` and
   * there is a quote) or at the end of the body; with `dashes`, preceded by the "-- " line.
   */
  const setSignature = (html, dashes, beforeQuote) => {
    removeSignature();
    if (html) {
      const block = `<div dir="ltr" class="gmail_signature" data-smartmail="gmail_signature">${window.gnSerializer.clean(html)}</div>`;
      const holder = document.createElement('div');
      holder.innerHTML = (dashes ? SIGNATURE_PREFIX : '') + block;
      const quote = editor.querySelector('div.gmail_quote');
      let anchor = null;
      if (quote && beforeQuote) {
        anchor = quote;
        // The blank line before the quote stays after the signature.
        if (quote.previousSibling && quote.previousSibling.nodeType === Node.ELEMENT_NODE && quote.previousSibling.tagName === 'BR') anchor = quote.previousSibling;
      }
      while (holder.firstChild) editor.insertBefore(holder.firstChild, anchor);
    }
    refresh();
    post({ type: 'change' });
  };

  // ---------------------------------------------------------------- AI draft

  /**
   * What the AI writes goes in the user's part of the body: **above the signature and the quote**. A run is
   * `aiBegin` (a shimmering placeholder where the text will go, or the user's text dimmed in place when it is
   * being refined), pieces of text (`aiDraftChunk`) and then `aiDraftFinish` or `aiDraftCancel`. Text only: nothing the AI returns
   * becomes markup. Finished runs go in a history so the app can step back and forth (`aiUndo`, `aiRedo`).
   */

  /** The first node of the signature or the quote (with the "--" line and the space before them), or `null`. */
  const draftAnchor = () => {
    const quote = editor.querySelector('div.gmail_quote');
    let quoteAnchor = quote;
    if (quote && quote.previousSibling && quote.previousSibling.nodeType === Node.ELEMENT_NODE && quote.previousSibling.tagName === 'BR') {
      quoteAnchor = quote.previousSibling;
    }
    const signature = editor.querySelector('div.gmail_signature');
    let signatureAnchor = signature;
    if (signature) {
      const br = signature.previousSibling;
      const prefix = br && br.previousSibling;
      if (br && br.tagName === 'BR' && prefix && prefix.className === 'gmail_signature_prefix') {
        signatureAnchor = prefix;
        const gap = prefix.previousSibling;
        if (gap && gap.nodeType === Node.ELEMENT_NODE && gap.tagName === 'DIV' && gap.textContent === '') signatureAnchor = gap;
      }
    }
    if (quoteAnchor && signatureAnchor) {
      return quoteAnchor.compareDocumentPosition(signatureAnchor) & Node.DOCUMENT_POSITION_PRECEDING ? signatureAnchor : quoteAnchor;
    }
    return quoteAnchor || signatureAnchor || null;
  };

  /** The top-level nodes of the user's part: everything before the signature and the quote. */
  const bodyNodes = () => {
    const anchor = draftAnchor();
    const nodes = [];
    for (let node = editor.firstChild; node && node !== anchor; node = node.nextSibling) nodes.push(node);
    return nodes;
  };

  const isBlankNode = (node) => {
    if (node.nodeType === Node.TEXT_NODE) return node.nodeValue.trim() === '';
    if (node.nodeType !== Node.ELEMENT_NODE) return true;
    if (node.hasAttribute('data-gn-ai-pending')) return true;
    return !node.querySelector('img') && node.textContent.replace(/\u00a0/g, ' ').trim() === '';
  };

  /** Plain text with line breaks, as the model should read it. */
  const textOf = (nodes) => {
    let out = '';
    const walk = (node) => {
      if (node.nodeType === Node.TEXT_NODE) { out += node.nodeValue.replace(/\u00a0/g, ' '); return; }
      if (node.nodeType !== Node.ELEMENT_NODE || node.hasAttribute('data-gn-ai-pending')) return;
      if (node.tagName === 'BR') { out += '\n'; return; }
      const block = /^(DIV|P|LI|BLOCKQUOTE|UL|OL|H[1-6])$/.test(node.tagName);
      if (block && out && !out.endsWith('\n')) out += '\n';
      node.childNodes.forEach(walk);
      if (block && !out.endsWith('\n')) out += '\n';
    };
    nodes.forEach(walk);
    return out.replace(/\n{3,}/g, '\n\n').replace(/^\n+|\n+$/g, '');
  };

  const htmlOf = (nodes) => {
    const holder = document.createElement('div');
    nodes.forEach((node) => holder.appendChild(node.cloneNode(true)));
    return holder.innerHTML;
  };

  const userText = () => textOf(bodyNodes());

  const undim = (node) => {
    if (node.nodeType !== Node.ELEMENT_NODE) return;
    node.classList.remove('gn-ai-dim');
    if (!node.getAttribute('class')) node.removeAttribute('class');
  };

  let ai = null; // the run in progress
  const aiHistory = []; // { before, after }: the html of the region before and after each finished run
  let aiCursor = 0;
  // Where the history's text sits now: the lines it occupies and the node that follows them.
  const aiRegion = { rows: [], next: null };

  const renderDraft = () => {
    ai.block.replaceChildren();
    ai.text.split('\n').forEach((line, index, lines) => {
      if (line) ai.block.appendChild(document.createTextNode(line));
      if (index < lines.length - 1) ai.block.appendChild(document.createElement('br'));
    });
  };

  /**
   * Starts a run and returns the text being refined ('' for a new draft). A new draft goes before the last blank line of
   * the body (the gap before the quote or signature); a refinement replaces the user's text from its first to its last line.
   */
  const aiBegin = (refine) => {
    aiDraftCancel();
    const nodes = bodyNodes();
    const run = { refine: false, orig: [], block: null, pending: null, text: '' };
    if (refine) {
      const filled = nodes.filter((node) => !isBlankNode(node));
      if (filled.length) {
        const first = nodes.indexOf(filled[0]);
        const last = nodes.indexOf(filled[filled.length - 1]);
        run.orig = nodes.slice(first, last + 1);
        run.refine = true;
        run.orig.forEach((node) => { if (node.nodeType === Node.ELEMENT_NODE) node.classList.add('gn-ai-dim'); });
        // A bare text node cannot be dimmed: wrap it.
        run.orig = run.orig.map((node) => {
          if (node.nodeType !== Node.TEXT_NODE) return node;
          const wrapper = document.createElement('div');
          wrapper.className = 'gn-ai-dim';
          node.replaceWith(wrapper);
          wrapper.appendChild(node);
          return wrapper;
        });
      }
    }
    if (!run.refine) {
      const placeholder = document.createElement('div');
      placeholder.setAttribute('data-gn-ai-pending', '1');
      placeholder.setAttribute('contenteditable', 'false');
      placeholder.setAttribute('aria-hidden', 'true');
      for (let index = 0; index < 3; index++) placeholder.appendChild(document.createElement('i'));
      const last = nodes[nodes.length - 1];
      editor.insertBefore(placeholder, last && isBlankNode(last) ? last : draftAnchor());
      run.pending = placeholder;
    }
    ai = run;
    return run.refine ? textOf(run.orig) : '';
  };

  const aiDraftChunk = (chunk) => {
    if (!ai) aiBegin(false);
    if (!ai.block) {
      ai.block = document.createElement('div');
      ai.block.setAttribute('data-gn-ai', '1');
      if (ai.refine) {
        ai.orig[0].before(ai.block);
        ai.orig.forEach((node) => { undim(node); node.remove(); });
      } else {
        ai.pending.replaceWith(ai.block);
        ai.pending = null;
      }
    }
    ai.text += String(chunk).replace(/\r\n?/g, '\n');
    renderDraft();
  };

  /** Ends the run; true when text was inserted. */
  const aiDraftFinish = () => {
    if (!ai) return false;
    const run = ai;
    const text = run.text.replace(/^\n+|\n+$/g, '');
    if (!run.block || !text) {
      aiDraftCancel();
      return false;
    }
    ai = null;
    const fragment = document.createDocumentFragment();
    const rows = [];
    text.split('\n').forEach((line) => {
      const row = document.createElement('div');
      if (line) row.appendChild(document.createTextNode(line));
      else row.appendChild(document.createElement('br'));
      fragment.appendChild(row);
      rows.push(row);
    });
    const entry = { before: htmlOf(run.orig), after: htmlOf(rows) };
    aiRegion.next = run.block.nextSibling;
    aiRegion.rows = rows;
    run.block.replaceWith(fragment);
    // A short fade for text that arrived all at once (providers that do not stream).
    rows.forEach((row) => {
      row.classList.add('gn-ai-in');
      const clean = () => { row.classList.remove('gn-ai-in'); if (!row.getAttribute('class')) row.removeAttribute('class'); };
      row.addEventListener('animationend', clean, { once: true });
      setTimeout(clean, 600);
    });
    aiHistory.length = aiCursor;
    aiHistory.push(entry);
    aiCursor = aiHistory.length;
    refresh();
    post({ type: 'change' });
    return true;
  };

  /** Ends the run keeping nothing: the placeholder goes and the text it replaced comes back. */
  const aiDraftCancel = () => {
    if (!ai) return;
    const run = ai;
    ai = null;
    if (run.pending) run.pending.remove();
    if (run.block && run.block.isConnected) {
      if (run.refine) run.orig.forEach((node) => run.block.before(node));
      run.block.remove();
    }
    run.orig.forEach(undim);
    refresh();
  };

  /** Puts `html` where the history's lines are (the app's own earlier output, not outside markup). */
  const swapRows = (html) => {
    const live = aiRegion.rows.filter((row) => row.isConnected && row.parentNode === editor);
    if (live.length !== aiRegion.rows.length) return false;
    const last = aiRegion.rows[aiRegion.rows.length - 1];
    const next = last ? last.nextSibling : (aiRegion.next && aiRegion.next.isConnected ? aiRegion.next : draftAnchor());
    const holder = document.createElement('div');
    holder.innerHTML = html;
    const fresh = [...holder.childNodes];
    aiRegion.rows.forEach((row) => row.remove());
    const fragment = document.createDocumentFragment();
    fresh.forEach((node) => fragment.appendChild(node));
    editor.insertBefore(fragment, next);
    aiRegion.rows = fresh;
    aiRegion.next = next;
    refresh();
    post({ type: 'change' });
    return true;
  };

  const aiStep = (direction) => {
    if (ai) return false;
    const index = direction < 0 ? aiCursor - 1 : aiCursor;
    const entry = aiHistory[index];
    if (!entry) return false;
    if (!swapRows(direction < 0 ? entry.before : entry.after)) {
      aiHistory.length = 0;
      aiCursor = 0;
      return false;
    }
    aiCursor += direction;
    return true;
  };

  /** "/" in an empty body and ⌘J ask the app for the AI bar. */
  editor.addEventListener('keydown', (event) => {
    if (event.metaKey && !event.shiftKey && !event.altKey && !event.ctrlKey && event.key.toLowerCase() === 'j') {
      event.preventDefault();
      post({ type: 'aiBar' });
      return;
    }
    if (event.key !== '/' || event.metaKey || event.ctrlKey || event.altKey || event.isComposing) return;
    const current = selection();
    const anchor = current.anchorNode;
    if (!current.isCollapsed || !inEditor(anchor) || anchor.parentElement.closest('.gmail_quote, .gmail_signature')) return;
    if (userText() !== '') return;
    event.preventDefault();
    post({ type: 'aiBar' });
  });

  document.execCommand('defaultParagraphSeparator', false, 'div');
  document.execCommand('styleWithCSS', false, false);

  window.gnComposer = {
    exec,
    state,
    serialize,
    setContent,
    setSignature,
    aiBegin,
    aiDraftChunk,
    aiDraftFinish,
    aiDraftCancel,
    aiUndo: () => aiStep(-1),
    aiRedo: () => aiStep(1),
    userText,
    isEmpty,
    plainText: () => window.gnSerializer.plainText(editor.innerHTML),
    html: () => editor.innerHTML,
    focus: () => editor.focus(),
    /** Focus at the start of the body, with the cursor before everything (a reply opens like this). */
    focusStart: () => {
      editor.focus();
      const range = document.createRange();
      range.setStart(editor, 0);
      range.collapse(true);
      const current = selection();
      current.removeAllRanges();
      current.addRange(range);
      refresh();
    },
    rules: { matchInline, matchBlock },
  };
  refresh();
  post({ type: 'ready' });
})();

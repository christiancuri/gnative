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

  // ---------------------------------------------------------------- AI draft (P8-02)

  /**
   * The draft the AI writes goes into its own block, **above the signature and the quote** (after what the
   * user already typed). The text arrives in pieces; when it ends, the block becomes one `div` per line, like typed
   * text. Text only: nothing the AI returns becomes markup.
   */
  let aiBlock = null;
  let aiText = '';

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

  const renderDraft = () => {
    if (!aiBlock) return;
    aiBlock.replaceChildren();
    aiText.split('\n').forEach((line, index, lines) => {
      if (line) aiBlock.appendChild(document.createTextNode(line));
      if (index < lines.length - 1) aiBlock.appendChild(document.createElement('br'));
    });
  };

  // The last finished draft (the lines and the text): "Ask for changes…" rewrites it in the same place.
  let aiLastRows = [];
  let aiLastText = '';
  let aiReplace = false;

  const liveRows = () => aiLastRows.filter((row) => row.isConnected && row.parentNode === editor);

  const aiDraftChunk = (chunk) => {
    if (!aiBlock || !aiBlock.isConnected) {
      aiBlock = document.createElement('div');
      aiBlock.setAttribute('data-gn-ai', '1');
      aiText = '';
      const rows = aiReplace ? liveRows() : [];
      aiReplace = false;
      if (rows.length) {
        editor.insertBefore(aiBlock, rows[0]);
        rows.forEach((row) => row.remove());
      } else {
        editor.insertBefore(aiBlock, draftAnchor());
      }
      aiLastRows = [];
      aiLastText = '';
    }
    aiText += String(chunk).replace(/\r\n?/g, '\n');
    renderDraft();
  };

  const aiDraftFinish = () => {
    if (!aiBlock) return;
    const block = aiBlock;
    aiBlock = null;
    if (!block.isConnected) return;
    const text = aiText.replace(/^\n+|\n+$/g, '');
    const fragment = document.createDocumentFragment();
    const rows = [];
    if (text) {
      text.split('\n').forEach((line) => {
        const row = document.createElement('div');
        if (line) row.appendChild(document.createTextNode(line));
        else row.appendChild(document.createElement('br'));
        fragment.appendChild(row);
        rows.push(row);
      });
    }
    block.replaceWith(fragment);
    aiLastRows = rows;
    aiLastText = text;
    aiText = '';
    refresh();
    post({ type: 'change' });
  };

  // "Ask for changes…": returns the text of the last draft (if it is still in the body) and marks that the next
  // draft replaces it. With no draft in the body it returns '' and nothing is replaced.
  const aiDraftBeginRevision = () => {
    if (!liveRows().length) {
      aiReplace = false;
      return '';
    }
    aiReplace = true;
    return aiLastText;
  };

  const aiDraftCancel = () => {
    aiReplace = false;
    if (aiBlock && aiBlock.isConnected) aiBlock.remove();
    aiBlock = null;
    aiText = '';
    refresh();
  };

  document.execCommand('defaultParagraphSeparator', false, 'div');
  document.execCommand('styleWithCSS', false, false);

  window.gnComposer = {
    exec,
    state,
    serialize,
    setContent,
    setSignature,
    aiDraftChunk,
    aiDraftFinish,
    aiDraftCancel,
    aiDraftBeginRevision,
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

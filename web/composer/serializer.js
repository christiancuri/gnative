/*
 * Composer serializer for Gmail-format HTML (original work, based on the format that
 * Gmail generates: <div dir="ltr">, gmail_quote, gmail_attr, gmail_signature, inline styles).
 *
 * It does not depend on the editor: it receives HTML (from the editor, the signature, the quoted message), parses it into a
 * <template> (inert: nothing loads, nothing runs) and rewrites only what is on the allow list.
 * Runs in the app's isolated world (WKContentWorld); exposes `window.gnSerializer`.
 */
(() => {
  'use strict';

  if (window.gnSerializer) return;

  const QUOTE_STYLE = 'margin:0px 0px 0px 0.8ex;border-left:1px solid rgb(204,204,204);padding-left:1ex';
  const SIGNATURE_DIV = '<div dir="ltr" class="gmail_signature" data-smartmail="gmail_signature">';

  // Tags dropped together with their content: they never become text in the body.
  const DROP_WITH_CONTENT = new Set([
    'script', 'style', 'iframe', 'frame', 'frameset', 'object', 'embed', 'applet', 'form', 'input',
    'button', 'select', 'textarea', 'link', 'meta', 'base', 'svg', 'math', 'template', 'noscript',
    'title', 'head', 'audio', 'video', 'canvas',
  ]);
  const RENAMED = { strong: 'b', em: 'i', ins: 'u', s: 'strike', del: 'strike' };
  // What the editor produces ("body" mode) and what the quoted message may carry ("quote" mode).
  const BODY_TAGS = new Set(['b', 'strong', 'sub', 'sup', 'i', 'u', 'strike', 'a', 'ul', 'ol', 'li', 'blockquote', 'div', 'br', 'img', 'span']);
  const QUOTE_TAGS = new Set([
    ...BODY_TAGS, 'p', 'pre', 'code', 'hr', 'table', 'thead', 'tbody', 'tfoot', 'tr', 'td', 'th',
    'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'sub', 'sup', 'center',
  ]);
  const VOID_TAGS = new Set(['br', 'img', 'hr']);

  // Allowed styles: property -> value validator (value already lower-cased).
  const FONT_SIZES = /^(xx-small|x-small|small|medium|large|x-large|xx-large|xxx-large|\d+(\.\d+)?(px|pt|em|%))$/;
  const COLORS = /^(#[0-9a-f]{3,8}|rgba?\([\d\s.,%]+\)|[a-z]{3,20})$/;
  const BODY_STYLES = {
    'text-align': (v) => /^(left|right|center|justify)$/.test(v),
    'font-size': (v) => FONT_SIZES.test(v),
    'font-family': (v) => v === 'monospace',
    color: (v) => COLORS.test(v),
    // The code block and the dashed list from the Format menu.
    'white-space': (v) => v === 'pre-wrap',
    'list-style-type': (v) => /^(disc|circle|square|decimal|"- "|'- ')$/.test(v),
  };
  const QUOTE_STYLES = {
    ...BODY_STYLES,
    'font-family': (v) => !/[(){};<>\\]|url|expression/.test(v) && v.length <= 120,
    'font-weight': (v) => /^(normal|bold|bolder|lighter|[1-9]00)$/.test(v),
    'font-style': (v) => /^(normal|italic|oblique)$/.test(v),
    'text-decoration': (v) => /^(none|underline|line-through)$/.test(v),
    // `transparent` says nothing (and it is what the CSS parser returns for the `background: url(...)` shorthand).
    'background-color': (v) => v !== 'transparent' && COLORS.test(v),
    'vertical-align': (v) => /^(top|middle|bottom|baseline)$/.test(v),
    width: (v) => /^\d+(\.\d+)?(px|%)$/.test(v),
    height: (v) => /^\d+(\.\d+)?(px|%)$/.test(v),
    padding: (v) => /^[\d.\s]+(px|em)?(\s[\d.]+(px|em)?){0,3}$/.test(v),
    margin: (v) => /^[\d.\s]+(px|em)?(\s[\d.]+(px|em)?){0,3}$/.test(v),
    'border-collapse': (v) => /^(collapse|separate)$/.test(v),
  };

  const escapeText = (text) => text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/ /g, '&nbsp;');
  const escapeAttr = (text) => text.replace(/&/g, '&amp;').replace(/"/g, '&quot;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

  const parse = (html) => {
    const template = document.createElement('template');
    template.innerHTML = html;
    return template.content;
  };

  /** Allowed link schemes. No `javascript:` or `data:` in links. */
  const safeHref = (href) => {
    const value = (href || '').trim();
    return /^(https?:|mailto:|tel:)/i.test(value) ? value : null;
  };

  /** Image `src`: only `data:image/*` and `cid:` (never remote: tracker and IP leak). */
  const safeImageSrc = (src) => {
    const value = (src || '').trim();
    return /^(data:image\/(png|jpe?g|gif|webp);base64,[a-z0-9+/=\s]+|cid:[^\s"'<>]+)$/i.test(value) ? value : null;
  };

  // Gmail-format classes that survive serialization (Gmail and gn-mime use them to find the
  // quote and the signature). Any other class is dropped.
  const GMAIL_CLASSES = new Set([
    'gmail_quote', 'gmail_quote_container', 'gmail_attr', 'gmail_signature', 'gmail_signature_prefix',
    'gmail_sendername',
  ]);

  const gmailClasses = (element) =>
    (element.getAttribute('class') || '').split(/\s+/).filter((name) => GMAIL_CLASSES.has(name));

  /** The `class`, `dir` and `data-smartmail` attributes allowed on `div`, `span`, `b`. */
  const gmailAttributes = (element, classes) => {
    let out = '';
    const dir = (element.getAttribute('dir') || '').toLowerCase();
    const dirAttr = /^(ltr|rtl|auto)$/.test(dir) ? ` dir="${dir}"` : '';
    const classAttr = classes.length ? ` class="${classes.join(' ')}"` : '';
    // Gmail's order: `dir` before `class` on div and span; `class` before `dir` on the sender name.
    out += element.tagName === 'STRONG' ? classAttr + dirAttr : dirAttr + classAttr;
    if (classes.includes('gmail_signature')) out += ' data-smartmail="gmail_signature"';
    return out;
  };

  const styleOf = (element, allowed) => {
    const declarations = [];
    const style = element.style;
    for (let index = 0; style && index < style.length; index++) {
      const property = style[index];
      const validate = allowed[property];
      if (!validate) continue;
      const value = style.getPropertyValue(property).trim().toLowerCase();
      if (validate(value)) declarations.push(`${property}:${value}`);
    }
    // `white-space` is a shorthand: WebKit only lists the parts (`white-space-collapse`, `text-wrap-mode`).
    if (style && allowed['white-space'] && !declarations.some((entry) => entry.startsWith('white-space:'))) {
      const value = style.getPropertyValue('white-space').trim().toLowerCase();
      if (value && allowed['white-space'](value)) declarations.push(`white-space:${value}`);
    }
    return declarations.join(';');
  };

  const isPlainDiv = (node) =>
    node.nodeType === Node.ELEMENT_NODE && node.tagName.toLowerCase() === 'div'
    && !node.getAttribute('style') && !node.getAttribute('class') && !node.getAttribute('align');

  /** Converts `<font size|color>` (from `execCommand('fontSize')`) and `align=` into inline style. */
  const legacyStyle = (element) => {
    const parts = [];
    if (element.tagName.toLowerCase() === 'font') {
      const size = { 1: 'x-small', 2: 'small', 4: 'large', 5: 'x-large', 6: 'xx-large', 7: 'xxx-large' }[element.getAttribute('size')];
      if (size) parts.push(`font-size:${size}`);
      const color = (element.getAttribute('color') || '').toLowerCase();
      if (COLORS.test(color)) parts.push(`color:${color}`);
    }
    const align = (element.getAttribute('align') || '').toLowerCase();
    if (/^(left|right|center|justify)$/.test(align)) parts.push(`text-align:${align}`);
    return parts;
  };

  /** Serializes the children of `parent`. `mode` is "body" or "quote". */
  const children = (parent, mode) => {
    let out = '';
    for (const node of parent.childNodes) out += one(node, mode);
    return out;
  };

  const one = (node, mode) => {
    if (node.nodeType === Node.TEXT_NODE) return escapeText(node.nodeValue);
    if (node.nodeType !== Node.ELEMENT_NODE) return '';
    // The AI's shimmering placeholder is never part of a message.
    if (node.hasAttribute('data-gn-ai-pending')) return '';
    let tag = node.tagName.toLowerCase();
    if (DROP_WITH_CONTENT.has(tag)) return '';
    // The sender name in a forward's header stays as Gmail writes it (`<strong class="gmail_sendername">`).
    const sender = tag === 'strong' && node.classList.contains('gmail_sendername');
    if (!sender) tag = RENAMED[tag] || tag;
    const allowedTags = mode === 'quote' ? QUOTE_TAGS : BODY_TAGS;
    const allowedStyles = mode === 'quote' ? QUOTE_STYLES : BODY_STYLES;

    // `<font>`, `<p>` and `<center>` become a span/div with style; the editor's `<code>` becomes a monospace span.
    const extra = legacyStyle(node);
    if (tag === 'font') tag = 'span';
    if (tag === 'center') { tag = 'div'; extra.push('text-align:center'); }
    if (tag === 'code' && mode === 'body') { tag = 'span'; extra.push('font-family:monospace'); }
    if (tag === 'p' && mode === 'body') tag = 'div';
    if (!allowedTags.has(tag)) return children(node, mode);

    // Inside Gmail's quote the wider set of tags and styles applies (a quoted message may carry
    // tables), even when the caller's `mode` is the body's.
    const classes = gmailClasses(node);
    const childMode = mode === 'quote' || classes.includes('gmail_quote') ? 'quote' : mode;
    const inline = styleOf(node, allowedStyles);
    const style = [...new Set([...(inline ? inline.split(';') : []), ...extra])].join(';');

    if (tag === 'br') return '<br>';
    if (tag === 'hr') return '<hr>';
    if (tag === 'img') {
      const src = safeImageSrc(node.getAttribute('src'));
      if (!src) return '';
      const alt = node.getAttribute('alt');
      return `<img src="${escapeAttr(src)}"${alt ? ` alt="${escapeAttr(alt)}"` : ''}${style ? ` style="${escapeAttr(style)}"` : ''}>`;
    }
    if (tag === 'a') {
      const href = safeHref(node.getAttribute('href'));
      const inner = children(node, childMode);
      return href ? `<a href="${escapeAttr(href)}" target="_blank">${inner}</a>` : inner;
    }
    if (tag === 'blockquote') {
      // The editor's quote button and the reply quote look the same as Gmail's.
      return `<blockquote class="gmail_quote" style="${QUOTE_STYLE}">${children(node, childMode)}</blockquote>`;
    }
    if (tag === 'ol') {
      const start = Number.parseInt(node.getAttribute('start') || '', 10);
      return `<ol${Number.isFinite(start) && start > 1 ? ` start="${start}"` : ''}>${children(node, childMode)}</ol>`;
    }
    if (tag === 'td' || tag === 'th') {
      const span = ['colspan', 'rowspan']
        .map((name) => ({ name, value: Number.parseInt(node.getAttribute(name) || '', 10) }))
        .filter(({ value }) => Number.isFinite(value) && value > 1 && value < 100)
        .map(({ name, value }) => ` ${name}="${value}"`)
        .join('');
      return `<${tag}${span}${style ? ` style="${escapeAttr(style)}"` : ''}>${children(node, childMode)}</${tag}>`;
    }
    // Gmail-format `class`, `dir` and `data-smartmail` only on div, span and b (the ones it uses).
    const gmail = ['div', 'span', 'b', 'strong'].includes(tag) ? gmailAttributes(node, classes) : '';
    // A <span> without style (the normal-size `<font size="3">`) says nothing: it goes away, the content stays.
    if (tag === 'span' && !style && !gmail) return children(node, childMode);
    const attributes = `${gmail}${style ? ` style="${escapeAttr(style)}"` : ''}`;
    if (VOID_TAGS.has(tag)) return `<${tag}${attributes}>`;
    return `<${tag}${attributes}>${children(node, childMode)}</${tag}>`;
  };

  /** WebKit opens one `<blockquote>` per line when Enter is pressed in a quote; Gmail has a single one. */
  const mergeQuotes = (root) => {
    for (const quote of [...root.querySelectorAll('blockquote')]) {
      const previous = quote.previousSibling;
      if (previous && previous.nodeType === Node.ELEMENT_NODE && previous.tagName === 'BLOCKQUOTE') {
        while (quote.firstChild) previous.appendChild(quote.firstChild);
        quote.remove();
      }
    }
  };

  /**
   * The editor body: the first line stays loose inside the `<div dir="ltr">` and the others go in `<div>`s,
   * as Gmail does. An empty first line becomes `<br>`.
   */
  const body = (html) => {
    const fragment = parse(html);
    mergeQuotes(fragment);
    const nodes = [...fragment.childNodes];
    let out = '';
    nodes.forEach((node, index) => {
      if (index === 0 && isPlainDiv(node)) {
        const inner = children(node, 'body');
        out += inner === '' ? '<br>' : inner;
      } else {
        out += one(node, 'body');
      }
    });
    return out.trim() === '' ? '<br>' : out;
  };

  const signature = (html) => `<br clear="all"><div><br></div><span class="gmail_signature_prefix">-- </span><br>${SIGNATURE_DIV}${children(parse(html), 'quote')}</div>`;

  /**
   * Reply: `<div class="gmail_quote">` with the attribution ("On … wrote:") and the message in a blockquote.
   * Forward: the "Forwarded message" header and the message without a blockquote.
   */
  const quote = ({ kind = 'reply', attribution = '', headers = [], html = '' }) => {
    const content = children(parse(html), 'quote');
    if (kind === 'forward') {
      const lines = ['---------- Forwarded message ---------', ...headers].map(escapeText).join('<br>');
      return `<br><div class="gmail_quote gmail_quote_container"><div dir="ltr" class="gmail_attr">${lines}<br></div><br><br>${content}</div>`;
    }
    return `<br><div class="gmail_quote gmail_quote_container"><div dir="ltr" class="gmail_attr">${escapeText(attribution)}<br></div><blockquote class="gmail_quote" style="${QUOTE_STYLE}">${content}</blockquote></div>`;
  };

  /**
   * The final HTML. `options`: `{ signature?: html, signatureAfterQuote?: bool, quote?: {...} }`.
   * With the signature before the quote (the default), it sits inside the `<div dir="ltr">`.
   */
  const serialize = (editorHtml, options = {}) => {
    const sig = options.signature ? signature(options.signature) : '';
    const optionQuote = options.quote ? quote(options.quote) : '';
    // The quote already in the editor (a reply or a forward): from `div.gmail_quote` onwards
    // it stays outside the body's `<div dir="ltr">` as Gmail does (the `<br>` before it goes along).
    const fragment = parse(editorHtml);
    mergeQuotes(fragment);
    const nodes = [...fragment.childNodes];
    let cut = nodes.findIndex((node) => node.nodeType === Node.ELEMENT_NODE
      && node.tagName === 'DIV' && node.classList.contains('gmail_quote'));
    let inlineQuote = '';
    let head = editorHtml;
    if (cut >= 0) {
      if (cut > 0 && nodes[cut - 1].nodeType === Node.ELEMENT_NODE && nodes[cut - 1].tagName === 'BR') cut -= 1;
      const holder = document.createElement('div');
      nodes.slice(0, cut).forEach((node) => holder.appendChild(node.cloneNode(true)));
      head = holder.innerHTML;
      inlineQuote = nodes.slice(cut).map((node) => one(node, 'body')).join('');
    }
    const quoted = optionQuote || inlineQuote;
    const sigBefore = options.signatureAfterQuote ? '' : sig;
    const sigAfter = options.signatureAfterQuote && quoted ? `<div dir="ltr">${sig}</div>` : '';
    const sigOnly = options.signatureAfterQuote && !quoted ? sig : '';
    return `<div dir="ltr">${body(head)}${sigBefore}${sigOnly}</div>${quoted}${sigAfter}`;
  };

  /** Plain text of the body (text/plain alternative and the "empty message" test). */
  const plainText = (editorHtml) => {
    const fragment = parse(editorHtml);
    return (fragment.textContent || '').replace(/ /g, ' ').trim();
  };

  /** Outside HTML (an account's signature) filtered with the quoted-content list, without a frame. */
  const clean = (html) => children(parse(html), 'quote');

  window.gnSerializer = { serialize, body, quote, signature, plainText, safeHref, clean };
})();

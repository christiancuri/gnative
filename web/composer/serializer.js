/*
 * Serializador do compositor para o HTML no formato do Gmail (autoria própria, a partir do formato que
 * o Gmail gera: <div dir="ltr">, gmail_quote, gmail_attr, gmail_signature, estilos inline).
 *
 * Não depende do editor: recebe HTML (do editor, da assinatura, da mensagem citada), parseia num
 * <template> (inerte: nada carrega, nada executa) e reescreve só o que está na lista de permitidos.
 * Roda no mundo isolado do app (WKContentWorld); expõe `window.gnSerializer`.
 */
(() => {
  'use strict';

  if (window.gnSerializer) return;

  const QUOTE_STYLE = 'margin:0px 0px 0px 0.8ex;border-left:1px solid rgb(204,204,204);padding-left:1ex';
  const SIGNATURE_DIV = '<div dir="ltr" class="gmail_signature" data-smartmail="gmail_signature">';

  // Tags que somem com o conteúdo: nunca viram texto no corpo.
  const DROP_WITH_CONTENT = new Set([
    'script', 'style', 'iframe', 'frame', 'frameset', 'object', 'embed', 'applet', 'form', 'input',
    'button', 'select', 'textarea', 'link', 'meta', 'base', 'svg', 'math', 'template', 'noscript',
    'title', 'head', 'audio', 'video', 'canvas',
  ]);
  const RENAMED = { strong: 'b', em: 'i', ins: 'u', s: 'strike', del: 'strike' };
  // O que o editor produz (modo "body") e o que a mensagem citada pode trazer (modo "quote").
  const BODY_TAGS = new Set(['b', 'strong', 'sub', 'sup', 'i', 'u', 'strike', 'a', 'ul', 'ol', 'li', 'blockquote', 'div', 'br', 'img', 'span']);
  const QUOTE_TAGS = new Set([
    ...BODY_TAGS, 'p', 'pre', 'code', 'hr', 'table', 'thead', 'tbody', 'tfoot', 'tr', 'td', 'th',
    'h1', 'h2', 'h3', 'h4', 'h5', 'h6', 'sub', 'sup', 'center',
  ]);
  const VOID_TAGS = new Set(['br', 'img', 'hr']);

  // Estilos permitidos: propriedade -> validador do valor (já em minúsculas).
  const FONT_SIZES = /^(xx-small|x-small|small|medium|large|x-large|xx-large|xxx-large|\d+(\.\d+)?(px|pt|em|%))$/;
  const COLORS = /^(#[0-9a-f]{3,8}|rgba?\([\d\s.,%]+\)|[a-z]{3,20})$/;
  const BODY_STYLES = {
    'text-align': (v) => /^(left|right|center|justify)$/.test(v),
    'font-size': (v) => FONT_SIZES.test(v),
    'font-family': (v) => v === 'monospace',
    color: (v) => COLORS.test(v),
    // O bloco de código e a lista com traço do menu Format.
    'white-space': (v) => v === 'pre-wrap',
    'list-style-type': (v) => /^(disc|circle|square|decimal|"- "|'- ')$/.test(v),
  };
  const QUOTE_STYLES = {
    ...BODY_STYLES,
    'font-family': (v) => !/[(){};<>\\]|url|expression/.test(v) && v.length <= 120,
    'font-weight': (v) => /^(normal|bold|bolder|lighter|[1-9]00)$/.test(v),
    'font-style': (v) => /^(normal|italic|oblique)$/.test(v),
    'text-decoration': (v) => /^(none|underline|line-through)$/.test(v),
    // `transparent` não diz nada (e é o que o parser de CSS devolve para o atalho `background: url(...)`).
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

  /** Esquemas de link permitidos. Nada de `javascript:` nem `data:` em links. */
  const safeHref = (href) => {
    const value = (href || '').trim();
    return /^(https?:|mailto:|tel:)/i.test(value) ? value : null;
  };

  /** `src` de imagem: só `data:image/*` e `cid:` (nunca remoto: rastreador e vazamento do IP). */
  const safeImageSrc = (src) => {
    const value = (src || '').trim();
    return /^(data:image\/(png|jpe?g|gif|webp);base64,[a-z0-9+/=\s]+|cid:[^\s"'<>]+)$/i.test(value) ? value : null;
  };

  // Classes do formato do Gmail que sobrevivem à serialização (o Gmail e o gn-mime as usam para achar a
  // citação e a assinatura). Qualquer outra classe some.
  const GMAIL_CLASSES = new Set([
    'gmail_quote', 'gmail_quote_container', 'gmail_attr', 'gmail_signature', 'gmail_signature_prefix',
    'gmail_sendername',
  ]);

  const gmailClasses = (element) =>
    (element.getAttribute('class') || '').split(/\s+/).filter((name) => GMAIL_CLASSES.has(name));

  /** Os atributos `class`, `dir` e `data-smartmail` permitidos de `div`, `span`, `b`. */
  const gmailAttributes = (element, classes) => {
    let out = '';
    const dir = (element.getAttribute('dir') || '').toLowerCase();
    const dirAttr = /^(ltr|rtl|auto)$/.test(dir) ? ` dir="${dir}"` : '';
    const classAttr = classes.length ? ` class="${classes.join(' ')}"` : '';
    // A ordem do Gmail: `dir` antes de `class` nos div e span; `class` antes de `dir` no nome do remetente.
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
    // `white-space` é um atalho: o WebKit só lista as partes (`white-space-collapse`, `text-wrap-mode`).
    if (style && allowed['white-space'] && !declarations.some((entry) => entry.startsWith('white-space:'))) {
      const value = style.getPropertyValue('white-space').trim().toLowerCase();
      if (value && allowed['white-space'](value)) declarations.push(`white-space:${value}`);
    }
    return declarations.join(';');
  };

  const isPlainDiv = (node) =>
    node.nodeType === Node.ELEMENT_NODE && node.tagName.toLowerCase() === 'div'
    && !node.getAttribute('style') && !node.getAttribute('class') && !node.getAttribute('align');

  /** Converte `<font size|color>` (do `execCommand('fontSize')`) e `align=` em estilo inline. */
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

  /** Serializa os filhos de `parent`. `mode` é "body" ou "quote". */
  const children = (parent, mode) => {
    let out = '';
    for (const node of parent.childNodes) out += one(node, mode);
    return out;
  };

  const one = (node, mode) => {
    if (node.nodeType === Node.TEXT_NODE) return escapeText(node.nodeValue);
    if (node.nodeType !== Node.ELEMENT_NODE) return '';
    let tag = node.tagName.toLowerCase();
    if (DROP_WITH_CONTENT.has(tag)) return '';
    // O nome do remetente do cabeçalho de um encaminhamento fica como o Gmail o escreve (`<strong class="gmail_sendername">`).
    const sender = tag === 'strong' && node.classList.contains('gmail_sendername');
    if (!sender) tag = RENAMED[tag] || tag;
    const allowedTags = mode === 'quote' ? QUOTE_TAGS : BODY_TAGS;
    const allowedStyles = mode === 'quote' ? QUOTE_STYLES : BODY_STYLES;

    // `<font>`, `<p>` e `<center>` viram span/div com estilo; `<code>` do editor vira span monoespaçado.
    const extra = legacyStyle(node);
    if (tag === 'font') tag = 'span';
    if (tag === 'center') { tag = 'div'; extra.push('text-align:center'); }
    if (tag === 'code' && mode === 'body') { tag = 'span'; extra.push('font-family:monospace'); }
    if (tag === 'p' && mode === 'body') tag = 'div';
    if (!allowedTags.has(tag)) return children(node, mode);

    // Dentro da citação do Gmail vale o conjunto de tags e estilos mais largo (uma mensagem citada pode trazer
    // tabelas), mesmo quando o `mode` de quem chamou é o do corpo.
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
      // O botão de citação do editor e a citação de resposta têm o mesmo visual do Gmail.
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
    // `class`, `dir` e `data-smartmail` do formato do Gmail só em div, span e b (os que ele usa).
    const gmail = ['div', 'span', 'b', 'strong'].includes(tag) ? gmailAttributes(node, classes) : '';
    // Um <span> sem estilo (o `<font size="3">` do tamanho normal) não diz nada: some, o conteúdo fica.
    if (tag === 'span' && !style && !gmail) return children(node, childMode);
    const attributes = `${gmail}${style ? ` style="${escapeAttr(style)}"` : ''}`;
    if (VOID_TAGS.has(tag)) return `<${tag}${attributes}>`;
    return `<${tag}${attributes}>${children(node, childMode)}</${tag}>`;
  };

  /** O WebKit abre um `<blockquote>` por linha ao teclar Enter numa citação; o Gmail tem um só. */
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
   * O corpo do editor: a primeira linha fica solta dentro do `<div dir="ltr">` e as demais em `<div>`s,
   * como o Gmail faz. Uma primeira linha vazia vira `<br>`.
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
   * Resposta: `<div class="gmail_quote">` com a atribuição ("On … wrote:") e a mensagem em blockquote.
   * Encaminhamento: o cabeçalho "Forwarded message" e a mensagem sem blockquote.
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
   * O HTML final. `options`: `{ signature?: html, signatureAfterQuote?: bool, quote?: {...} }`.
   * Com a assinatura antes da citação (o padrão), ela fica dentro do `<div dir="ltr">`.
   */
  const serialize = (editorHtml, options = {}) => {
    const sig = options.signature ? signature(options.signature) : '';
    const optionQuote = options.quote ? quote(options.quote) : '';
    // A citação que já está no editor (uma resposta ou um encaminhamento): do `div.gmail_quote` em diante
    // fica fora do `<div dir="ltr">` do corpo, como o Gmail faz (o `<br>` que a antecede vai junto).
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

  /** Texto puro do corpo (alternativa text/plain e teste de "mensagem vazia"). */
  const plainText = (editorHtml) => {
    const fragment = parse(editorHtml);
    return (fragment.textContent || '').replace(/ /g, ' ').trim();
  };

  /** HTML de fora (a assinatura de uma conta) filtrado com a lista do conteúdo citado, sem moldura. */
  const clean = (html) => children(parse(html), 'quote');

  window.gnSerializer = { serialize, body, quote, signature, plainText, safeHref, clean };
})();

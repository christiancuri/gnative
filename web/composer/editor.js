/*
 * Editor do compositor (autoria própria): um `contenteditable` com comandos de formatação, substituições
 * de Markdown e de listas inteligentes, e a ponte com o app. Roda num WKContentWorld isolado, injetado
 * pelo app; expõe `window.gnComposer`. Depende de `serializer.js` (carregado antes).
 *
 * Substituições: cada uma é um único `insertHTML`, então um ⌘Z a desfaz inteira e devolve o texto
 * Markdown como foi digitado.
 */
(() => {
  'use strict';

  if (window.gnComposer) return;

  const HANDLER = 'gnComposer';
  const editor = document.getElementById('editor');
  const NBSP = ' ';
  const BLOCK_TAGS = new Set(['DIV', 'P', 'LI', 'BLOCKQUOTE', 'UL', 'OL', 'H1', 'H2', 'H3', 'H4', 'H5', 'H6']);
  // Escala do `execCommand('fontSize')`; o Gmail só oferece Small, Normal, Large e Huge (small, medium, large, x-large).
  const SIZE_STEPS = [2, 3, 4, 5];

  const post = (message) => {
    try {
      window.webkit.messageHandlers[HANDLER].postMessage(JSON.stringify(message));
    } catch (_error) {
      /* sem ponte (por exemplo, num teste fora do app): ignora */
    }
  };

  const escapeHtml = (text) => text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');

  // ---------------------------------------------------------------- regras de substituição (puras)

  // Cada regra casa o fim do texto antes do cursor, logo depois de o último caractere ser digitado.
  const INLINE_RULES = [
    { trigger: '*', pattern: /\*\*([^*\s](?:[^*]*[^*\s])?)\*\*$/, tag: 'b' },
    { trigger: '*', pattern: /(?<![*\w])\*([^*\s](?:[^*]*[^*\s])?)\*$/, tag: 'i' },
    { trigger: '_', pattern: /(?<![\w_])_([^_\s](?:[^_]*[^_\s])?)_$/, tag: 'i' },
    { trigger: '~', pattern: /~~([^~\s](?:[^~]*[^~\s])?)~~$/, tag: 'strike' },
    { trigger: '`', pattern: /`([^`]+)`$/, tag: 'code' },
  ];

  /** A regra inline que casa com `before` (texto até o cursor) depois de digitar `typed`, ou `null`. */
  const matchInline = (before, typed) => {
    for (const rule of INLINE_RULES) {
      if (rule.trigger !== typed) continue;
      const match = rule.pattern.exec(before);
      if (match) return { tag: rule.tag, text: match[1], length: match[0].length };
    }
    return null;
  };

  /** A regra de bloco que casa com `before` (texto do começo do bloco até o cursor), ou `null`. */
  const matchBlock = (before) => {
    if (/^[-*•][  ]$/.test(before)) return { kind: 'ul' };
    const ordered = /^(\d{1,3})[.)][  ]$/.exec(before);
    if (ordered) return { kind: 'ol', start: Number.parseInt(ordered[1], 10) };
    if (/^>[  ]$/.test(before)) return { kind: 'quote' };
    return null;
  };

  // ---------------------------------------------------------------- seleção e árvore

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

  /** O texto do começo do bloco até o ponto (`node`, `offset`). */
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

  // ---------------------------------------------------------------- substituições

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
      // Quem continua digitando depois do fecho não escreve dentro do trecho formatado.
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
      // Sem comando para o monoespaçado: coloca o cursor logo depois do trecho.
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

  /** Troca o marcador digitado (e a linha, que só tinha ele) por uma lista ou citação vazia. */
  const applyBlock = (block, node, offset, match) => {
    const range = document.createRange();
    if (block === editor) {
      // Primeira linha, solta no editor: o "bloco" é o texto do nó até o cursor.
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

  /** Chamado a cada `input` de digitação. Devolve se aplicou alguma substituição. */
  const trySubstitute = (event) => {
    if (substituting || event.inputType !== 'insertText' || !event.data || event.data.length !== 1) return false;
    const current = selection();
    if (!current.rangeCount || !current.isCollapsed) return false;
    const { anchorNode: node, anchorOffset: offset } = current;
    if (!inEditor(node) || node.nodeType !== Node.TEXT_NODE) return false;
    // Dentro de um trecho de código não se substitui nada.
    if (closest(node, 'span[style*="monospace"]')) return false;

    const typed = event.data;
    const block = blockOf(node);
    if ((typed === ' ' || typed === NBSP) && !closest(node, 'li')) {
      const before = textFromBlockStart(block, node, offset);
      const match = matchBlock(before);
      // Só no fim da linha: o resto do texto da linha ficaria para trás.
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

  // ---------------------------------------------------------------- estado e comandos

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
      // Sair da citação é recuar: o WebKit desembrulha o blockquote e mantém o conteúdo.
      document.execCommand('outdent', false);
    } else {
      document.execCommand('formatBlock', false, 'blockquote');
    }
  };

  /** Format ▸ Quote Level ▸ Increase: cita o bloco; dentro de uma citação, aninha mais um nível. */
  const increaseQuote = () => {
    const current = selection();
    if (current.anchorNode && closest(current.anchorNode, 'blockquote')) document.execCommand('indent', false);
    else document.execCommand('formatBlock', false, 'blockquote');
  };

  /** Format ▸ Quote Level ▸ Decrease: sobe um nível; fora de citação não faz nada. */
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
    // O tamanho atual vem do `<font size>` mais próximo; sem ele o texto está no tamanho normal (3).
    // (`queryCommandValue('fontSize')` mede o CSS, e o corpo de 14 px cai em "2".)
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

  // ----- Itens do menu Format que o Mimestream tem: lista com traço, bloco de código, estilo, linha de base

  const toggleDashedList = () => {
    const anchor = selection().anchorNode;
    const dashed = (list) => !!list && list.style.listStyleType.replace(/['"]/g, '') === '- ';
    const existing = anchor && closest(anchor, 'ul');
    if (dashed(existing)) {
      // Sair da lista com traço é desfazer a lista (o `insertUnorderedList` alterna).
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

  /** Executa o comando `name` (do menu Format, da toolbar ou de um teste). Devolve o estado depois. */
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

  // ---------------------------------------------------------------- conteúdo

  let lastEmpty = null;
  let lastImageBytes = -1;

  /** O peso das imagens `data:` do corpo (bytes decodificados), para a linha "Message Size:" e o limite. */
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
    // O HTML passa pelo mesmo filtro da saída: um corpo restaurado de rascunho não executa nada.
    editor.innerHTML = html ? window.gnSerializer.body(html).replace(/^<br>$/, '') : '';
    refresh();
  };

  const serialize = (options) => window.gnSerializer.serialize(editor.innerHTML, options || {});

  editor.addEventListener('input', (event) => {
    trySubstitute(event);
    refresh();
    // Todo `input` é uma edição do usuário (o `setContent` do app não dispara `input`): o app agenda o rascunho.
    post({ type: 'change' });
  });

  document.addEventListener('selectionchange', () => {
    if (inEditor(selection().anchorNode)) post({ type: 'state', state: state() });
  });

  // Colar: só HTML limpo (a mesma lista de permitidos) ou texto puro; nada remoto, nada de script.
  editor.addEventListener('paste', (event) => {
    const data = event.clipboardData;
    if (!data) return;
    // Imagem colada (captura de tela, cópia de uma imagem): entra como `data:` no corpo; o app pesa pelo `images`.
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

  // O app decide o que arrastar para dentro; arrastos de fora não inserem HTML bruto.
  editor.addEventListener('drop', (event) => {
    if (event.dataTransfer && event.dataTransfer.getData('text/html')) {
      event.preventDefault();
      const clean = window.gnSerializer.body(event.dataTransfer.getData('text/html')).replace(/^<br>$/, '');
      document.execCommand('insertHTML', false, clean);
    }
  });

  // ---------------------------------------------------------------- assinatura

  const SIGNATURE_PREFIX = '<div><br></div><span class="gmail_signature_prefix">-- </span><br>';

  /** Tira a assinatura atual do corpo, com a linha "--" e o espaço que a antecede. */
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
   * Troca a assinatura do corpo. `html` vazio só tira. A assinatura entra antes da citação (se `beforeQuote` e
   * houver citação) ou no fim do corpo; com `dashes`, precedida da linha "-- ".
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
        // A linha em branco que antecede a citação fica depois da assinatura.
        if (quote.previousSibling && quote.previousSibling.nodeType === Node.ELEMENT_NODE && quote.previousSibling.tagName === 'BR') anchor = quote.previousSibling;
      }
      while (holder.firstChild) editor.insertBefore(holder.firstChild, anchor);
    }
    refresh();
    post({ type: 'change' });
  };

  // ---------------------------------------------------------------- rascunho com IA (P8-02)

  /**
   * O rascunho que a IA escreve entra num bloco próprio, **acima da assinatura e da citação** (depois do que o
   * usuário já digitou). O texto chega em pedaços; ao terminar, o bloco vira uma `div` por linha, como o texto
   * digitado. Só texto: nada do que a IA devolve vira marcação.
   */
  let aiBlock = null;
  let aiText = '';

  /** O primeiro nó da assinatura ou da citação (com a linha "--" e o espaço que os antecedem), ou `null`. */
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

  // O último rascunho pronto (as linhas e o texto): "Ask for changes…" o reescreve no mesmo lugar.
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

  // "Ask for changes…": devolve o texto do último rascunho (se ainda está no corpo) e marca que o próximo
  // rascunho o substitui. Sem rascunho no corpo devolve '' e nada é substituído.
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
    /** Foco no começo do corpo, com o cursor antes de tudo (a resposta abre assim). */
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

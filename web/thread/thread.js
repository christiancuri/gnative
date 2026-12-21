/*
 * Script do app para o documento externo da conversa (autoria própria).
 *
 * Roda num WKContentWorld isolado, injetado pelo app: o JavaScript do e-mail está desligado
 * (`allowsContentJavaScript = false`) e este script não é visível à página. Faz quatro coisas:
 *   1. carrega o iframe de cada mensagem expandida (as recolhidas não carregam nada);
 *   2. ajusta a altura de cada iframe ao conteúdo (ResizeObserver) para que só o documento externo role;
 *   3. expande e recolhe mensagens, e mostra a URL do link sob o ponteiro;
 *   4. avisa o app (`window.webkit.messageHandlers.gn`) do que acontece e expõe `window.gn` para o app chamar;
 *   5. anexos (abrir, Quick Look, menu de contexto), aviso de imagens remotas, botões do convite e o grupo de
 *      mensagens antigas: tudo vira mensagem para o app, que decide (aqui nada é aberto nem enviado).
 */
(() => {
  'use strict';

  if (window.gn) return;

  const HANDLER = 'gn';
  // `allow-same-origin` deixa este script medir o `contentDocument`. Sem `allow-scripts`: a página não executa
  // nada (a CSP e o `allowsContentJavaScript` dizem o mesmo; três camadas independentes).
  // Os `allow-popups*` e `allow-top-navigation-by-user-activation` só existem para que um clique em
  // `target=_blank`/`_top` chegue ao `decidePolicyForNavigationAction` do app, que cancela e abre no navegador.
  const SANDBOX = 'allow-same-origin allow-popups allow-popups-to-escape-sandbox allow-top-navigation-by-user-activation';
  const MAX_MEASURES_PER_SECOND = 30;

  const root = document.documentElement;
  const status = document.querySelector('.gn-status');
  const entries = new Map(); // índice da mensagem -> { article, frame, loaded, height, observers, ... }
  let revision = Number(root.dataset.gnRevision || 0);
  let readySent = false;

  const send = (message) => {
    try {
      window.webkit.messageHandlers[HANDLER].postMessage(JSON.stringify(message));
    } catch (_) {
      // Sem ponte (por exemplo, num teste que carrega o documento sem o app): nada a fazer.
    }
  };

  const guarded = (fn) => (...args) => {
    try {
      return fn(...args);
    } catch (error) {
      send({ t: 'error', message: String(error && error.message ? error.message : error) });
    }
  };

  // --- Altura dos iframes ------------------------------------------------------------------------

  function measure(entry) {
    // Impressão: as alturas ficam como estavam (medidas na largura da página); recalcular dentro do layout de
    // impressão realimenta o paginador e a conversa vira páginas sem fim.
    if (root.dataset.printFrozen) return;
    const frame = entry.frame;
    const doc = frame.isConnected ? frame.contentDocument : null;
    if (!doc || !doc.documentElement) return;

    // Limita a taxa: um e-mail cujo CSS depende da altura da janela (vh, height:100%) pode realimentar.
    const now = performance.now();
    if (now - entry.windowStart > 1000) {
      entry.windowStart = now;
      entry.measures = 0;
    }
    if (++entry.measures > MAX_MEASURES_PER_SECOND) {
      // Uma última medição, depois que a rajada passar, garante a altura final certa.
      clearTimeout(entry.trailing);
      entry.trailing = setTimeout(() => measure(entry), 300);
      return;
    }

    // Largura: um e-mail de largura fixa maior que a janela é reduzido para caber (e acompanha o redimensionamento).
    fit(entry, doc);

    // Altura 0 antes de medir: assim `scrollHeight` é a altura do conteúdo, e não a da janela do iframe.
    frame.style.height = '0px';
    const body = doc.body;
    const height = Math.ceil(Math.max(doc.documentElement.scrollHeight, body ? body.scrollHeight : 0));
    frame.style.height = height + 'px';
    if (height !== entry.height) {
      entry.height = height;
      send({ t: 'height', i: entry.index, h: height });
    }
  }

  const MIN_FIT = 0.35;

  /**
   * Ajusta o `zoom` do documento da mensagem para que a largura natural caiba na do iframe. Mede sempre sem zoom
   * (na mesma tarefa, sem pintar entre o reset e o ajuste), então o resultado não depende da medição anterior.
   */
  function fit(entry, doc) {
    const el = doc.documentElement;
    const body = doc.body;
    el.style.zoom = '';
    const available = entry.frame.clientWidth;
    entry.fit = 1;
    if (!available) return;
    const natural = Math.max(el.scrollWidth, body ? body.scrollWidth : 0);
    if (natural > available + 1) {
      entry.fit = Math.max(available / natural, MIN_FIT);
      el.style.zoom = String(entry.fit);
    }
  }

  function observe(entry, doc) {
    entry.observers.forEach((observer) => observer.disconnect());
    entry.observers = [];
    // O observador nasce na janela do iframe: é ela que o renderiza (e o WebKit só avisa de quem está visível).
    const view = doc.defaultView;
    const Observer = (view && view.ResizeObserver) || window.ResizeObserver;
    if (!Observer) return;
    const observer = new Observer(guarded(() => measure(entry)));
    observer.observe(doc.documentElement);
    if (doc.body) observer.observe(doc.body);
    entry.observers.push(observer);
    // A janela mudou de largura: o quadro muda, e o ajuste de largura acompanha.
    if (window.ResizeObserver) {
      const outer = new window.ResizeObserver(guarded(() => measure(entry)));
      outer.observe(entry.frame);
      entry.observers.push(outer);
    }
  }

  function showLink(href) {
    if (!status) return;
    if (href) {
      status.textContent = href;
      status.hidden = false;
    } else {
      status.hidden = true;
      status.textContent = '';
    }
  }

  function hookDocument(doc) {
    const linkOf = (event) => {
      const target = event.target;
      const anchor = target && target.closest ? target.closest('a[href]') : null;
      return anchor ? anchor.href : null;
    };
    doc.addEventListener('mouseover', guarded((event) => showLink(linkOf(event))), true);
    doc.addEventListener('mouseout', guarded(() => showLink(null)), true);
  }

  function onFrameLoad(entry) {
    const doc = entry.frame.contentDocument;
    if (!doc || !doc.documentElement) {
      send({ t: 'error', message: 'o iframe ' + entry.index + ' não expôs o documento (origem diferente?)' });
      return;
    }
    entry.loaded = true;
    measure(entry);
    observe(entry, doc);
    hookDocument(doc);
    checkReady();
  }

  function frameUrl(article) {
    const base = (article.dataset.frameSrc || '').split('?')[0];
    return base + '?r=' + revision;
  }

  function openFrame(article) {
    const index = Number(article.dataset.index);
    const holder = article.querySelector('.gn-mbody');
    if (!holder || entries.has(index)) return;
    const frame = document.createElement('iframe');
    frame.className = 'gn-frame';
    frame.setAttribute('sandbox', SANDBOX);
    frame.setAttribute('referrerpolicy', 'no-referrer');
    frame.setAttribute('title', 'Message ' + (index + 1));
    const entry = {
      index,
      article,
      frame,
      loaded: false,
      height: 0,
      observers: [],
      measures: 0,
      windowStart: 0,
      trailing: 0,
    };
    entries.set(index, entry);
    markBusy();
    frame.addEventListener('load', guarded(() => onFrameLoad(entry)));
    frame.src = frameUrl(article);
    holder.appendChild(frame);
  }

  function closeFrame(article) {
    const index = Number(article.dataset.index);
    const entry = entries.get(index);
    if (!entry) return;
    entry.observers.forEach((observer) => observer.disconnect());
    clearTimeout(entry.trailing);
    entry.frame.remove(); // libera o documento: mensagem recolhida não guarda conteúdo
    entries.delete(index);
  }

  // --- Expandir e recolher ----------------------------------------------------------------------

  function setExpanded(article, open, notify) {
    const expanded = article.dataset.state === 'expanded';
    if (open === expanded) return;
    article.dataset.state = open ? 'expanded' : 'collapsed';
    const head = article.querySelector('.gn-mhead');
    if (head) head.setAttribute('aria-expanded', String(open));
    if (open) openFrame(article);
    else closeFrame(article);
    if (notify) send({ t: 'toggle', i: Number(article.dataset.index), open });
    syncToggle();
    checkReady();
  }

  function articles() {
    return Array.from(document.querySelectorAll('.gn-message'));
  }

  function onHeadClick(event) {
    // Os anexos ficam dentro do cabeçalho: o clique neles não recolhe a mensagem.
    if (event.target.closest && event.target.closest('.gn-attachment')) return;
    const article = event.currentTarget.closest('.gn-message');
    const pill = event.target.closest ? event.target.closest('.gn-code-pill') : null;
    if (pill) {
      event.stopPropagation();
      send({ t: 'code', i: Number(article.dataset.index) });
      return;
    }
    const copyable = event.target.closest
      ? event.target.closest('.gn-name, .gn-address, .gn-rcpt')
      : null;
    if (copyable && article.dataset.state === 'expanded') {
      const holder = copyable.closest('[data-email]');
      if (holder && holder.dataset.email) {
        event.stopPropagation();
        send({ t: 'copy', text: holder.dataset.email });
        return;
      }
    }
    const button = event.target.closest ? event.target.closest('.gn-action') : null;
    if (button) {
      event.stopPropagation();
      send({ t: 'action', i: Number(article.dataset.index), action: button.dataset.action });
      return;
    }
    setExpanded(article, article.dataset.state !== 'expanded', true);
  }

  function onHeadKey(event) {
    if (event.target !== event.currentTarget) return;
    if (event.key === 'Enter' || event.key === ' ') {
      event.preventDefault();
      onHeadClick(event);
    }
  }

  // --- Expandir e recolher tudo (o botão do título) -----------------------------------------------

  /** O estado de cada mensagem quando a conversa abriu (o "recolher" do botão volta a ele). */
  const initial = new Map();
  articles().forEach((article) => {
    initial.set(article.id, { state: article.dataset.state, hidden: article.hidden });
  });

  const allOpen = () => articles().every((article) => !article.hidden && article.dataset.state === 'expanded');

  /** O ícone do título mostra a ação seguinte: expandir (tudo aberto, ele vira recolher). */
  function syncToggle() {
    const button = document.querySelector('.gn-popout');
    if (!button) return;
    const open = allOpen();
    button.dataset.state = open ? 'expanded' : 'collapsed';
    button.setAttribute('aria-label', open ? 'Collapse Messages' : 'Expand Messages');
    const glyph = button.querySelector('.gn-sf');
    if (glyph) glyph.dataset.sf = open ? 'compress' : 'expand';
  }

  function openEverything() {
    document.querySelectorAll('.gn-group').forEach((group) => { group.hidden = true; });
    articles().forEach((article) => {
      article.hidden = false;
      setExpanded(article, true, false);
    });
    syncToggle();
  }

  /** Volta à conversa como abriu: o grupo fechado, as mensagens como estavam. */
  function resetEverything() {
    document.querySelectorAll('.gn-group').forEach((group) => { group.hidden = false; });
    articles().forEach((article) => {
      const first = initial.get(article.id);
      if (!first) return;
      article.hidden = first.hidden;
      setExpanded(article, first.state === 'expanded', false);
    });
    syncToggle();
  }

  // --- Anexos, avisos, convite e grupo -----------------------------------------------------------

  const indexOf = (element) => {
    const article = element.closest ? element.closest('.gn-message') : null;
    return article ? Number(article.dataset.index) : -1;
  };

  const sendAttachment = (row, action) => {
    send({ t: 'attachment', i: indexOf(row), part: row.dataset.part || '', action });
  };

  /** Mostra as mensagens escondidas atrás do círculo com a contagem e tira o círculo. */
  function expandGroup(group) {
    const from = Number(group.dataset.from);
    const to = Number(group.dataset.to);
    for (let index = from; index < to; index++) {
      const article = document.getElementById('gn-m-' + index);
      if (article) article.hidden = false;
    }
    group.hidden = true;
    syncToggle();
    send({ t: 'group', from, to });
  }

  document.addEventListener('click', guarded((event) => {
    const target = event.target;
    if (!target || !target.closest) return;
    const group = target.closest('.gn-group-count');
    if (group) {
      expandGroup(group.closest('.gn-group'));
      return;
    }
    const row = target.closest('.gn-attachment');
    if (row) {
      row.focus();
      sendAttachment(row, 'open');
      return;
    }
    const load = target.closest('[data-action="load-remote"]');
    if (load) {
      send({ t: 'load-remote', i: indexOf(load) });
      return;
    }
    const rsvp = target.closest('[data-rsvp]');
    if (rsvp && !rsvp.disabled) {
      send({ t: 'rsvp', i: indexOf(rsvp), response: rsvp.dataset.rsvp });
      return;
    }
    const reply = target.closest('[data-reply]');
    if (reply) {
      send({ t: 'reply-to', i: indexOf(reply), kind: reply.dataset.reply });
      return;
    }
    const unsubscribe = target.closest('[data-xaction="unsubscribe"]');
    if (unsubscribe) {
      send({ t: 'unsubscribe', i: indexOf(unsubscribe) });
      return;
    }
    if (target.closest('.gn-summarize')) {
      send({ t: 'summary' });
      return;
    }
    if (target.closest('.gn-summary-close')) send({ t: 'summary-dismiss' });
  }));

  // --- Avisos (P8-02) ------------------------------------------------------------------------------


  let toastTimer = 0;
  function toast(text) {
    const element = document.querySelector('.gn-toast');
    if (!element) return;
    element.textContent = text;
    element.hidden = false;
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => { element.hidden = true; }, 1400);
  }

  document.addEventListener('keydown', guarded((event) => {
    const row = event.target && event.target.closest ? event.target.closest('.gn-attachment') : null;
    if (!row || event.metaKey || event.ctrlKey || event.altKey) return;
    if (event.key === ' ') {
      event.preventDefault();
      sendAttachment(row, 'quick-look');
    } else if (event.key === 'Enter') {
      event.preventDefault();
      sendAttachment(row, 'open');
    }
  }));

  // O menu de contexto de um anexo é nativo (o app o desenha); o do WebKit não abre sobre ele.
  document.addEventListener('contextmenu', guarded((event) => {
    const row = event.target && event.target.closest ? event.target.closest('.gn-attachment') : null;
    if (!row) return;
    event.preventDefault();
    row.focus();
    send({ t: 'attachment-menu', i: indexOf(row), part: row.dataset.part || '', x: event.clientX, y: event.clientY });
  }));

  // --- Pronto ------------------------------------------------------------------------------------

  /** Um iframe novo vai carregar: o app deixa de considerar a conversa pronta até o próximo `ready`. */
  function markBusy() {
    if (!readySent) return;
    readySent = false;
    send({ t: 'busy' });
  }

  function checkReady() {
    if (readySent) return;
    for (const entry of entries.values()) {
      if (!entry.loaded) return;
    }
    readySent = true;
    send({ t: 'ready', generation: Number(root.dataset.gnGeneration || 0), frames: entries.size });
  }

  // --- Estado vindo do app: faixas, pílulas, resumo e quick reply (P8-02) ---------------------------

  const $ = (selector) => document.querySelector(selector);
  const articleAt = (index) => document.getElementById('gn-m-' + index);

  function banner(index, kind, text, button, mode) {
    const holder = articleAt(index) && articleAt(index).querySelector('.gn-xbanners');
    if (!holder) return;
    const row = document.createElement('div');
    row.className = 'gn-xbanner';
    row.dataset.kind = kind;
    const label = document.createElement('span');
    label.className = 'gn-xbanner-text';
    label.textContent = text;
    row.appendChild(label);
    if (button) {
      const action = document.createElement('button');
      action.type = 'button';
      action.className = 'gn-banner-button';
      action.dataset.xaction = kind;
      action.dataset.mode = mode || '';
      action.textContent = button;
      row.appendChild(action);
    }
    holder.appendChild(row);
  }

  function codePill(code) {
    const article = articleAt(code.i);
    const sender = article && article.querySelector('.gn-sender');
    if (!sender) return;
    const pill = document.createElement('span');
    pill.className = 'gn-code-pill';
    pill.dataset.kind = code.kind;
    pill.setAttribute('role', 'button');
    pill.setAttribute('title', code.title || '');
    pill.textContent = code.label;
    sender.appendChild(pill);
  }

  function applySummary(summary) {
    const card = $('.gn-summary');
    if (!card) return;
    const body = card.querySelector('.gn-summary-body');
    body.replaceChildren();
    if (!summary) {
      card.hidden = true;
      delete card.dataset.state;
      return;
    }
    card.dataset.state = summary.state;
    card.hidden = false;
    if (summary.state === 'loading') {
      body.textContent = 'Summarizing…';
    } else if (summary.state === 'error') {
      body.textContent = summary.message || 'Could not summarize this conversation.';
    } else {
      (summary.segments || []).forEach((segment) => {
        if (segment.h) {
          const mark = document.createElement('mark');
          mark.className = 'gn-hl';
          mark.textContent = segment.t;
          body.appendChild(mark);
        } else {
          body.appendChild(document.createTextNode(segment.t));
        }
      });
    }
  }

  const quick = {
    mode: 'reply',
    saved: '',
    replyAll: false,
    version: -1,
    name: '',
  };

  function quickParts() {
    return {
      root: $('.gn-qr'),
      box: $('.gn-qr-box'),
      input: $('.gn-qr-input'),
      all: $('.gn-qr-all'),
      suggest: $('.gn-qr-suggest'),
      list: $('.gn-qr-suggestions'),
    };
  }

  function growQuick() {
    const { input } = quickParts();
    if (!input) return;
    input.style.height = 'auto';
    input.style.height = Math.min(input.scrollHeight, 220) + 'px';
  }

  function setQuickMode(mode) {
    const { box, input } = quickParts();
    quick.mode = mode;
    box.dataset.mode = mode;
    input.readOnly = mode === 'streaming';
    input.placeholder = mode === 'prompt'
      ? 'What should the reply say?'
      : mode === 'streaming' ? 'Writing…' : replyPlaceholder();
  }

  /** "Quick reply to Dana…" (sem nome: "Quick reply…"). */
  function replyPlaceholder() {
    return quick.name ? 'Quick reply to ' + quick.name + '…' : 'Quick reply…';
  }

  function applyQuick(state) {
    const { root, input, all, suggest, list } = quickParts();
    if (!root) return;
    root.hidden = false;
    quick.name = state.replyName || '';
    if (quick.mode === 'reply') input.placeholder = replyPlaceholder();
    root.dataset.enabled = String(state.enabled);
    input.disabled = !state.enabled;
    all.hidden = !state.multi;
    if (!state.multi) {
      quick.replyAll = false;
      all.setAttribute('aria-pressed', 'false');
    }
    if (state.suggestVersion !== quick.version) {
      quick.version = state.suggestVersion;
      suggest.removeAttribute('aria-busy');
      suggest.textContent = 'Suggest Replies';
    }
    list.replaceChildren();
    (state.suggestions || []).forEach((text) => {
      const item = document.createElement('li');
      const button = document.createElement('button');
      button.type = 'button';
      button.className = 'gn-qr-suggestion';
      button.textContent = text;
      button.addEventListener('click', guarded(() => {
        input.value = text;
        setQuickMode('reply');
        growQuick();
        input.focus();
      }));
      item.appendChild(button);
      list.appendChild(item);
    });
    list.hidden = list.childElementCount === 0;
  }

  /** ⌘↩ e o botão Send: envia a resposta, ou, no modo pedido, manda o pedido à IA. */
  function sendQuick() {
    const { input } = quickParts();
    if (quick.mode === 'streaming' || input.disabled) return;
    const text = input.value;
    if (text.trim() === '') return;
    if (quick.mode === 'prompt') {
      send({ t: 'ai-quick-reply', prompt: text.trim() });
      input.value = '';
      setQuickMode('streaming');
    } else {
      send({ t: 'quick-reply-send', text, all: quick.replyAll });
      input.value = '';
    }
    growQuick();
  }

  function initQuick() {
    const { input, box, all, suggest } = quickParts();
    if (!input) return;
    input.addEventListener('input', guarded(growQuick));
    // Com o foco no campo as setas são dele: o app só troca de conversa com ↑ e ↓ fora dele.
    input.addEventListener('focus', guarded(() => send({ t: 'quick-focus', on: true })));
    input.addEventListener('blur', guarded(() => send({ t: 'quick-focus', on: false })));
    input.addEventListener('keydown', guarded((event) => {
      if (event.isComposing) return;
      if (event.key === 'Enter' && (event.metaKey || event.ctrlKey)) {
        event.preventDefault();
        sendQuick();
      } else if (event.key === 'Enter' && !event.shiftKey && quick.mode === 'prompt') {
        event.preventDefault();
        sendQuick();
      } else if (event.key === 'Escape' && quick.mode === 'prompt') {
        event.preventDefault();
        input.value = quick.saved;
        setQuickMode('reply');
        growQuick();
      }
    }));
    box.querySelector('.gn-qr-send').addEventListener('click', guarded(sendQuick));
    box.querySelector('.gn-qr-ai').addEventListener('click', guarded(() => {
      if (quick.mode === 'reply') {
        quick.saved = input.value;
        input.value = '';
        setQuickMode('prompt');
        growQuick();
        input.focus();
      } else if (quick.mode === 'prompt') {
        input.value = quick.saved;
        setQuickMode('reply');
        growQuick();
      }
    }));
    all.addEventListener('click', guarded(() => {
      quick.replyAll = !quick.replyAll;
      all.setAttribute('aria-pressed', String(quick.replyAll));
    }));
    suggest.addEventListener('click', guarded(() => {
      suggest.setAttribute('aria-busy', 'true');
      suggest.textContent = 'Suggesting…';
      send({ t: 'suggest' });
    }));
  }

  /** Aplica de uma vez o estado que o app guarda (idempotente: o app o manda inteiro a cada mudança). */
  function applyExtras(data) {
    document.querySelectorAll('.gn-xbanners').forEach((holder) => holder.replaceChildren());
    document.querySelectorAll('.gn-code-pill').forEach((pill) => pill.remove());
    const unsubscribe = data.unsubscribe;
    if (unsubscribe) banner(unsubscribe.i, 'unsubscribe', unsubscribe.text, unsubscribe.button, unsubscribe.mode);
    (data.trackers || []).forEach((entry) => banner(entry.i, 'trackers', entry.text));
    (data.codes || []).forEach(codePill);
    applySummary(data.summary || null);
    if (data.quick) applyQuick(data.quick);
  }

  // --- Fotos de remetente (P9-04/P9-05) ---------------------------------------------------------------

  /**
   * `photos`: { endereço em minúsculas: url do esquema }. A foto entra como `<img>` dentro do avatar (as iniciais
   * ficam por baixo até ela carregar; se falhar, a imagem sai e as iniciais continuam). Idempotente.
   */
  function applyAvatars(photos) {
    document.querySelectorAll('.gn-message').forEach((article) => {
      const sender = article.querySelector('.gn-sender');
      const avatar = article.querySelector('.gn-avatar');
      if (!sender || !avatar) return;
      const url = photos[(sender.dataset.email || '').toLowerCase()];
      const current = avatar.querySelector('.gn-avatar-img');
      if (!url) {
        if (current) current.remove();
        delete avatar.dataset.photo;
        return;
      }
      if (current && current.getAttribute('src') === url) return;
      if (current) current.remove();
      const image = document.createElement('img');
      image.className = 'gn-avatar-img';
      image.alt = '';
      image.draggable = false;
      image.addEventListener('load', guarded(() => { avatar.dataset.photo = '1'; }));
      image.addEventListener('error', guarded(() => {
        image.remove();
        delete avatar.dataset.photo;
      }));
      image.src = url;
      avatar.appendChild(image);
    });
  }

  // --- API para o app (window.gn) ----------------------------------------------------------------

  window.gn = {
    version: 1,
    expandAll() {
      openEverything();
    },
    collapseAll() {
      articles().forEach((article) => setExpanded(article, false, false));
    },
    setExpanded(index, open) {
      const article = document.getElementById('gn-m-' + index);
      if (article) setExpanded(article, !!open, false);
    },
    /**
     * Prepara a conversa para imprimir: todas as mensagens abertas (o grupo de antigas some) e `data-print`
     * no documento (o CSS de impressão esconde botões e avisos). Devolve o estado de antes, em JSON, para o
     * `endPrint`.
     */
    beginPrint() {
      const saved = articles().map((article) => ({
        id: article.id,
        hidden: article.hidden,
        state: article.dataset.state,
      }));
      const groups = Array.from(document.querySelectorAll('.gn-group')).map((group) => group.hidden);
      openEverything();
      root.dataset.print = '1';
      return JSON.stringify({ saved, groups });
    },
    /** Congela as alturas dos quadros (o app chama quando a conversa está pronta, logo antes de imprimir). */
    freezePrint() {
      root.dataset.printFrozen = '1';
    },
    /** Desfaz o `beginPrint` com o JSON que ele devolveu. */
    endPrint(json) {
      delete root.dataset.printFrozen;
      delete root.dataset.print;
      setTimeout(() => entries.forEach((entry) => measure(entry)), 0);
      let before = null;
      try {
        before = JSON.parse(json);
      } catch (_) {
        resetEverything();
        return;
      }
      document.querySelectorAll('.gn-group').forEach((group, index) => {
        group.hidden = !!(before.groups && before.groups[index]);
      });
      (before.saved || []).forEach((entry) => {
        const article = document.getElementById(entry.id);
        if (!article) return;
        article.hidden = !!entry.hidden;
        setExpanded(article, entry.state === 'expanded', false);
      });
      syncToggle();
    },
    /** Recarrega os iframes com a revisão nova (mudou o tema, "Load Images"…). */
    reloadFrames(nextRevision) {
      revision = Number(nextRevision);
      markBusy();
      for (const entry of entries.values()) {
        entry.loaded = false;
        entry.frame.src = frameUrl(entry.article);
      }
      checkReady();
    },
    /** Mostra (`text`) ou esconde (`null`) a faixa "Snoozed until …" do topo da conversa. */
    setSnooze(text) {
      const banner = document.querySelector('.gn-snooze');
      if (!banner) return;
      const label = banner.querySelector('.gn-snooze-text');
      if (typeof text === 'string' && text !== '') {
        if (label) label.textContent = text;
        banner.hidden = false;
      } else {
        banner.hidden = true;
        if (label) label.textContent = '';
      }
    },
    /** O conteúdo remoto está bloqueado? Mostra ou esconde o aviso "Load Images" das mensagens que o têm. */
    setRemoteBlocked(blocked) {
      root.dataset.remote = blocked ? 'blocked' : 'allowed';
    },
    /**
     * Troca os anexos, o clipe e os avisos de uma mensagem (chegaram partes novas). `parts` é
     * `{ attachments, clip, banners, remote }`, HTML gerado pelo app (nunca conteúdo de e-mail).
     */
    setParts(index, parts) {
      const article = document.getElementById('gn-m-' + index);
      if (!article) return;
      const text = article.querySelector('.gn-mtext');
      const previous = article.querySelector('.gn-attachments');
      if (previous) previous.remove();
      if (parts.attachments && text) text.insertAdjacentHTML('beforeend', parts.attachments);
      const date = article.querySelector('.gn-date');
      if (date) {
        const clip = date.querySelector('.gn-clip');
        if (clip) clip.remove();
        if (parts.clip) date.insertAdjacentHTML('afterbegin', parts.clip);
      }
      const banners = article.querySelector('.gn-banners');
      if (banners) banners.innerHTML = parts.banners || '';
      article.dataset.remoteContent = parts.remote ? '1' : '0';
    },
    /** O estado dos recursos da conversa (veja `applyExtras`): faixas, pílulas de código, resumo e quick reply. */
    setExtras(data) {
      applyExtras(data);
    },
    /** As fotos dos remetentes (`{ endereço: url }`); veja `applyAvatars`. */
    setAvatars(photos) {
      applyAvatars(photos || {});
    },
    /** Devolve o texto à linha do quick reply (o Undo do envio). */
    qrRestore(text) {
      const { input } = quickParts();
      if (!input) return;
      input.value = String(text);
      setQuickMode('reply');
      growQuick();
      input.focus();
    },
    /** Um pedaço da resposta que a IA escreve; o primeiro põe a linha no modo "escrevendo". */
    qrStream(chunk) {
      const { input } = quickParts();
      if (!input) return;
      if (quick.mode !== 'streaming') {
        input.value = '';
        setQuickMode('streaming');
      }
      input.value += String(chunk);
      growQuick();
      input.scrollTop = input.scrollHeight;
    },
    /** A IA terminou: a linha volta a ser editável, com o cursor no fim. */
    qrFinish() {
      const { input } = quickParts();
      if (!input) return;
      setQuickMode('reply');
      growQuick();
      input.focus();
      input.setSelectionRange(input.value.length, input.value.length);
    },
    /**
     * Onde caiu o clique direito, em pixels CSS da janela: a mensagem sob o ponteiro e a imagem (a do documento da
     * mensagem, que o JavaScript da página não alcança: o quadro é `sandbox` sem scripts, então os eventos dele
     * não chegam aqui e o app pergunta pela posição). Responde com `{ t: 'context', i, img }`.
     */
    hitTest(x, y) {
      const outer = document.elementFromPoint(x, y);
      const article = outer && outer.closest ? outer.closest('.gn-message') : null;
      let index = -1;
      let image = '';
      if (article) {
        index = Number(article.dataset.index);
        const frame = outer.closest('iframe.gn-frame');
        const doc = frame ? frame.contentDocument : null;
        if (doc) {
          const rect = frame.getBoundingClientRect();
          const inner = doc.elementFromPoint(x - rect.left, y - rect.top);
          const found = inner && inner.closest ? inner.closest('img') : null;
          if (found) image = found.currentSrc || found.src || '';
        }
      }
      send({ t: 'context', i: index, img: image });
    },
    /** O aviso rápido ("Copied"). */
    toast(text) {
      toast(String(text));
    },
    /** Mede de novo todos os iframes (o app chama depois de mudar o tamanho da janela, nos testes). */
    measureAll() {
      for (const entry of entries.values()) measure(entry);
    },
    /** O estado atual, em JSON, para o app e para os testes. */
    snapshot() {
      return JSON.stringify({
        generation: Number(root.dataset.gnGeneration || 0),
        revision,
        ready: readySent,
        messages: articles().map((article) => {
          const index = Number(article.dataset.index);
          const entry = entries.get(index);
          return {
            i: index,
            state: article.dataset.state,
            frame: !!entry,
            loaded: !!(entry && entry.loaded),
            height: entry ? entry.height : 0,
            width: entry ? entry.frame.clientWidth : 0,
            fit: entry ? entry.fit || 1 : 1,
          };
        }),
      });
    },
  };

  // --- Início ------------------------------------------------------------------------------------

  articles().forEach((article) => {
    const head = article.querySelector('.gn-mhead');
    if (head) {
      head.addEventListener('click', guarded(onHeadClick));
      head.addEventListener('keydown', guarded(onHeadKey));
    }
  });

  const toggle = document.querySelector('.gn-popout');
  if (toggle) {
    toggle.addEventListener('click', guarded(() => {
      if (allOpen()) resetEverything();
      else openEverything();
      send({ t: 'expand-all', open: allOpen() });
    }));
  }

  const unsnooze = document.querySelector('.gn-snooze-button');
  if (unsnooze) {
    unsnooze.addEventListener('click', guarded(() => send({ t: 'unsnooze' })));
  }

  document.querySelectorAll('.gn-chip-x').forEach((button) => {
    button.addEventListener('click', guarded((event) => {
      const chip = event.currentTarget.closest('.gn-chip');
      send({ t: 'chip-remove', id: chip ? chip.dataset.chipId : '' });
    }));
  });

  initQuick();

  articles().forEach((article) => {
    if (article.dataset.state === 'expanded') openFrame(article);
  });
  // O documento está montado: o app manda o estado que guarda (faixas, pílulas, resumo, quick reply).
  send({ t: 'dom', generation: Number(root.dataset.gnGeneration || 0) });
  checkReady();
})();

const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');
const markets = require('../utils/market');
const root = path.join(__dirname, '..');

function fixture(file, { records = [], authenticated = true, api = {} } = {}) {
  let definition;
  let conversations = structuredClone(records);
  const events = [];
  const app = { isAuthenticated: () => authenticated, clearAuth() { events.push('logout'); } };
  const wx = {
    getWindowInfo: () => ({ windowHeight: 724, statusBarHeight: 47 }),
    reLaunch(options) { events.push(options); },
    navigateTo(options) { events.push(options); },
    showModal(options) { options.success({ confirm: true }); },
    showActionSheet(options) { events.push(options); },
    setClipboardData(options) { events.push(options); },
    showToast(options) { events.push(options); },
  };
  const storage = {
    loadConversations: () => conversations,
    saveConversations(list) { conversations = list || []; },
    removeConversationById(id) { conversations = conversations.filter(item => item.id !== id); },
    upsertConversation(item) { conversations = [item, ...conversations.filter(row => row.id !== item.id)]; },
  };
  vm.runInNewContext(fs.readFileSync(path.join(root, file), 'utf8'), {
    Page(config) { definition = config; }, Component(config) { definition = config; },
    getApp: () => app, getCurrentPages: () => [], wx, Date, Math,
    require(module) {
      if (module.endsWith('/theme')) return { themedPage: (definition) => definition };
      if (module.endsWith('/market')) return markets;
      if (module.endsWith('/storage')) return storage;
      if (module.endsWith('/conversation-service')) return {
        createConversation: async () => ({ id: 17 }),
        sendStreamMessage: (_id, content, handlers) => {
          events.push({ sent: content });
          handlers.onChunk({ type: 'content', content: '更新后的回答' });
          handlers.onDone();
          return { abort() {} };
        },
      };
      if (module.endsWith('/markdown')) return require('../utils/markdown');
      if (module.endsWith('/api')) return api;
      throw new Error(`Unexpected dependency ${module}`);
    },
  }, { filename: file });
  const page = { ...definition, ...definition.methods, data: structuredClone(definition.data) };
  page.setData = (patch, callback) => { Object.assign(page.data, patch); if (callback) callback.call(page); };
  return { page, wx, events, records: () => conversations };
}

test('home summary counts all records while preview and deletion remain consistent', () => {
  const records = Array.from({ length: 8 }, (_, i) => ({ id: String(i), agentType: 'a_share', title: '研究' }));
  const { page } = fixture('pages/home/home.js', { records });
  page.onShow();
  assert.equal(page.data.conversationCount, 8);
  assert.equal(page.data.recentConversations.length, 5);
  page.onDeleteRecentConversation({ detail: records[0] });
  assert.equal(page.data.conversationCount, 7);
  assert.equal(page.data.recentConversations.length, 5);
  assert.equal(page.data.recentConversations[0].id, '1');
});

test('home allows trial browsing and offers a login entry', () => {
  const guest = fixture('pages/home/home.js', { authenticated: false, records: [{ id: 'private', title: '旧会话' }] });
  guest.page.onShow();
  assert.equal(guest.page.data.guest, true);
  assert.equal(guest.page.data.conversationCount, 0);
  assert.equal(guest.page.data.recentConversations.length, 0);
  guest.page.openAccountMenu();
  assert.equal(guest.events[0].url, '/pages/login/login');
  const owner = fixture('pages/home/home.js');
  owner.page.onTapMarket({ detail: markets.MARKETS[1] });
  assert.equal(owner.events[0].url, '/pages/market/market?market=us_stock');
});

test('home account menu supports permanent account deletion and purges local conversations', async () => {
  const deletedCalls = [];
  const owner = fixture('pages/home/home.js', {
    records: [{ id: 'c1', agentType: 'us_stock', title: 'Apple' }],
    api: { request: async (opts) => { deletedCalls.push(opts); return { message: 'ok' }; } },
  });
  owner.page.openAccountMenu();
  const sheet = owner.events.find((item) => item && item.itemList);
  assert.deepEqual([...sheet.itemList], ['研究参考与免责声明', '退出登录', '注销账号']);
  await sheet.success({ tapIndex: 2 });
  await new Promise(setImmediate);
  assert.equal(deletedCalls[0].url, '/api/v1/auth/account');
  assert.equal(deletedCalls[0].method, 'DELETE');
  assert.equal(owner.records().length, 0);
  assert.ok(owner.events.includes('logout'));
});

test('opening an agent only displays the welcome message without creating history', async () => {
  const { page, records } = fixture('pages/conversation/conversation.js');
  await page.onLoad({ market: 'us_stock' });
  assert.equal(page.data.market.id, 'us_stock');
  assert.equal(page.data.windowHeight, 724);
  assert.equal(page.data.backendConversationId, 0);
  assert.equal(page.data.messages.length, 1);
  assert.equal(records().length, 0);
});

test('composer handles keyboard opening, dismissal, resize, and malformed events', () => {
  const { page } = fixture('pages/conversation/conversation.js');
  page.onKeyboardHeightChange({ detail: { height: 320 } });
  assert.equal(page.data.keyboardHeight, 320);
  page.onKeyboardHeightChange({ detail: { height: 0 } });
  assert.equal(page.data.keyboardHeight, 0);
  for (const height of [-1, 'invalid', undefined]) {
    page.onKeyboardHeightChange({ detail: { height } });
    assert.equal(page.data.keyboardHeight, 0);
  }
  page.onResize({ size: { windowHeight: 500 } });
  assert.equal(page.data.windowHeight, 500);
  page.onKeyboardHeightChange({ detail: { height: 280 } });
  assert.equal(page.data.keyboardHeight, 280);
  page.onInputBlur();
  assert.equal(page.data.keyboardHeight, 0);
});

test('streaming cannot open a destructive conversation menu', () => {
  const { page, events } = fixture('pages/conversation/conversation.js');
  page.data.isLoading = true;
  page.openMenu();
  assert.equal(events.length, 0);
  page.data.isLoading = false;
  page.openMenu();
  events[0].success({ tapIndex: 0 });
  assert.equal(events[1].url, '/pages/home/home');
});

test('clearing a conversation removes history, and regenerate keeps one user question', async () => {
  const user = { id: 'u', role: 'user', content: '分析苹果' };
  const answer = { id: 'a', role: 'assistant', content: '原回答', isStreaming: false };
  const { page, records, events } = fixture('pages/conversation/conversation.js', {
    records: [{ id: 'saved', agentType: 'us_stock', messages: [user, answer] }],
  });
  page.setData({ market: markets.getMarketById('us_stock'), conversationId: 'saved', backendConversationId: 17,
    messages: [user, answer] });
  await page.onRegenerate();
  assert.equal(page.data.messages.filter((item) => item.role === 'user').length, 1);
  assert.equal(page.data.messages[1].content, '更新后的回答');
  page.openMenu();
  events.find((item) => item.itemList)?.success({ tapIndex: 1 });
  assert.equal(records().length, 0);
  assert.equal(page.data.conversationId, '');
});

test('native catchtap copy accepts a WeChat event without DOM stopPropagation', () => {
  const { page, events } = fixture('components/message-bubble/message-bubble.js');
  page.properties = { message: { content: '研究结果' } };
  page.copyContent({});
  assert.equal(events[0].data, '研究结果');
});

test('Markdown formatting escapes HTML while preserving headings, lists, and emphasis', () => {
  const { renderMarkdown } = require('../utils/markdown');
  const html = renderMarkdown('# 结论\n- **增长** <script>alert(1)</script>');
  assert.match(html, /font-weight:600/);
  assert.match(html, /<strong>增长<\/strong>/);
  assert.doesNotMatch(html, /<script>/);
});

test('financial paragraphs keep bounded spacing and indent only prose', () => {
  const { renderMarkdown } = require('../utils/markdown');
  const html = renderMarkdown('\n\n第一段。\n\n\n第二段。\n\n# 估值\n- 风险', { indentParagraphs: true });
  assert.equal((html.match(/text-indent:2em/g) || []).length, 2);
  assert.doesNotMatch(html, /<br\/>/);
  assert.match(html, /<p style="font-weight:600[^>]+>估值/);
});

test('investment page loads three-market watchlist and research thesis cards without exchange accounts', async () => {
  const calls = [];
  const api = { request: async ({ url }) => {
    calls.push(url);
    if (url.endsWith('/watchlist/all')) return [
      { id: 'AAPL', symbol: 'AAPL', market: 'us_stock', name: 'Apple' },
      { id: 'BTC', symbol: 'BTC', market: 'crypto', name: 'LegacyCrypto' },
    ];
    if (url.endsWith('/stocks/theses')) return [
      { id: 1, market: 'us_stock', stock_code: 'AAPL', symbol: 'AAPL', stock_name: 'Apple', bull_thesis: '服务业务高粘性', invalidation: '活跃设备数停滞', baseline_price: 210, check_status: 'intact' },
    ];
    if (url.endsWith('/price-alerts')) return { alerts: [], email: '', mailer_configured: false };
    throw new Error(`Unexpected ${url}`);
  } };
  const { page } = fixture('pages/invest/invest.js', { api });
  await page.refresh();
  assert.equal(page.data.visibleStocks.length, 1);
  assert.equal(page.data.visibleStocks[0].id, 'AAPL');
  assert.equal(page.data.visibleStocks[0].thesisStatusLabel, '逻辑维持');
  assert.equal(page.data.visibleTheses.length, 1);
  assert.deepEqual([...calls].sort(), ['/api/v1/stocks/watchlist/all', '/api/v1/stocks/theses', '/api/v1/price-alerts'].sort());
});

test('roundtable does not persist a welcome-only session and preserves speaker events', async () => {
  const calls = [];
  const api = {
    request: async () => ({ id: 29 }),
    streamRequest: ({ onChunk, onDone, data }) => {
      calls.push(data);
      onChunk({ type: 'agent_start', agent_id: 'value', content: '' });
      onChunk({ type: 'content', agent_id: 'value', content: '**估值**' });
      onDone();
      return { abort() {} };
    },
  };
  const { page, records } = fixture('pages/roundtable/roundtable.js', { api });
  page.onLoad({});
  assert.equal(records().length, 0);
  page.onInput({ detail: { value: '@价值派 分析苹果' } });
  await page.send();
  assert.equal(calls[0].participants[0], 'value');
  assert.equal(page.data.messages[2].name, '价值派');
  assert.match(page.data.messages[2].html, /<strong>估值<\/strong>/);
  assert.equal(records().length, 1);
});

test('roundtable composer follows the keyboard and resets after blur and resize', () => {
  const { page } = fixture('pages/roundtable/roundtable.js');
  page.onLoad({});
  page.onKeyboardHeightChange({ detail: { height: 320 } });
  assert.equal(page.data.keyboardHeight, 320);
  page.onKeyboardHeightChange({ detail: { height: 9999 } });
  assert.equal(page.data.keyboardHeight, page.data.windowHeight);
  page.onInputBlur();
  assert.equal(page.data.keyboardHeight, 0);
  page.onKeyboardHeightChange({ detail: { height: 320 } });
  page.onResize({ size: { windowHeight: 500 } });
  assert.equal(page.data.windowHeight, 500);
  assert.equal(page.data.keyboardHeight, 320);
  page.onHide();
  assert.equal(page.data.keyboardHeight, 0);
});

test('market overview loads indices and scoped watchlist', async () => {
  const api = { request: async ({ url }) => url.includes('/indices')
    ? [{ id: 'sh000001', name: '上证指数', value: 3000 }]
    : [{ id: 'sh600519', market: 'a_share', name: '贵州茅台' }] };
  const { page } = fixture('pages/market/market.js', { api });
  page.setData({ market: markets.getMarketById('a_share') });
  await page.refresh();
  assert.equal(page.data.indices[0].name, '上证指数');
  assert.equal(page.data.stocks[0].id, 'sh600519');
});

test('company research loads quote, K-line, news, thesis and financial data independently', async () => {
  const api = { request: async ({ url, method }) => {
    if (url.includes('/fundamentals')) return { eps: 2, financial_reports: [] };
    if (url.includes('/price-alerts')) return { alerts: [] };
    if (url.includes('/quote')) return { current_price: 123 };
    if (url.includes('/news')) return [{ id: 'n1', title: '公司新闻' }];
    if (url.includes('/watchlist/all')) return [];
    if (url.includes('/stocks/theses') && (!method || method === 'GET')) return [{ id: 3, bull_thesis: '品牌壁垒', invalidation: '批价持续倒挂', baseline_price: 1500, check_status: 'watch' }];
    if (url.includes('/stocks/risk-check')) return { content: '### 1. 估值风险\n终端动销承压' };
    if (url.includes('/kline')) return [{ open: 1, close: 2, low: 1, high: 2 }];
    throw new Error(`Unexpected ${url}`);
  } };
  const { page } = fixture('pages/research/research.js', { api });
  page.setData({ market: 'a_share', code: 'sh600519', name: '贵州茅台' });
  await page.refresh();
  assert.equal(page.data.quote.current_price, 123);
  assert.equal(page.data.candles.length, 1);
  assert.equal(page.data.news[0].title, '公司新闻');
  assert.equal(page.data.fundamentals.eps, 2);
  assert.equal(page.data.bullDraft, '品牌壁垒');
  assert.equal(page.data.thesisStatusLabel, '需重点观察');
  await page.runColdWater();
  assert.match(page.data.coldWaterHTML, /估值风险/);
});

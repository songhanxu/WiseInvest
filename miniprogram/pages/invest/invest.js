const { themedPage } = require('../../utils/theme');
const { request } = require('../../utils/api');
const { MARKETS, getMarketById } = require('../../utils/market');

const base = '/api/v1';
const key = (stock) => `${stock.market}:${stock.id}`;
const ALLOWED_MARKETS = new Set(MARKETS.map((item) => item.id));

function statusLabel(status) {
  if (status === 'intact') return '逻辑维持';
  if (status === 'watch') return '需重点观察';
  if (status === 'challenged') return '触发证伪警示';
  return '待核对';
}

Page(themedPage({
  data: {
    mode: 'watchlist',
    filter: 'all',
    markets: [{ id: 'all', displayName: '全部' }, ...MARKETS],
    searchMarkets: [{ id: 'all', displayName: '全部市场' }, ...MARKETS],
    stocks: [],
    visibleStocks: [],
    theses: [],
    visibleTheses: [],
    searchMarket: 'all',
    searchMarketIndex: 0,
    query: '',
    results: [],
    alertEmail: '',
    mailerConfigured: false,
    alerts: [],
    busy: false,
    error: '',
    guest: true,
  },
  searchTimer: null,

  onShow() { const guest = !getApp().isAuthenticated(); this.setData({ guest }); if (!guest) this.refresh(); },
  goLogin() { wx.navigateTo({ url: '/pages/login/login' }); },
  onUnload() { if (this.searchTimer) clearTimeout(this.searchTimer); },
  onPullDownRefresh() { this.refresh().finally(() => wx.stopPullDownRefresh()); },

  async refresh() {
    if (!getApp().isAuthenticated()) return [];
    this.setData({ busy: true, error: '' });
    const tasks = await Promise.allSettled([
      request({ url: `${base}/stocks/watchlist/all`, needAuth: true }),
      request({ url: `${base}/stocks/theses`, needAuth: true }),
      request({ url: `${base}/price-alerts`, needAuth: true }),
    ]);
    const [rawStocks, rawTheses, alerts] = tasks.map((result) => (result.status === 'fulfilled' ? result.value : null));
    const theses = Array.isArray(rawTheses)
      ? rawTheses
          .filter((row) => ALLOWED_MARKETS.has(row.market))
          .map((row) => ({
            ...row,
            marketLabel: getMarketById(row.market).displayName,
            statusLabel: statusLabel(row.check_status),
          }))
      : [];
    const thesisMap = new Map(theses.map((row) => [`${row.market}:${String(row.stock_code).toLowerCase()}`, row]));
    const stocks = Array.isArray(rawStocks)
      ? rawStocks
          .filter((row) => ALLOWED_MARKETS.has(row.market))
          .map((row) => {
            const matched = thesisMap.get(`${row.market}:${String(row.id).toLowerCase()}`);
            return {
              ...row,
              marketLabel: getMarketById(row.market).displayName,
              bullThesis: matched ? matched.bull_thesis : '',
              thesisStatusLabel: matched ? matched.statusLabel : '',
            };
          })
      : [];

    this.setData({
      stocks,
      theses,
      alerts: alerts && Array.isArray(alerts.alerts) ? alerts.alerts : [],
      alertEmail: alerts ? alerts.email || '' : '',
      mailerConfigured: !!(alerts && alerts.mailer_configured),
      busy: false,
      error: tasks[0].status === 'rejected' ? tasks[0].reason.message : '',
    });
    this.applyFilter();
    return tasks;
  },

  setMode(e) { this.setData({ mode: e.currentTarget.dataset.mode }); },
  setFilter(e) { this.setData({ filter: e.currentTarget.dataset.market }, () => this.applyFilter()); },
  applyFilter() {
    const { stocks, theses, filter } = this.data;
    this.setData({
      visibleStocks: filter === 'all' ? stocks : stocks.filter((row) => row.market === filter),
      visibleTheses: filter === 'all' ? theses : theses.filter((row) => row.market === filter),
    });
  },
  onQuery(e) {
    const query = e.detail.value || '';
    this.setData({ query });
    if (this.searchTimer) clearTimeout(this.searchTimer);
    if (!query.trim()) { this.setData({ results: [] }); return; }
    this.searchTimer = setTimeout(() => this.search(query), 280);
  },
  setSearchMarket(e) {
    const index = Number(e.detail.value);
    this.setData({ searchMarket: this.data.searchMarkets[index].id, searchMarketIndex: index }, () => this.onQuery({ detail: { value: this.data.query } }));
  },
  async search(query) {
    try {
      const markets = this.data.searchMarket === 'all' ? MARKETS.map((item) => item.id) : [this.data.searchMarket];
      const responses = await Promise.allSettled(markets.map((market) => request({ url: `${base}/stocks/search?q=${encodeURIComponent(query)}&market=${market}` })));
      const results = responses.flatMap((result) => (result.status === 'fulfilled' && Array.isArray(result.value) ? result.value : []));
      if (query === this.data.query) this.setData({ results: Array.isArray(results) ? results.slice(0, 12) : [] });
    } catch (error) { this.setData({ error: error.message, results: [] }); }
  },
  async addStock(e) {
    const stock = this.data.results[e.currentTarget.dataset.index];
    if (!stock) return;
    try {
      await request({ url: `${base}/stocks/watchlist`, method: 'POST', needAuth: true,
        data: { stock_code: stock.id, symbol: stock.symbol, name: stock.name, market: stock.market } });
      this.setData({ query: '', results: [] });
      await this.refresh();
    } catch (error) { this.setData({ error: error.message }); }
  },
  async removeStock(e) {
    const stock = this.data.stocks.find((row) => key(row) === e.currentTarget.dataset.key);
    if (!stock) return;
    try {
      await request({ url: `${base}/stocks/watchlist`, method: 'DELETE', needAuth: true,
        data: { stock_code: stock.id, market: stock.market } });
      await this.refresh();
    } catch (error) { this.setData({ error: error.message }); }
  },
  openResearch(e) {
    const stock = this.data.stocks.find((row) => key(row) === e.currentTarget.dataset.key);
    if (!stock) return;
    wx.navigateTo({ url: `/pages/research/research?market=${stock.market}&code=${encodeURIComponent(stock.id)}&name=${encodeURIComponent(stock.name)}&symbol=${encodeURIComponent(stock.symbol || '')}` });
  },
  openThesisResearch(e) {
    const item = this.data.visibleTheses[e.currentTarget.dataset.index];
    if (!item) return;
    wx.navigateTo({ url: `/pages/research/research?market=${item.market}&code=${encodeURIComponent(item.stock_code)}&name=${encodeURIComponent(item.stock_name)}&symbol=${encodeURIComponent(item.symbol || '')}` });
  },
  onEmail(e) { this.setData({ alertEmail: e.detail.value || '' }); },
  async saveEmail() {
    try {
      await request({ url: `${base}/price-alerts/settings`, method: 'PUT', needAuth: true, data: { email: this.data.alertEmail.trim() } });
      wx.showToast({ title: '邮箱已保存', icon: 'success' });
    } catch (error) { this.setData({ error: error.message }); }
  },
}));

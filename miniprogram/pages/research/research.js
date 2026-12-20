const { themedPage } = require('../../utils/theme');
const { request } = require('../../utils/api');
const { getMarketById } = require('../../utils/market');
const { renderMarkdown } = require('../../utils/markdown');

const metricLabels = { revenue: '营业收入', net_income: '净利润', operating_income: '营业利润', assets: '总资产', liabilities: '总负债', operating_cash_flow: '经营现金流', diluted_eps: '摊薄每股收益' };

function thesisStatusText(status) {
  if (status === 'intact') return '逻辑维持';
  if (status === 'watch') return '需重点观察';
  if (status === 'challenged') return '触发证伪警示';
  return '待核对';
}

Page(themedPage({
  data: {
    market: '', code: '', name: '', symbol: '', fundamentals: null, reports: [], insight: null,
    insightHTML: '', insightCurrent: false, sources: [], targetPrice: '', alert: null, loading: true, error: '',
    quote: null, news: [], candles: [], period: '1d', watched: false,
    guest: true, marketLabel: '', showDataDetails: false, showReports: false, showNews: false,
    reportCardHTML: '', reportCardBusy: false,
    coldWaterHTML: '', coldWaterBusy: false,
    thesis: null, bullDraft: '', invalidationDraft: '', thesisStatusLabel: '', thesisSummaryHTML: '',
    savingThesis: false, verifyingThesis: false,
  },
  pollTimer: null,
  onLoad(options) {
    this.setData({ market: options.market || '', code: decodeURIComponent(options.code || ''), name: decodeURIComponent(options.name || ''), symbol: decodeURIComponent(options.symbol || ''), guest: !getApp().isAuthenticated() });
    this.setData({ marketLabel: getMarketById(this.data.market).displayName });
    this.refresh();
  },
  onUnload() { if (this.pollTimer) clearTimeout(this.pollTimer); },
  onPullDownRefresh() { this.refresh().finally(() => wx.stopPullDownRefresh()); },
  async refresh() {
    this.setData({ loading: true, error: '' });
    const { market, code } = this.data;
    const tasks = await Promise.allSettled([
      request({ url: `/api/v1/stocks/fundamentals?market=${market}&code=${encodeURIComponent(code)}` }),
      request({ url: '/api/v1/price-alerts', needAuth: true }),
      request({ url: `/api/v1/stocks/quote?market=${market}&code=${encodeURIComponent(code)}` }),
      request({ url: `/api/v1/stocks/news?market=${market}&code=${encodeURIComponent(code)}&name=${encodeURIComponent(this.data.name)}` }),
      request({ url: '/api/v1/stocks/watchlist/all', needAuth: true }),
      request({ url: `/api/v1/stocks/theses?market=${market}&code=${encodeURIComponent(code)}`, needAuth: true }),
    ]);
    const fundamentals = tasks[0].status === 'fulfilled' ? tasks[0].value : null;
    const reports = fundamentals && Array.isArray(fundamentals.financial_reports) ? fundamentals.financial_reports.map((report) => ({
      ...report, displayForm: report.kind === 'earnings_release' ? '8-K 业绩公告' : report.form,
      metricRows: Object.keys(report.metrics || {}).map((key) => ({ label: metricLabels[key] || key.replace(/_/g, ' '), ...report.metrics[key] })),
    })) : [];
    const alerts = tasks[1].status === 'fulfilled' ? tasks[1].value.alerts || [] : [];
    const alert = alerts.find((row) => row.holding_id === `watchlist:${market}:${code}`) || null;
    const quote = tasks[2].status === 'fulfilled' ? tasks[2].value : null;
    const news = tasks[3].status === 'fulfilled' && Array.isArray(tasks[3].value) ? tasks[3].value : [];
    const watchlist = tasks[4].status === 'fulfilled' && Array.isArray(tasks[4].value) ? tasks[4].value : [];
    const theses = tasks[5].status === 'fulfilled' && Array.isArray(tasks[5].value) ? tasks[5].value : [];
    const thesis = theses[0] || null;
    this.setData({
      fundamentals, reports, alert, targetPrice: alert ? String(alert.target_price) : '', loading: false,
      quote, news, watched: watchlist.some((item) => item.market === market && item.id === code),
      thesis,
      bullDraft: thesis ? thesis.bull_thesis : this.data.bullDraft,
      invalidationDraft: thesis ? (thesis.invalidation || '') : this.data.invalidationDraft,
      thesisStatusLabel: thesis ? thesisStatusText(thesis.check_status) : '',
      thesisSummaryHTML: thesis && thesis.check_summary ? renderMarkdown(thesis.check_summary, { indentParagraphs: true }) : '',
      error: tasks[0].status === 'rejected' ? tasks[0].reason.message : '',
    });
    await this.loadKline();
    if (market === 'us_stock' && this.data.watched && reports.length) await this.loadInsight();
  },
  async loadKline() {
    try {
      const { market, code, period } = this.data;
      const candles = await request({ url: `/api/v1/stocks/kline?market=${market}&code=${encodeURIComponent(code)}&period=${period}&limit=80` });
      this.setData({ candles: Array.isArray(candles) ? candles : [] }, () => this.drawKline());
    } catch (_) { this.setData({ candles: [] }); }
  },
  setPeriod(e) { this.setData({ period: e.currentTarget.dataset.period }, () => this.loadKline()); },
  drawKline() {
    if (!this.data.candles.length || !wx.createCanvasContext || !wx.createSelectorQuery) return;
    wx.createSelectorQuery().in(this).select('#kline').boundingClientRect((rect) => {
      if (!rect || !rect.width) return;
      const ctx = wx.createCanvasContext('kline', this);
      const candles = this.data.candles.slice(-60);
      const width = rect.width; const height = rect.height;
      const min = Math.min(...candles.map((item) => item.low));
      const max = Math.max(...candles.map((item) => item.high));
      const range = max - min || 1;
      const y = (price) => 10 + (max - price) / range * (height - 20);
      const step = width / candles.length;
      ctx.clearRect(0, 0, width, height);
      candles.forEach((item, index) => {
        const up = item.close >= item.open;
        ctx.setStrokeStyle(up ? '#bb5a4b' : '#328269');
        ctx.setFillStyle(up ? '#bb5a4b' : '#328269');
        const x = index * step + step / 2;
        ctx.beginPath(); ctx.moveTo(x, y(item.high)); ctx.lineTo(x, y(item.low)); ctx.stroke();
        const top = y(Math.max(item.open, item.close));
        const body = Math.max(1, Math.abs(y(item.open) - y(item.close)));
        ctx.fillRect(x - Math.max(1, step * 0.28), top, Math.max(2, step * 0.56), body);
      });
      ctx.draw();
    }).exec();
  },
  async addToWatchlist() {
    if (!getApp().isAuthenticated()) { this.goLogin(); return; }
    try {
      await request({ url: '/api/v1/stocks/watchlist', method: 'POST', needAuth: true,
        data: { stock_code: this.data.code, symbol: this.data.symbol || this.data.code, name: this.data.name, market: this.data.market } });
      this.setData({ watched: true, error: '' });
      if (this.data.market === 'us_stock' && this.data.reports.length) await this.loadInsight();
    } catch (error) { this.setData({ error: error.message }); }
  },
  openAgent() { wx.navigateTo({ url: `/pages/conversation/conversation?market=${this.data.market}` }); },
  openRoundtable() {
    const prompt = `@排雷派 @主持人 请站在反方“魔鬼代言人”视角给 ${this.data.name}（${this.data.symbol || this.data.code}）泼盆冷水：重点挑刺估值透支、财务隐患、竞争逆风与核心证伪指标。`;
    wx.navigateTo({ url: `/pages/roundtable/roundtable?prompt=${encodeURIComponent(prompt)}` });
  },
  async runFinancialCheckup() {
    if (!getApp().isAuthenticated()) { this.goLogin(); return; }
    if (this.data.reportCardBusy) return;
    this.setData({ reportCardBusy: true, error: '' });
    try {
      const resp = await request({
        url: '/api/v1/stocks/financial-checkup',
        method: 'POST',
        needAuth: true,
        data: { market: this.data.market, stock_code: this.data.code, name: this.data.name },
      });
      this.setData({ reportCardHTML: renderMarkdown(resp.content || '', { indentParagraphs: true }) });
    } catch (error) {
      this.setData({ error: error.message || '生成财报成绩单失败' });
    } finally {
      this.setData({ reportCardBusy: false });
    }
  },
  async runColdWater() {
    if (!getApp().isAuthenticated()) { this.goLogin(); return; }
    if (this.data.coldWaterBusy) return;
    this.setData({ coldWaterBusy: true, error: '' });
    try {
      const resp = await request({
        url: '/api/v1/stocks/risk-check',
        method: 'POST',
        needAuth: true,
        data: { market: this.data.market, stock_code: this.data.code, name: this.data.name },
      });
      this.setData({ coldWaterHTML: renderMarkdown(resp.content || '', { indentParagraphs: true }) });
    } catch (error) {
      this.setData({ error: error.message || '生成反方排雷失败' });
    } finally {
      this.setData({ coldWaterBusy: false });
    }
  },
  onBullInput(e) { this.setData({ bullDraft: e.detail.value || '' }); },
  onInvalidationInput(e) { this.setData({ invalidationDraft: e.detail.value || '' }); },
  async saveThesis() {
    if (!getApp().isAuthenticated()) { this.goLogin(); return; }
    const bull = (this.data.bullDraft || '').trim();
    if (!bull) { this.setData({ error: '请填写核心关注理由' }); return; }
    this.setData({ savingThesis: true, error: '' });
    try {
      const saved = await request({
        url: '/api/v1/stocks/theses',
        method: 'PUT',
        needAuth: true,
        data: {
          market: this.data.market,
          stock_code: this.data.code,
          symbol: this.data.symbol || this.data.code,
          stock_name: this.data.name,
          bull_thesis: bull,
          invalidation: (this.data.invalidationDraft || '').trim(),
          baseline_price: this.data.quote && this.data.quote.current_price > 0 ? this.data.quote.current_price : undefined,
        },
      });
      this.setData({
        thesis: saved,
        thesisStatusLabel: thesisStatusText(saved.check_status),
      });
      wx.showToast({ title: '逻辑卡已保存', icon: 'success' });
    } catch (error) {
      this.setData({ error: error.message || '保存逻辑卡失败' });
    } finally {
      this.setData({ savingThesis: false });
    }
  },
  async verifyThesis() {
    if (!getApp().isAuthenticated()) { this.goLogin(); return; }
    const bull = (this.data.bullDraft || '').trim();
    if (!bull) { this.setData({ error: '请先填写并保存关注理由' }); return; }
    this.setData({ verifyingThesis: true, error: '' });
    try {
      if (!this.data.thesis || this.data.thesis.bull_thesis !== bull || (this.data.thesis.invalidation || '') !== (this.data.invalidationDraft || '').trim()) {
        await this.saveThesis();
      }
      const verified = await request({
        url: '/api/v1/stocks/theses/check',
        method: 'POST',
        needAuth: true,
        data: { market: this.data.market, stock_code: this.data.code },
      });
      this.setData({
        thesis: verified,
        thesisStatusLabel: thesisStatusText(verified.check_status),
        thesisSummaryHTML: verified.check_summary ? renderMarkdown(verified.check_summary, { indentParagraphs: true }) : '',
      });
    } catch (error) {
      this.setData({ error: error.message || 'AI 逻辑核对失败' });
    } finally {
      this.setData({ verifyingThesis: false });
    }
  },
  async loadInsight() {
    try {
      const response = await request({ url: '/api/v1/stocks/watchlist/filing-insights', needAuth: true });
      const insight = (response.insights || {})[this.data.code] || null;
      const current = !!(insight && insight.status === 'ready' && this.data.reports[0] && insight.accession === this.data.reports[0].accession);
      this.setData({ insight, insightCurrent: current, insightHTML: renderMarkdown(current && insight.content, { indentParagraphs: true }), sources: current ? insight.sources || [] : [] });
      if (this.pollTimer) clearTimeout(this.pollTimer);
      if (insight && insight.status === 'pending') this.pollTimer = setTimeout(() => this.loadInsight(), 5000);
    } catch (error) { this.setData({ error: error.message }); }
  },
  async retryInsight() {
    if (!getApp().isAuthenticated()) { this.goLogin(); return; }
    try {
      await request({ url: '/api/v1/stocks/watchlist/filing-insights/refresh', method: 'POST', needAuth: true,
        data: { code: this.data.code, retry: true, accession: this.data.insight && this.data.insight.accession } });
      await this.loadInsight();
    } catch (error) { this.setData({ error: error.message }); }
  },
  toggleReports() { this.setData({ showReports: !this.data.showReports }); },
  toggleNews() { this.setData({ showNews: !this.data.showNews }); },
  toggleDataDetails() { this.setData({ showDataDetails: !this.data.showDataDetails }); },
  onTargetPrice(e) { this.setData({ targetPrice: e.detail.value || '' }); },
  goLogin() { wx.navigateTo({ url: '/pages/login/login' }); },
  async saveAlert() {
    if (!this.data.watched) { this.setData({ error: '请先加入自选，再设置价格提醒' }); return; }
    const target = Number(this.data.targetPrice);
    if (!Number.isFinite(target) || target <= 0) { this.setData({ error: '请输入有效的目标价格' }); return; }
    try {
      const alert = await request({ url: '/api/v1/price-alerts', method: 'PUT', needAuth: true,
        data: { account_id: 'watchlist', holding_id: `watchlist:${this.data.market}:${this.data.code}`, target_price: target, direction: 'auto' } });
      this.setData({ alert, error: '' }); wx.showToast({ title: '提醒已保存', icon: 'success' });
    } catch (error) { this.setData({ error: error.message }); }
  },
  async removeAlert() {
    try {
      await request({ url: `/api/v1/price-alerts?holding_id=${encodeURIComponent(`watchlist:${this.data.market}:${this.data.code}`)}`, method: 'DELETE', needAuth: true });
      this.setData({ alert: null, targetPrice: '' });
    } catch (error) { this.setData({ error: error.message }); }
  },
  copySource(e) {
    const url = e.currentTarget.dataset.url;
    if (url && /^https?:\/\//.test(url)) wx.setClipboardData({ data: url });
  },
}));

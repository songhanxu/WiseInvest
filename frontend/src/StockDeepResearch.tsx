import { useEffect, useMemo, useRef, useState } from "react";
import { AlertTriangle, BookOpenCheck, ChevronDown, ChevronUp, ExternalLink, FileSpreadsheet, Loader2, RefreshCw, Users, X } from "lucide-react";
import { requestJson } from "./App";
import type { AnalysisResponse, KLinePoint, MarketId, NewsItem, StockQuote } from "./App";
import { ChatMarkdown } from "./ChatMarkdown";
import { technicalOverview } from "./research";
import { thesisStatusMeta } from "./ThesisLibraryPanel";
import type { ResearchThesisRecord } from "./ThesisLibraryPanel";

const number = (value: number | null) => value == null ? "—" : new Intl.NumberFormat("zh-CN", { maximumFractionDigits: Math.abs(value) < 1 ? 6 : 2 }).format(value);
const stance = (value?: string) => value === "bullish" ? "基本面偏积极" : value === "bearish" ? "风险偏高" : "中性观察";
const tone = (value?: string) => value === "bullish" || value === "positive" ? "green" : value === "bearish" || value === "negative" ? "red" : "muted";

export function StockDeepResearch({
  apiBase,
  token,
  market,
  stock,
  period,
  candles,
  loading,
  analysis,
  analysisLoading,
  error,
  onReload,
  onAskAI,
  onAskRoundtable,
  onNeedToken,
}: {
  apiBase: string;
  token: string;
  market: MarketId;
  stock: StockQuote;
  period: string;
  candles: KLinePoint[];
  loading: boolean;
  analysis: AnalysisResponse | null;
  analysisLoading: boolean;
  error: string;
  onReload: () => void;
  onAskAI: (prompt: string) => void;
  onAskRoundtable: (prompt?: string) => void;
  onNeedToken: () => void;
}) {
  const [expanded, setExpanded] = useState(false);
  const [reportCard, setReportCard] = useState("");
  const [reportBusy, setReportBusy] = useState(false);
  const [coldWater, setColdWater] = useState("");
  const [coldWaterBusy, setColdWaterBusy] = useState(false);
  const [featureError, setFeatureError] = useState("");

  const [thesis, setThesis] = useState<ResearchThesisRecord | null>(null);
  const [bullDraft, setBullDraft] = useState("");
  const [invalidationDraft, setInvalidationDraft] = useState("");
  const [savingThesis, setSavingThesis] = useState(false);
  const [verifyingThesis, setVerifyingThesis] = useState(false);
  const [thesisMessage, setThesisMessage] = useState("");

  const overview = useMemo(() => technicalOverview(candles), [candles]);
  const context = `${stock.name}（${stock.symbol}，${market}），当前参考价 ${stock.current_price} ${stock.currency || ""}`;
  const roundtablePrompt = `请主持圆桌审视：${context}。请价值派、景气派与排雷派分别评估商业模式与财报含金量、行业周期预期差以及潜在风险死穴，最后由主持人汇总 3 个看多支点 vs 3 个风险死穴及下季关键验证指标。`;
  const coldWaterRoundtablePrompt = `@排雷派 @主持人 请站在反方“魔鬼代言人”角度给 ${stock.name}（${stock.symbol}）泼盆冷水：重点挑刺当前估值预期透支、财务隐患、竞争恶化风险与核心证伪指标。`;

  useEffect(() => {
    setReportCard("");
    setColdWater("");
    setFeatureError("");
    setThesis(null);
    setBullDraft("");
    setInvalidationDraft("");
    setThesisMessage("");
    if (!token) return;
    let active = true;
    requestJson<ResearchThesisRecord[]>(
      apiBase,
      `/api/v1/stocks/theses?market=${encodeURIComponent(market)}&code=${encodeURIComponent(stock.id)}`,
      token
    )
      .then(rows => {
        if (!active || !Array.isArray(rows) || !rows.length) return;
        setThesis(rows[0]);
        setBullDraft(rows[0].bull_thesis);
        setInvalidationDraft(rows[0].invalidation || "");
      })
      .catch(() => {});
    return () => { active = false; };
  }, [apiBase, token, market, stock.id]);

  const runFinancialCheckup = async () => {
    if (!token) { onNeedToken(); return; }
    if (reportBusy) return;
    setReportBusy(true); setFeatureError("");
    try {
      const res = await requestJson<{ content: string }>(apiBase, "/api/v1/stocks/financial-checkup", token, {
        method: "POST",
        body: JSON.stringify({ market, stock_code: stock.id, name: stock.name }),
      });
      setReportCard(res.content || "");
    } catch (err) {
      setFeatureError(err instanceof Error ? err.message : "生成财报成绩单失败");
    } finally { setReportBusy(false); }
  };

  const runColdWater = async () => {
    if (!token) { onNeedToken(); return; }
    if (coldWaterBusy) return;
    setColdWaterBusy(true); setFeatureError("");
    try {
      const res = await requestJson<{ content: string }>(apiBase, "/api/v1/stocks/risk-check", token, {
        method: "POST",
        body: JSON.stringify({ market, stock_code: stock.id, name: stock.name }),
      });
      setColdWater(res.content || "");
    } catch (err) {
      setFeatureError(err instanceof Error ? err.message : "生成反方排雷失败");
    } finally { setColdWaterBusy(false); }
  };

  const saveThesisCard = async () => {
    if (!token) { onNeedToken(); return; }
    const bull = bullDraft.trim();
    if (!bull || savingThesis) return;
    setSavingThesis(true); setThesisMessage(""); setFeatureError("");
    try {
      const saved = await requestJson<ResearchThesisRecord>(apiBase, "/api/v1/stocks/theses", token, {
        method: "PUT",
        body: JSON.stringify({
          market,
          stock_code: stock.id,
          symbol: stock.symbol,
          stock_name: stock.name,
          bull_thesis: bull,
          invalidation: invalidationDraft.trim(),
          baseline_price: stock.current_price > 0 ? stock.current_price : undefined,
        }),
      });
      setThesis(saved);
      setThesisMessage("研究逻辑卡已保存");
    } catch (err) {
      setFeatureError(err instanceof Error ? err.message : "保存逻辑卡失败");
    } finally { setSavingThesis(false); }
  };

  const verifyThesisCard = async () => {
    if (!token) { onNeedToken(); return; }
    if (verifyingThesis) return;
    setVerifyingThesis(true); setThesisMessage(""); setFeatureError("");
    try {
      if (!thesis || thesis.bull_thesis !== bullDraft.trim() || (thesis.invalidation || "") !== invalidationDraft.trim()) {
        await saveThesisCard();
      }
      const verified = await requestJson<ResearchThesisRecord>(apiBase, "/api/v1/stocks/theses/check", token, {
        method: "POST",
        body: JSON.stringify({ market, stock_code: stock.id }),
      });
      setThesis(verified);
      setThesisMessage("已结合最新公开数据完成逻辑核对");
    } catch (err) {
      setFeatureError(err instanceof Error ? err.message : "AI 逻辑核对失败");
    } finally { setVerifyingThesis(false); }
  };

  const statusMeta = thesis ? thesisStatusMeta(thesis.check_status) : null;

  return <>
    <section className="surface-card deep-research">
      <div className="research-section-heading">
        <div>
          <h3>公司深度体检与反方排雷</h3>
          <p>一手财报成绩单 · 反方泼冷水排雷 · 多周期走势概览</p>
        </div>
        <button type="button" className="research-text-button" onClick={onReload} disabled={analysisLoading} aria-label="重新获取个股分析">
          <RefreshCw size={13} className={analysisLoading ? "spin" : ""} />重新获取
        </button>
      </div>

      <div style={{ display: "flex", gap: 10, flexWrap: "wrap", marginBottom: 14 }}>
        <button type="button" className="research-text-button" onClick={() => void runFinancialCheckup()} disabled={reportBusy}>
          {reportBusy ? <Loader2 size={14} className="spin" /> : <FileSpreadsheet size={14} />}
          {reportCard ? "刷新财报成绩单" : "生成财报与基本面成绩单"}
        </button>
        <button type="button" className="research-text-button" onClick={() => void runColdWater()} disabled={coldWaterBusy}>
          {coldWaterBusy ? <Loader2 size={14} className="spin" /> : <AlertTriangle size={14} />}
          {coldWater ? "重新泼冷水排雷" : "帮我泼盆冷水（反方排雷）"}
        </button>
        <button type="button" className="research-text-button" onClick={() => onAskRoundtable(coldWaterRoundtablePrompt)}>
          <Users size={14} /> 圆桌反方辩论
        </button>
      </div>

      {featureError && <p className="form-note danger" role="alert">{featureError}</p>}

      {reportCard && (
        <article className="deep-analysis-report" style={{ marginBottom: 16, paddingBottom: 14, borderBottom: "1px solid var(--line)" }}>
          <h4>财报与基本面成绩单</h4>
          <ChatMarkdown content={reportCard} />
        </article>
      )}

      {coldWater && (
        <article className="deep-analysis-report" style={{ marginBottom: 16, paddingBottom: 14, borderBottom: "1px solid var(--line)" }}>
          <h4>反方泼冷水 · 风险排雷清单</h4>
          <ChatMarkdown content={coldWater} />
        </article>
      )}

      <div className="technical-overview" aria-label="技术概览">
        <div><span>均线结构 · {period}</span><strong>{loading ? "加载中" : overview.trend}</strong><small>MA5 {number(overview.ma5)} · MA20 {number(overview.ma20)}</small></div>
        <div><span>偏离度</span><strong>{loading ? "—" : overview.last != null && overview.ma20 != null ? `${number((overview.last / overview.ma20 - 1) * 100)}%` : "—"}</strong><small>当前周期收盘价相对 MA20</small></div>
        <div><span>量能比</span><strong>{loading || overview.volumeRatio == null ? "—" : `${number(overview.volumeRatio)}×`}</strong><small>最新一根 / 前 20 根平均量</small></div>
      </div>
      <p className="research-data-caption">基于当前{period} K 线计算，仅供历史波动观察参考。{!loading && overview.ma20 == null ? "至少需要 20 根有效 K 线计算均线。" : ""}</p>
      <div className="deep-analysis-content">
        {error && <p className="form-note danger" role="alert">{error}{analysis?.detail ? "，保留上次分析。" : ""}</p>}
        {analysisLoading && !analysis?.detail ? <div className="research-loading" role="status"><Loader2 size={16} className="spin" /><span>正在整理综合研究摘要…</span></div> : analysis?.detail ? <>
          <div className="analysis-summary"><span className={`badge ${tone(analysis.conclusion)}`}>{stance(analysis.conclusion)}</span><h4>{analysis.summary || "综合研究摘要已就绪"}</h4></div>
          <button type="button" className="research-text-button analysis-expand" aria-expanded={expanded} aria-controls="stock-deep-report" onClick={() => setExpanded(value => !value)}>{expanded ? "收起综合研究" : "展开综合研究"}{expanded ? <ChevronUp size={14} /> : <ChevronDown size={14} />}</button>
          {expanded && <article id="stock-deep-report" className="deep-analysis-report"><ChatMarkdown content={analysis.detail} /></article>}
        </> : <p className="research-empty" role="status">{analysis?.summary || "暂未取得有效摘要，稍后可重新获取。"}</p>}
      </div>
      <div className="deep-research-actions">
        <button type="button" className="research-text-button" onClick={() => onAskAI(`结合最新公开财务与市场数据，对${context}做进一步基本面与风险拆解；缺失数据请明确说明，不给具体买卖指令。`)}>继续追问</button>
        <button type="button" className="research-text-button" onClick={() => onAskRoundtable(roundtablePrompt)}><Users size={14} />交给投研圆桌</button>
      </div>
    </section>

    <section className="surface-card" style={{ display: "grid", gap: 12 }}>
      <div className="research-section-heading">
        <div>
          <h3><BookOpenCheck size={16} style={{ verticalAlign: "text-bottom", marginRight: 6 }} />我的研究逻辑卡</h3>
          <p>记下你关注 {stock.name} 的核心支点与证伪红线，后续用最新财报与新闻核验逻辑是否维持</p>
        </div>
        {statusMeta && <span className={`badge ${statusMeta.tone}`}>{statusMeta.label}</span>}
      </div>

      {thesis && thesis.baseline_price > 0 && (
        <span style={{ fontSize: 12, color: "var(--muted)" }}>记录时基准价：{thesis.baseline_price.toFixed(2)}</span>
      )}

      <div style={{ display: "grid", gap: 10 }}>
        <textarea
          rows={2}
          value={bullDraft}
          onChange={event => setBullDraft(event.target.value)}
          placeholder="核心关注理由：例如核心业务壁垒稳固、新产品带动毛利率持续改善…"
          style={{ width: "100%", padding: 10, borderRadius: 8, border: "1px solid var(--line)", background: "var(--panel)", color: "var(--text)", fontSize: 13 }}
        />
        <textarea
          rows={2}
          value={invalidationDraft}
          onChange={event => setInvalidationDraft(event.target.value)}
          placeholder="证伪条件（选填）：出现什么财务恶化或行业信号说明当初判断错了…"
          style={{ width: "100%", padding: 10, borderRadius: 8, border: "1px solid var(--line)", background: "var(--panel)", color: "var(--text)", fontSize: 13 }}
        />
      </div>

      <div style={{ display: "flex", gap: 12, alignItems: "center", flexWrap: "wrap" }}>
        <button type="button" className="research-text-button" onClick={() => void saveThesisCard()} disabled={savingThesis || !bullDraft.trim()}>
          {savingThesis ? "保存中…" : "保存逻辑卡"}
        </button>
        {(thesis || bullDraft.trim()) && (
          <button type="button" className="research-text-button" onClick={() => void verifyThesisCard()} disabled={verifyingThesis || savingThesis || !bullDraft.trim()}>
            {verifyingThesis ? <><Loader2 size={13} className="spin" /> AI 正在核对逻辑…</> : "AI 核对当初逻辑"}
          </button>
        )}
        {thesisMessage && <span className="form-note">{thesisMessage}</span>}
      </div>

      {thesis?.check_summary && (
        <article className="deep-analysis-report" style={{ borderTop: "1px solid var(--line)", paddingTop: 12 }}>
          <ChatMarkdown content={thesis.check_summary} />
        </article>
      )}
    </section>
  </>;
}

function articleURL(value: string) {
  try { const url = new URL(value); return ["http:", "https:"].includes(url.protocol) ? url.href : undefined; } catch { return undefined; }
}

export function StockNews({ apiBase, token, stock, market, news, loading, error, onReload, onAskAI }: {
  apiBase: string; token: string; stock: StockQuote; market: MarketId; news: NewsItem[]; loading: boolean; error?: string; onReload?: () => void; onAskAI: (prompt: string) => void;
}) {
  const [selected, setSelected] = useState<NewsItem | null>(null);
  return <section className="surface-card stock-news">
    <div className="research-section-heading"><div><h3>相关资讯</h3><p>点击查看事件摘要与 AI 深入解读</p></div>{onReload && <button type="button" className="research-text-button" disabled={loading} onClick={onReload} aria-label="更新个股资讯"><RefreshCw size={13} className={loading ? "spin" : ""} />更新资讯</button>}</div>
    {error && <p className="form-note danger" role="alert">{error}{news.length ? "，保留上次资讯。" : ""}</p>}
    {loading && !news.length ? <div className="research-loading" role="status"><Loader2 size={16} className="spin" />正在获取资讯…</div> : news.length ? <div className="news-list">{news.slice(0, 12).map(item => <button type="button" key={item.id} className="news-card news-detail-button" onClick={() => setSelected(item)}><div><span className={`badge ${tone(item.sentiment)}`}>{item.sentiment === "positive" ? "利好" : item.sentiment === "negative" ? "利空" : "中性"}</span><span>{item.source || "资讯"}</span></div><h3>{item.title}</h3><p>{item.summary || "查看事件详情与解读"}</p><small>{item.time}</small></button>)}</div> : <div className="empty-state">暂无相关资讯</div>}
    {selected && <NewsDetail key={selected.id} apiBase={apiBase} token={token} stock={stock} market={market} news={selected} onClose={() => setSelected(null)} onAskAI={onAskAI} />}
  </section>;
}

function NewsDetail({ apiBase, token, stock, market, news, onClose, onAskAI }: { apiBase: string; token: string; stock: StockQuote; market: MarketId; news: NewsItem; onClose: () => void; onAskAI: (prompt: string) => void }) {
  const modal = useRef<HTMLDialogElement>(null);
  const [enhanced, setEnhanced] = useState<{ summary?: string; analysis?: string; sentiment?: string }>(news);
  const [busy, setBusy] = useState(!news.analysis);
  const [error, setError] = useState("");
  const [revision, setRevision] = useState(0);
  useEffect(() => {
    const element = modal.current;
    element?.showModal();
    return () => element?.close();
  }, []);
  useEffect(() => {
    if (news.analysis && revision === 0) return;
    const controller = new AbortController();
    setBusy(true); setError("");
    const query = new URLSearchParams({ news_id: news.id, code: stock.id, market, name: stock.name, title: news.title, summary: news.summary || "", source: news.source || "" });
    requestJson<{ summary?: string; analysis?: string; sentiment?: string }>(apiBase, `/api/v1/stocks/news/enhance?${query}`, token, { signal: controller.signal })
      .then(result => { if (!controller.signal.aborted) { setEnhanced({ ...news, ...result }); if (!result.analysis?.trim()) setError("后端暂未返回有效解读，可以稍后重试。"); } })
      .catch(err => { if (!controller.signal.aborted) setError(err instanceof Error ? err.message : "资讯解读暂不可用"); })
      .finally(() => { if (!controller.signal.aborted) setBusy(false); });
    return () => controller.abort();
  }, [apiBase, token, stock.id, stock.name, market, news.id, revision]);
  const url = articleURL(news.url);
  return <dialog ref={modal} className="research-news-dialog" aria-labelledby="news-detail-title" onCancel={onClose} onClick={event => { if (event.target === event.currentTarget) onClose(); }}>
    <div className="research-news-modal"><header><span>资讯解读 · {stock.symbol}</span><button type="button" className="research-icon-button" aria-label="关闭资讯详情" onClick={onClose}><X size={18} /></button></header>
      <h2 id="news-detail-title">{news.title}</h2><div className="research-news-meta"><span>{news.source || "来源未注明"}</span><time>{news.time}</time>{url && <a href={url} target="_blank" rel="noopener noreferrer">查看原文<ExternalLink size={12} /></a>}</div>
      <section><h3>事件摘要</h3><ChatMarkdown content={enhanced.summary || news.summary || "暂无摘要"} /></section>
      <section><div className="research-section-heading"><h3>AI 深入解读</h3><button type="button" className="research-text-button" disabled={busy} onClick={() => setRevision(value => value + 1)}><RefreshCw size={12} className={busy ? "spin" : ""} />重新获取</button></div>{busy ? <div className="research-loading" role="status"><Loader2 size={15} className="spin" />正在分析事件背景、影响与风险…</div> : enhanced.analysis ? <ChatMarkdown content={enhanced.analysis} /> : <p className="research-empty">暂未取得有效解读。</p>}{error && <p className="form-note danger" role="alert">{error}</p>}</section>
      <footer><button type="button" className="research-text-button" onClick={() => { onClose(); onAskAI(`请分析这则事件对${stock.name}（${stock.symbol}）基本面的影响：${news.title}\n已有摘要：${enhanced.summary || news.summary || "暂无"}\n请区分已知事实、推测和待核验信息，不给买卖指令。`); }}>就此事件继续追问</button></footer>
    </div>
  </dialog>;
}

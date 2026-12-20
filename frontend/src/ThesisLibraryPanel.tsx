import { useCallback, useEffect, useState } from "react";
import { BookOpenCheck, CheckCircle2, AlertTriangle, ShieldAlert, Clock, Loader2, RefreshCw, Trash2 } from "lucide-react";
import { requestJson } from "./App";
import type { Market, MarketId, StockQuote } from "./App";
import { ChatMarkdown } from "./ChatMarkdown";

export type ResearchThesisRecord = {
  id: number;
  market: MarketId;
  stock_code: string;
  symbol: string;
  stock_name: string;
  bull_thesis: string;
  invalidation: string;
  baseline_price: number;
  baseline_pe?: number;
  check_status: "unverified" | "intact" | "watch" | "challenged" | string;
  check_summary?: string;
  checked_at?: string;
  updated_at?: string;
};

export function thesisStatusMeta(status?: string) {
  switch (status) {
    case "intact":
      return { label: "逻辑维持", tone: "green", Icon: CheckCircle2 };
    case "watch":
      return { label: "需重点观察", tone: "muted", Icon: AlertTriangle };
    case "challenged":
      return { label: "触发证伪警示", tone: "red", Icon: ShieldAlert };
    default:
      return { label: "待 AI 核对", tone: "muted", Icon: Clock };
  }
}

export function ThesisLibraryPanel({
  apiBase,
  token,
  markets,
  isActive = true,
  onOpenStock,
  onNeedToken,
}: {
  apiBase: string;
  token: string;
  markets: Market[];
  isActive?: boolean;
  onOpenStock: (market: Market, stock: StockQuote) => void;
  onNeedToken: () => void;
}) {
  const [theses, setTheses] = useState<ResearchThesisRecord[]>([]);
  const [filter, setFilter] = useState<MarketId | "all">("all");
  const [loading, setLoading] = useState(false);
  const [verifyingKey, setVerifyingKey] = useState("");
  const [expandedKey, setExpandedKey] = useState("");
  const [error, setError] = useState("");

  const load = useCallback(async () => {
    if (!token) {
      setTheses([]);
      return;
    }
    setLoading(true);
    setError("");
    try {
      const rows = await requestJson<ResearchThesisRecord[]>(apiBase, "/api/v1/stocks/theses", token);
      setTheses(Array.isArray(rows) ? rows : []);
    } catch (err) {
      setError(err instanceof Error ? err.message : "读取研究逻辑卡失败");
    } finally {
      setLoading(false);
    }
  }, [apiBase, token]);

  useEffect(() => {
    if (isActive && token) void load();
  }, [isActive, token, load]);

  const handleVerify = async (row: ResearchThesisRecord) => {
    const key = `${row.market}:${row.stock_code}`;
    setVerifyingKey(key);
    setError("");
    try {
      const updated = await requestJson<ResearchThesisRecord>(apiBase, "/api/v1/stocks/theses/check", token, {
        method: "POST",
        body: JSON.stringify({ market: row.market, stock_code: row.stock_code }),
      });
      setTheses(prev => prev.map(item => (item.id === updated.id ? updated : item)));
      setExpandedKey(key);
    } catch (err) {
      setError(err instanceof Error ? err.message : "AI 逻辑核对失败");
    } finally {
      setVerifyingKey("");
    }
  };

  const handleDelete = async (row: ResearchThesisRecord) => {
    setError("");
    try {
      await requestJson(
        apiBase,
        `/api/v1/stocks/theses?market=${encodeURIComponent(row.market)}&code=${encodeURIComponent(row.stock_code)}`,
        token,
        { method: "DELETE" }
      );
      setTheses(prev => prev.filter(item => item.id !== row.id));
    } catch (err) {
      setError(err instanceof Error ? err.message : "删除逻辑卡失败");
    }
  };

  if (!token) {
    return (
      <section className="workspace">
        <div className="surface-card empty-state" style={{ padding: 36, textAlign: "center" }}>
          <BookOpenCheck size={28} />
          <h3>研究逻辑卡库</h3>
          <p>记下你关注一家上市公司的核心理由与证伪红线。登录后即可同步并随时由 AI 对照最新财报与新闻核验逻辑是否动摇。</p>
          <button type="button" className="primary-button" onClick={onNeedToken} style={{ marginTop: 14 }}>
            登录账户
          </button>
        </div>
      </section>
    );
  }

  const visible = filter === "all" ? theses : theses.filter(item => item.market === filter);

  return (
    <section className="workspace">
      <div className="profile-header">
        <div>
          <p className="eyebrow">THESIS TRACKER</p>
          <h2>研究逻辑卡库</h2>
          <p>记录“当初为什么关注它”与“什么情况下说明看错”，用最新公开财报与新闻持续核验。</p>
        </div>
        <button type="button" className="research-text-button" onClick={() => void load()} disabled={loading}>
          <RefreshCw size={14} className={loading ? "spin" : ""} /> 刷新
        </button>
      </div>

      <div style={{ display: "flex", gap: 8, marginBottom: 18, flexWrap: "wrap" }}>
        <button type="button" className={`chip ${filter === "all" ? "active" : ""}`} onClick={() => setFilter("all")}>
          全部 ({theses.length})
        </button>
        {markets.map(m => (
          <button key={m.id} type="button" className={`chip ${filter === m.id ? "active" : ""}`} onClick={() => setFilter(m.id)}>
            {m.displayName}
          </button>
        ))}
      </div>

      {error && <p className="form-note danger" role="alert">{error}</p>}

      {loading && !theses.length ? (
        <div className="surface-card research-loading"><Loader2 size={16} className="spin" /> 正在读取研究逻辑卡…</div>
      ) : visible.length === 0 ? (
        <div className="surface-card empty-state" style={{ padding: 32 }}>
          <h3>暂无研究逻辑卡</h3>
          <p>在「总览」或「自选列表」点开任意 A 股、美股或港股公司，在个股深度研究区即可写下你的第一张研究逻辑卡。</p>
        </div>
      ) : (
        <div style={{ display: "grid", gap: 16 }}>
          {visible.map(item => {
            const key = `${item.market}:${item.stock_code}`;
            const meta = thesisStatusMeta(item.check_status);
            const marketObj = markets.find(m => m.id === item.market) || markets[0];
            const isVerifying = verifyingKey === key;
            const isExpanded = expandedKey === key;

            return (
              <article key={item.id} className="surface-card" style={{ display: "grid", gap: 12 }}>
                <div style={{ display: "flex", justifyContent: "space-between", alignItems: "flex-start", gap: 12 }}>
                  <div>
                    <button
                      type="button"
                      className="research-text-button"
                      style={{ fontSize: 17, fontWeight: 600, padding: 0 }}
                      onClick={() =>
                        onOpenStock(marketObj, {
                          id: item.stock_code,
                          symbol: item.symbol,
                          name: item.stock_name,
                          market: item.market,
                          current_price: item.baseline_price || 0,
                          change: 0,
                          change_percent: 0,
                          volume: 0,
                          high: 0,
                          low: 0,
                          open: 0,
                          previous_close: 0,
                        })
                      }
                    >
                      {item.stock_name} ({item.symbol})
                    </button>
                    <div style={{ fontSize: 12, color: "var(--muted)", marginTop: 4 }}>
                      {marketObj.displayName}
                      {item.baseline_price > 0 ? ` · 记录时基准价 ${item.baseline_price.toFixed(2)}` : ""}
                    </div>
                  </div>
                  <span className={`badge ${meta.tone}`}>{meta.label}</span>
                </div>

                <div style={{ display: "grid", gap: 6, fontSize: 13, lineHeight: 1.65 }}>
                  <div><strong>核心关注理由：</strong>{item.bull_thesis}</div>
                  {item.invalidation && <div style={{ color: "var(--muted)" }}><strong>证伪红线：</strong>{item.invalidation}</div>}
                </div>

                <div style={{ display: "flex", alignItems: "center", gap: 14, flexWrap: "wrap" }}>
                  <button type="button" className="research-text-button" onClick={() => void handleVerify(item)} disabled={isVerifying}>
                    {isVerifying ? <><Loader2 size={13} className="spin" /> 正在核对最新财报与资讯…</> : "AI 核对当初逻辑"}
                  </button>
                  {item.check_summary && (
                    <button type="button" className="research-text-button" onClick={() => setExpandedKey(isExpanded ? "" : key)}>
                      {isExpanded ? "收起核对报告" : "查看最近一次核对报告"}
                    </button>
                  )}
                  <button type="button" className="research-text-button" style={{ marginLeft: "auto", color: "var(--muted)" }} onClick={() => void handleDelete(item)}>
                    <Trash2 size={13} /> 删除
                  </button>
                </div>

                {isExpanded && item.check_summary && (
                  <div className="deep-analysis-report" style={{ borderTop: "1px solid var(--line)", paddingTop: 12 }}>
                    <ChatMarkdown content={item.check_summary} />
                  </div>
                )}
              </article>
            );
          })}
        </div>
      )}
    </section>
  );
}

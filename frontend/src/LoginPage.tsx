import { FormEvent, useEffect, useState } from "react";
import { ArrowLeft, ArrowRight, BarChart3, Eye, EyeOff, Loader2, LockKeyhole, Mail, Moon, Phone, Sun, UserRound } from "lucide-react";

export type AuthUser = { id: number; username?: string; email?: string; phone?: string; display_name: string; avatar?: string };
type AuthResponse = { token: string; user: AuthUser };
type Contact = "email" | "phone";
type LoginMethod = "password" | "code";
type LegalDoc = "terms" | "privacy" | "disclaimer";

const LEGAL_COPY: Record<LegalDoc, { title: string; paragraphs: string[] }> = {
  terms: {
    title: "用户服务协议",
    paragraphs: [
      "一、服务定位：慧投（WiseInvest）是一款面向个人研究者的公开市场信息整理与辅助阅读工具，提供公开行情查阅、财报摘要整理与研究问答记录同步功能。",
      "二、非投资咨询声明：本服务不具备证券、期货或基金投资咨询机构资质，不提供任何荐股、买卖指令、代客理财或交易执行服务。由算法或人工智能生成的任何文字、图表、摘要均仅供个人学习与信息整理参考。",
      "三、账号使用与注销：您应妥善保管账号与密码，并可随时在「账户与设置」中永久注销账号并删除关联数据。"
    ]
  },
  privacy: {
    title: "隐私政策",
    paragraphs: [
      "一、信息收集范围：仅在您主动注册或绑定联系方式时收集账号名、邮箱或手机号，密码仅以单向哈希（bcrypt）保存；登录态仅用于同步您主动创建的自选列表、价格提醒与研究对话。",
      "二、信息使用与第三方接口：当您主动发起 AI 研究问答或财报摘要整理时，查询问题将发送至模型接口以生成回复。我们不会出售您的个人信息，亦不进行跨站广告追踪。",
      "三、数据删除权利：您可在登录后进入「账户与设置 → 注销账号」一键永久删除账号及云端关联的自选、价格提醒与对话数据。"
    ]
  },
  disclaimer: {
    title: "研究参考与免责声明",
    paragraphs: [
      "1. 本站展示的公开行情、财务指标、资讯及 AI 研究摘要均源自公开渠道或算法自动整理，可能存在延迟、遗漏或模型误差，请以交易所及上市公司官方披露公告为准。",
      "2. 本站所有输出内容仅供个人研究学习参考，在任何情况下均不构成对任何证券或资产的买入、卖出或持有建议。",
      "3. 市场有风险，决策需谨慎，用户应独立判断并自行承担全部风险。"
    ]
  }
};

function contactKind(value: string): Contact | null {
  const text = value.trim();
  if (/^1[3-9]\d{9}$/.test(text)) return "phone";
  if (/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(text)) return "email";
  return null;
}

export function LoginPage({ apiBase, theme, onToggleTheme, onSuccess, onBack }: {
  apiBase: string;
  theme: "light" | "dark";
  onToggleTheme: () => void;
  onSuccess: (result: AuthResponse) => void;
  onBack: () => void;
}) {
  const [mode, setMode] = useState<"login" | "register" | "reset">("login");
  const [method, setMethod] = useState<LoginMethod>("password");
  const [registerContact, setRegisterContact] = useState<Contact>("email");
  const [identifier, setIdentifier] = useState("");
  const [accountName, setAccountName] = useState("");
  const [email, setEmail] = useState("");
  const [phone, setPhone] = useState("");
  const [code, setCode] = useState("");
  const [password, setPassword] = useState("");
  const [confirmation, setConfirmation] = useState("");
  const [showPassword, setShowPassword] = useState(false);
  const [agreed, setAgreed] = useState(true);
  const [legalDoc, setLegalDoc] = useState<LegalDoc | null>(null);
  const [countdown, setCountdown] = useState(0);
  const [sendingCode, setSendingCode] = useState(false);
  const [submitting, setSubmitting] = useState(false);
  const [error, setError] = useState("");

  const isLocal = (hostname: string) => hostname === "localhost" || hostname === "127.0.0.1";
  const pageIsSecure = window.location.protocol === "https:" || isLocal(window.location.hostname);
  let apiIsSecure = false;
  let localTestServer = false;
  try {
    const endpoint = new URL(apiBase, window.location.href);
    apiIsSecure = endpoint.protocol === "https:" || (endpoint.protocol === "http:" && isLocal(endpoint.hostname));
    localTestServer = import.meta.env.DEV && import.meta.env.VITE_ALLOW_HTTP_TEST_LOGIN === "true"
      && isLocal(window.location.hostname) && endpoint.origin === "http://119.91.58.30";
  } catch { /* Invalid endpoints cannot submit credentials. */ }
  const canUseCredentials = pageIsSecure && apiIsSecure;
  const canTestPassword = pageIsSecure && localTestServer && mode === "login" && method === "password" && /^[a-zA-Z0-9][a-zA-Z0-9_.-]{2,31}$/.test(identifier.trim());
  const canSubmit = (canUseCredentials || canTestPassword) && agreed;
  const currentContact = (mode === "register" || mode === "reset") ? registerContact : contactKind(identifier);
  const contactValue = (mode === "register" || mode === "reset") ? (registerContact === "email" ? email : phone) : identifier.trim();
  const validContact = currentContact === "phone" ? /^1[3-9]\d{9}$/.test(contactValue)
    : currentContact === "email" ? contactKind(contactValue) === "email" : false;

  useEffect(() => {
    if (countdown <= 0) return;
    const timer = window.setTimeout(() => setCountdown(countdown - 1), 1000);
    return () => window.clearTimeout(timer);
  }, [countdown]);

  const switchMode = (next: "login" | "register" | "reset") => {
    setMode(next);
    setCode("");
    setPassword("");
    setConfirmation("");
    setError("");
    setCountdown(0);
  };

  const sendCode = async () => {
    if (!canUseCredentials || !validContact || !currentContact || sendingCode || countdown > 0) return;
    setSendingCode(true);
    setError("");
    const path = currentContact === "phone" ? "phone/send-code" : "email/send-code";
    const body = currentContact === "phone" ? { phone: contactValue } : { email: contactValue.trim().toLowerCase() };
    try {
      const response = await fetch(`${apiBase}/api/v1/auth/${path}`, {
        method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body)
      });
      const result = await response.json() as { error?: string };
      if (!response.ok) throw new Error(result.error || "验证码发送失败");
      setCountdown(60);
    } catch (cause) {
      setError(cause instanceof TypeError ? "无法连接服务，请检查网络后重试" : cause instanceof Error ? cause.message : "验证码发送失败");
    } finally { setSendingCode(false); }
  };

  const submit = async (event: FormEvent<HTMLFormElement>) => {
    event.preventDefault();
    if (!agreed) {
      setError("请先阅读并同意《用户服务协议》《隐私政策》与《免责声明》");
      return;
    }
    if (submitting || !canSubmit) return;
    if ((mode === "register" || mode === "reset") && password !== confirmation) {
      setError("两次输入的密码不一致");
      return;
    }
    if (mode === "login" && method === "code" && !validContact) {
      setError("验证码登录请填写已绑定的邮箱或手机号");
      return;
    }
    setSubmitting(true);
    setError("");
    let path: string;
    let body: Record<string, string | boolean>;
    if (mode === "register") {
      path = "register";
      body = { username: accountName.trim(), password, code };
      body[registerContact] = contactValue.trim();
    } else if (mode === "reset") {
      path = "password/reset";
      body = { password, code };
      body[registerContact] = contactValue.trim();
    } else if (method === "password") {
      path = "login";
      const value = identifier.trim();
      body = { identifier: value, username: value, password };
    } else {
      path = currentContact === "phone" ? "phone/login" : "email/login";
      body = currentContact === "phone" ? { phone: contactValue, code, create: false } : { email: contactValue.trim().toLowerCase(), code };
    }
    try {
      const response = await fetch(`${apiBase}/api/v1/auth/${path}`, {
        method: "POST", headers: { "Content-Type": "application/json" }, body: JSON.stringify(body)
      });
      const result = await response.json() as AuthResponse & { error?: string };
      if (!response.ok) throw new Error(result.error || "暂时无法完成请求，请稍后重试");
      if (!result.token || !result.user) throw new Error("服务返回了无效的登录结果");
      onSuccess(result);
    } catch (cause) {
      setError(cause instanceof TypeError ? "无法连接服务，请检查网络后重试" : cause instanceof Error ? cause.message : "暂时无法完成请求");
    } finally { setSubmitting(false); }
  };

  return (
    <main className="login-page">
      <div className="login-layout">
        <section className="login-intro" aria-label="慧投介绍">
          <button className="login-brand" type="button" onClick={onBack} aria-label="返回慧投首页">
            <span className="login-brand-mark"><BarChart3 size={21} strokeWidth={1.8} /></span>
            <span>慧投 <small>WiseInvest</small></span>
          </button>
          <div className="login-intro-copy">
            <p className="login-kicker">YOUR RESEARCH SPACE</p>
            <h1>把市场信息，<br />整理成自己的判断。</h1>
            <p>跨市场观察、财报研究与 AI 分析，集中在一个清晰的工作空间。</p>
          </div>
          <div className="login-intro-foot"><span>研究有据</span><i /><span>决策有度</span></div>
        </section>

        <section className="login-content">
          <div className="login-header-actions">
            <button type="button" className="login-theme-toggle" onClick={onToggleTheme} aria-label={theme === "dark" ? "切换到浅色模式" : "切换到深色模式"} title={theme === "dark" ? "浅色模式" : "深色模式"}>{theme === "dark" ? <Sun size={17} /> : <Moon size={17} />}</button>
            <button type="button" className="login-back" onClick={onBack}><ArrowLeft size={16} /> 先试用</button>
          </div>
          <div className="login-card">
            <p className="login-kicker">WISEINVEST ACCOUNT</p>
            <h2>{mode === "register" ? "创建账户" : mode === "reset" ? "找回密码" : "欢迎回来"}</h2>
            <p className="login-description">
              {mode === "register" ? "选择邮箱或手机号注册，设置同一个账号密码。"
                : mode === "reset" ? "验证已绑定的邮箱或手机号后，重新设置登录密码。"
                : "账号、邮箱或手机号都能登录同一个账户。"}
            </p>
            {!canUseCredentials && <p className="login-notice">{localTestServer ? "服务器当前使用 HTTP。本机仅开放已有测试账号的密码登录；注册和验证码功能需等待 HTTPS。请勿使用正式密码。" : "当前接口尚未启用 HTTPS；接入正式域名后才能提交账户信息。"}</p>}

            {(mode === "register" || mode === "reset") && <div className="login-methods" role="group" aria-label="验证方式">
              <button type="button" className={registerContact === "email" ? "active" : ""} aria-pressed={registerContact === "email"} onClick={() => { setRegisterContact("email"); setCode(""); setCountdown(0); setError(""); }}>{mode === "reset" ? "邮箱验证" : "邮箱注册"}</button>
              <button type="button" className={registerContact === "phone" ? "active" : ""} aria-pressed={registerContact === "phone"} onClick={() => { setRegisterContact("phone"); setCode(""); setCountdown(0); setError(""); }}>{mode === "reset" ? "手机号验证" : "手机号注册"}</button>
            </div>}

            <form onSubmit={submit} className="login-form">
              {mode === "login" ? <>
                <label htmlFor="login-identifier">账号 / 邮箱 / 手机号</label>
                <div className="login-input"><UserRound size={18} /><input id="login-identifier" type="text" autoComplete="username" placeholder="输入账号名、邮箱或手机号" value={identifier} onChange={(event) => { setIdentifier(event.target.value); setCode(""); setCountdown(0); setError(""); }} required maxLength={254} /></div>
                <div className="login-method-inline" role="group" aria-label="验证方式">
                  <button type="button" className={method === "password" ? "active" : ""} aria-pressed={method === "password"} onClick={() => { setMethod("password"); setError(""); }}>密码登录</button>
                  <button type="button" className={method === "code" ? "active" : ""} aria-pressed={method === "code"} onClick={() => { setMethod("code"); setError(""); }}>验证码登录</button>
                  <button type="button" className="login-forgot-inline" onClick={() => switchMode("reset")}>忘记密码？</button>
                </div>
              </> : <>
                {mode === "register" && <>
                  <label htmlFor="register-account">账号名</label>
                  <div className="login-input"><UserRound size={18} /><input id="register-account" type="text" autoComplete="username" placeholder="3–32 位字母、数字等" value={accountName} onChange={(event) => setAccountName(event.target.value)} required minLength={3} maxLength={32} pattern="[a-zA-Z0-9][a-zA-Z0-9_.-]{2,31}" /></div>
                </>}
                {registerContact === "email" ? <><label htmlFor="register-email">邮箱地址</label><div className="login-input"><Mail size={18} /><input id="register-email" type="email" autoComplete="email" placeholder="name@example.com" value={email} onChange={(event) => { setEmail(event.target.value); setCode(""); setCountdown(0); }} required maxLength={254} /></div></> : <><label htmlFor="register-phone">手机号</label><div className="login-input"><Phone size={18} /><input id="register-phone" type="tel" inputMode="numeric" autoComplete="tel" placeholder="中国大陆手机号" value={phone} onChange={(event) => { setPhone(event.target.value.replace(/\D/g, "").slice(0, 11)); setCode(""); setCountdown(0); }} required pattern="1[3-9][0-9]{9}" /></div></>}
              </>}

              {(mode === "register" || mode === "reset" || method === "code") && <><label htmlFor="login-code">{currentContact === "email" ? "邮箱验证码" : currentContact === "phone" ? "短信验证码" : "验证码"}</label><div className="login-input login-code-input"><LockKeyhole size={18} /><input id="login-code" inputMode="numeric" autoComplete="one-time-code" placeholder="6 位验证码" value={code} onChange={(event) => setCode(event.target.value.replace(/\D/g, "").slice(0, 6))} required pattern="[0-9]{6}" /><button type="button" onClick={sendCode} disabled={sendingCode || countdown > 0 || !validContact || !canUseCredentials}>{countdown > 0 ? `${countdown} 秒` : sendingCode ? "发送中" : "获取验证码"}</button></div>{mode === "login" && !currentContact && <p className="login-helper">验证码登录仅支持已绑定的邮箱或手机号。</p>}</>}
              {(mode === "register" || mode === "reset" || method === "password") && <><label htmlFor="login-password">{mode === "reset" ? "新密码" : "密码"}</label><div className="login-input"><LockKeyhole size={18} /><input id="login-password" type={showPassword ? "text" : "password"} autoComplete={mode === "login" ? "current-password" : "new-password"} placeholder={mode === "login" ? "输入密码" : "至少 10 个字符"} value={password} onChange={(event) => setPassword(event.target.value)} required minLength={mode === "login" ? undefined : 10} maxLength={72} /><button type="button" onClick={() => setShowPassword(!showPassword)} aria-label={showPassword ? "隐藏密码" : "显示密码"}>{showPassword ? <EyeOff size={18} /> : <Eye size={18} />}</button></div></>}
              {(mode === "register" || mode === "reset") && <><label htmlFor="login-confirm">确认密码</label><div className="login-input"><LockKeyhole size={18} /><input id="login-confirm" type={showPassword ? "text" : "password"} autoComplete="new-password" placeholder="再次输入密码" value={confirmation} onChange={(event) => setConfirmation(event.target.value)} required /></div></>}

              <label className="login-agreement">
                <input type="checkbox" checked={agreed} onChange={(event) => setAgreed(event.target.checked)} />
                <span>
                  我已阅读并同意
                  <button type="button" onClick={() => setLegalDoc("terms")}>《用户协议》</button>、
                  <button type="button" onClick={() => setLegalDoc("privacy")}>《隐私政策》</button>与
                  <button type="button" onClick={() => setLegalDoc("disclaimer")}>《免责声明》</button>
                </span>
              </label>

              {error && <p className="login-error" role="alert">{error}</p>}
              <button className="login-submit" type="submit" disabled={submitting || !canSubmit || (mode === "login" && method === "code" && !validContact)}>{submitting ? <><Loader2 className="spin" size={18} /> 请稍候</> : <>{mode === "register" ? "创建并登录" : mode === "reset" ? "重置并登录" : "登录账户"}<ArrowRight size={18} /></>}</button>
            </form>
            <div className="login-switch">
              {mode === "login" ? <>还没有账户？<button type="button" onClick={() => switchMode("register")}>立即注册</button></>
                : mode === "register" ? <>已有账户？<button type="button" onClick={() => switchMode("login")}>返回登录</button></>
                : <>记起密码了？<button type="button" onClick={() => switchMode("login")}>返回登录</button></>}
            </div>
          </div>
          <p className="login-footnote">免责声明：公开市场行情、财报数据与 AI 分析输出仅供个人研究参考，不构成任何证券或投资建议。</p>
        </section>
      </div>

      {legalDoc && (
        <div className="login-legal-backdrop" role="dialog" aria-modal="true" aria-label={LEGAL_COPY[legalDoc].title} onClick={() => setLegalDoc(null)}>
          <div className="login-legal-dialog" onClick={(event) => event.stopPropagation()}>
            <h3>{LEGAL_COPY[legalDoc].title}</h3>
            {LEGAL_COPY[legalDoc].paragraphs.map((item, idx) => <p key={idx}>{item}</p>)}
            <button type="button" className="login-submit" onClick={() => setLegalDoc(null)}>我已了解</button>
          </div>
        </div>
      )}
    </main>
  );
}

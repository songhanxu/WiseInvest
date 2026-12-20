const { themedPage } = require('../../utils/theme');
const { wechatLogin, sendPhoneCode, phoneLogin } = require('../../utils/auth-service');

const LEGAL_DOCS = {
  terms: {
    title: '用户服务协议',
    content: '慧投是一款面向个人研究者的公开市场信息整理与辅助阅读工具，不具备证券投资咨询资质，不提供荐股、买卖建议或交易执行服务。您可随时在首页「账户 → 注销账号」永久删除账号。',
  },
  privacy: {
    title: '隐私政策',
    content: '我们仅在您主动登录或绑定时收集微信标识或手机号，用于同步您创建的自选、提醒与研究对话；发起 AI 问答时问题将发送至模型接口生成回复。您可随时申请永久注销账号并清除云端及本机数据。',
  },
  disclaimer: {
    title: '研究参考与免责声明',
    content: '本小程序展示的公开行情、财务指标与 AI 研究输出仅供个人学习与信息整理参考，可能存在延迟或误差，请以官方公告为准，在任何情况下均不构成投资建议。',
  },
};

Page(themedPage({
  data: {
    isLoading: false,
    mode: 'wechat',
    phone: '',
    code: '',
    codeSent: false,
    countdown: 0,
    agreed: true,
  },

  onUnload() { if (this.codeTimer) clearInterval(this.codeTimer); },

  tryApp() { wx.reLaunch({ url: '/pages/home/home' }); },

  toggleAgree() { this.setData({ agreed: !this.data.agreed }); },

  openLegalDoc(e) {
    const key = e?.currentTarget?.dataset?.doc || 'disclaimer';
    const doc = LEGAL_DOCS[key] || LEGAL_DOCS.disclaimer;
    wx.showModal({
      title: doc.title,
      content: doc.content,
      showCancel: false,
      confirmText: '我已了解',
    });
  },

  ensureAgreed() {
    if (this.data.agreed) return true;
    wx.showToast({ title: '请先阅读并同意协议与免责声明', icon: 'none' });
    return false;
  },

  switchMode() {
    this.setData({ mode: this.data.mode === 'wechat' ? 'phone' : 'wechat' });
  },

  onPhoneInput(e) { this.setData({ phone: e.detail.value || '' }); },
  onCodeInput(e) { this.setData({ code: e.detail.value || '' }); },

  async sendCode() {
    if (!/^1[3-9]\d{9}$/.test(this.data.phone) || this.data.countdown > 0 || this.data.isLoading) {
      wx.showToast({ title: '请输入有效的手机号', icon: 'none' });
      return;
    }
    this.setData({ isLoading: true });
    try {
      await sendPhoneCode(this.data.phone);
      this.setData({ codeSent: true, countdown: 60 });
      this.codeTimer = setInterval(() => {
        const countdown = this.data.countdown - 1;
        this.setData({ countdown });
        if (countdown <= 0) { clearInterval(this.codeTimer); this.codeTimer = null; }
      }, 1000);
      wx.showToast({ title: '验证码已发送', icon: 'none' });
    } catch (error) {
      wx.showToast({ title: error.message || '发送失败', icon: 'none' });
    } finally { this.setData({ isLoading: false }); }
  },

  async loginWithPhone() {
    if (!this.ensureAgreed()) return;
    if (!/^1[3-9]\d{9}$/.test(this.data.phone) || !/^\d{6}$/.test(this.data.code) || this.data.isLoading) return;
    this.setData({ isLoading: true });
    try {
      const resp = await phoneLogin(this.data.phone, this.data.code);
      getApp().setAuth(resp.token, resp.user);
      wx.reLaunch({ url: '/pages/home/home' });
    } catch (error) {
      wx.showToast({ title: error.message || '登录失败', icon: 'none' });
    } finally { this.setData({ isLoading: false }); }
  },

  onShow() {
    const app = getApp();
    if (app.isAuthenticated()) {
      wx.reLaunch({ url: '/pages/home/home' });
    }
  },

  loginWithWeChat() {
    if (!this.ensureAgreed()) return;
    if (this.data.isLoading) return;
    this.setData({ isLoading: true });

    wx.login({
      success: async ({ code }) => {
        try {
          if (!code) throw new Error('微信未返回登录凭证，请重试');
          const resp = await wechatLogin(code);
          const user = resp.user || {};

          getApp().setAuth(resp.token || '', user);

          if (resp.needs_phone_binding) {
            wx.reLaunch({ url: '/pages/phone-binding/phone-binding?fromLogin=1' });
          } else {
            wx.reLaunch({ url: '/pages/home/home' });
          }
        } catch (error) {
          const message = error?.message || '登录失败';
          if (message.includes('当前域名未加入小程序 request 合法域名')) {
            wx.showModal({
              title: '登录失败',
              content: `${message}\n\n请到微信公众平台 -> 开发管理 -> 开发设置 -> 服务器域名，把该域名加入 request 合法域名。`,
              showCancel: false,
            });
          } else {
            wx.showToast({ title: message, icon: 'none' });
          }
        } finally {
          this.setData({ isLoading: false });
        }
      },
      fail: () => {
        this.setData({ isLoading: false });
        wx.showToast({ title: '微信登录失败', icon: 'none' });
      },
    });
  },
}));

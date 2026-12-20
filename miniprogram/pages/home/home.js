const { themedPage } = require('../../utils/theme');
const { MARKETS } = require('../../utils/market');
const { loadConversations, removeConversationById, saveConversations } = require('../../utils/storage');
const { request } = require('../../utils/api');

Page(themedPage({
  data: {
    markets: MARKETS,
    recentConversations: [],
    conversationCount: 0,
    todayLabel: '',
    guest: true,
  },

  onShow() {
    const app = getApp();
    this.setData({ guest: !app.isAuthenticated() });

    this.refreshConversations();
    const today = new Date();
    this.setData({ todayLabel: `${today.getMonth() + 1}月${today.getDate()}日 · ${['周日', '周一', '周二', '周三', '周四', '周五', '周六'][today.getDay()]}` });
  },

  refreshConversations() {
    if (!getApp().isAuthenticated()) {
      this.setData({ recentConversations: [], conversationCount: 0 });
      return;
    }
    const conversations = loadConversations();
    this.setData({ recentConversations: conversations.slice(0, 5), conversationCount: conversations.length });
  },

  openAccountMenu() {
    if (!getApp().isAuthenticated()) { wx.navigateTo({ url: '/pages/login/login' }); return; }
    wx.showActionSheet({
      itemList: ['研究参考与免责声明', '退出登录', '注销账号'],
      success: ({ tapIndex }) => {
        if (tapIndex === 0) {
          wx.showModal({
            title: '研究参考与免责声明',
            content: '本应用展示的公开行情、财务指标与 AI 分析仅供个人学习与信息整理参考，不构成任何投资建议。',
            showCancel: false,
            confirmText: '我已了解',
          });
          return;
        }
        if (tapIndex === 1) {
          wx.showModal({
            title: '退出登录',
            content: '确认退出当前账号吗？',
            success: ({ confirm }) => {
              if (!confirm) return;
              getApp().clearAuth();
              wx.reLaunch({ url: '/pages/login/login' });
            },
          });
          return;
        }
        if (tapIndex === 2) {
          wx.showModal({
            title: '永久注销账号',
            content: '注销后将永久删除您的账号及云端所有自选列表、价格提醒和研究对话记录，且不可恢复。确认继续吗？',
            confirmColor: '#e5484d',
            success: async ({ confirm }) => {
              if (!confirm) return;
              try {
                await request({ url: '/api/v1/auth/account', method: 'DELETE', needAuth: true });
                if (typeof saveConversations === 'function') saveConversations([]);
                getApp().clearAuth();
                wx.showToast({ title: '账号已注销', icon: 'none' });
                wx.reLaunch({ url: '/pages/login/login' });
              } catch (error) {
                wx.showToast({ title: error?.message || '注销失败，请稍后重试', icon: 'none' });
              }
            },
          });
        }
      },
    });
  },

  onTapMarket(e) {
    const market = e.detail || {};
    wx.navigateTo({
      url: `/pages/market/market?market=${market.id}`,
    });
  },

  openInvest() {
    wx.navigateTo({ url: '/pages/invest/invest' });
  },

  openRoundtable() {
    wx.navigateTo({ url: '/pages/roundtable/roundtable' });
  },

  onTapRecentConversation(e) {
    const conversation = e.detail || {};
    if (conversation.agentType === 'group_chat') {
      wx.navigateTo({ url: `/pages/roundtable/roundtable?conversationId=${conversation.id}` });
      return;
    }
    wx.navigateTo({
      url: `/pages/conversation/conversation?market=${conversation.agentType}&conversationId=${conversation.id}`,
    });
  },

  onDeleteRecentConversation(e) {
    const conversation = e.detail || {};
    wx.showModal({
      title: '删除对话',
      content: '确认删除这条最近对话吗？',
      success: ({ confirm }) => {
        if (!confirm) return;
        removeConversationById(conversation.id);
        this.refreshConversations();
      },
    });
  },
}));

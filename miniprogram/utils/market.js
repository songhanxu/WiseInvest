const MARKETS = [
  {
    id: 'a_share',
    mark: 'A',
    focus: '财报 · 行业 · 排雷',
    displayName: 'A 股',
    subtitle: '沪深北交所',
    description: '财报体检 · 行业景气 · 风险排雷',
    icon: '📈',
    gradientStart: '#B71C1C',
    gradientEnd: '#E53935',
    welcomeMessage: '你好！我是你的 A 股公司与财报研究助手。\n\n我可以帮你拆解上市公司财务质量、梳理行业景气周期、排查估值与经营风险。\n\n想研究哪家公司？',
  },
  {
    id: 'us_stock',
    mark: 'US',
    focus: 'SEC 财报 · 护城河 · 预期差',
    displayName: '美 股',
    subtitle: 'NYSE · NASDAQ',
    description: 'SEC 一手财报 · 商业模式 · 预期差',
    icon: '💵',
    gradientStart: '#0D47A1',
    gradientEnd: '#1976D2',
    welcomeMessage: 'Hi！我是你的美股财报与基本面研究助手。\n\n我可以帮你深读 SEC 财报披露、对比管理层指引预期差以及梳理宏观环境影响。\n\n想研究哪只美股？',
  },
  {
    id: 'hk_stock',
    mark: 'HK',
    focus: '港股财报 · 估值 · 景气',
    displayName: '港 股',
    subtitle: '香港交易所 · HKD',
    description: '港股财报 · 估值比较 · 行业研究',
    icon: '↗',
    gradientStart: '#20534C',
    gradientEnd: '#377C70',
    welcomeMessage: '你好！我是你的港股公开市场研究助手。\n\n可以帮你研读港股上市公司财报、对比商业模式与估值结构、排查潜在风险点。',
  },
];

function getMarketById(id) {
  return MARKETS.find((item) => item.id === id) || MARKETS[0];
}

module.exports = {
  MARKETS,
  getMarketById,
};

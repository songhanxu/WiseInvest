const DEFAULT_PROD_BASE_URL = 'https://hanxusong.asia';

const API_CONFIG = {
  // 生产与体验版固定使用已备案的 HTTPS 域名；开发版可通过本地存储 wiseinvest_dev_api_base 覆盖
  baseURL: DEFAULT_PROD_BASE_URL,
};

function getEnvVersion() {
  try {
    if (typeof wx !== 'undefined' && typeof wx.getAccountInfoSync === 'function') {
      return wx.getAccountInfoSync()?.miniProgram?.envVersion || 'release';
    }
  } catch (_) {}
  if (typeof __wxConfig !== 'undefined' && __wxConfig?.envVersion) {
    return __wxConfig.envVersion;
  }
  return 'release';
}

function getBaseURL() {
  if (getEnvVersion() === 'develop' && typeof wx !== 'undefined' && typeof wx.getStorageSync === 'function') {
    try {
      const override = (wx.getStorageSync('wiseinvest_dev_api_base') || '').trim();
      if (override) {
        return override.replace(/\/$/, '');
      }
    } catch (_) {}
  }
  return API_CONFIG.baseURL.replace(/\/$/, '');
}

module.exports = {
  API_CONFIG,
  getBaseURL,
};

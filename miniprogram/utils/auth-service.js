const { request } = require('./api');

function wechatLogin(code) {
  return request({
    url: '/api/v1/auth/wechat/miniprogram/login',
    method: 'POST',
    data: { code },
  });
}

function sendPhoneCode(phone) {
  return request({
    url: '/api/v1/auth/phone/send-code',
    method: 'POST',
    data: { phone },
  });
}

function phoneLogin(phone, code) {
  return request({ url: '/api/v1/auth/phone/login', method: 'POST', data: { phone, code } });
}

function bindPhone(phone, code) {
  return request({
    url: '/api/v1/auth/phone/bind',
    method: 'POST',
    data: { phone, code },
    needAuth: true,
  });
}

function deleteAccount() {
  return request({
    url: '/api/v1/auth/account',
    method: 'DELETE',
    needAuth: true,
  });
}

module.exports = {
  wechatLogin,
  sendPhoneCode,
  phoneLogin,
  bindPhone,
  deleteAccount,
};

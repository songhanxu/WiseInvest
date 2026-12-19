const { getBaseURL } = require('./config');

function normalizeErrorMessage(errMsg) {
  const raw = errMsg || '网络请求失败';
  if (/url not in domain list/i.test(raw)) {
    const baseURL = getBaseURL();
    return `当前域名未加入小程序 request 合法域名：${baseURL}`;
  }
  return raw;
}

function request({ url, method = 'GET', data, needAuth = false }) {
  const app = getApp();
  if (needAuth && !app?.isAuthenticated()) return Promise.reject(new Error('登录后才能使用，请先登录'));
  const headers = {
    'Content-Type': 'application/json',
  };

  if (needAuth && app?.globalData?.auth?.token) {
    headers.Authorization = `Bearer ${app.globalData.auth.token}`;
  }

  return new Promise((resolve, reject) => {
    wx.request({
      url: `${getBaseURL()}${url}`,
      method,
      data,
      header: headers,
      success: (res) => {
        if (res.statusCode >= 200 && res.statusCode < 300) {
          resolve(res.data);
          return;
        }
        if ((res.header || {})['ngrok-error-code'] === 'ERR_NGROK_3200') {
          reject(new Error('接口隧道当前离线，请启动 ngrok 后重试'));
          return;
        }
        if (res.statusCode === 401 && app && typeof app.clearAuth === 'function') {
          app.clearAuth();
        }
        const msg = (res.data && res.data.error) || `HTTP ${res.statusCode}`;
        reject(new Error(msg));
      },
      fail: (err) => reject(new Error(normalizeErrorMessage(err.errMsg))),
    });
  });
}

function createUTF8StreamDecoder() {
  if (typeof TextDecoder !== 'undefined') {
    try {
      const decoder = new TextDecoder('utf-8');
      return {
        decode(arrayBuffer, flush = false) {
          if (!arrayBuffer || arrayBuffer.byteLength === 0) {
            return flush ? decoder.decode() : '';
          }
          return decoder.decode(new Uint8Array(arrayBuffer), { stream: !flush });
        },
      };
    } catch (_) {}
  }

  // Fallback for runtimes without TextDecoder: hold incomplete trailing UTF-8 bytes across chunks.
  let pending = new Uint8Array(0);
  return {
    decode(arrayBuffer, flush = false) {
      const incoming = arrayBuffer ? new Uint8Array(arrayBuffer) : new Uint8Array(0);
      const merged = new Uint8Array(pending.length + incoming.length);
      merged.set(pending, 0);
      merged.set(incoming, pending.length);

      let validLen = merged.length;
      if (!flush && validLen > 0) {
        // Walk back at most 3 bytes to find an incomplete multi-byte lead byte.
        let i = validLen - 1;
        while (i >= 0 && i >= validLen - 4 && (merged[i] & 0xc0) === 0x80) {
          i -= 1;
        }
        if (i >= 0) {
          const lead = merged[i];
          const expected = (lead & 0x80) === 0 ? 1
            : (lead & 0xe0) === 0xc0 ? 2
            : (lead & 0xf0) === 0xe0 ? 3
            : (lead & 0xf8) === 0xf0 ? 4 : 1;
          if (validLen - i < expected) {
            validLen = i;
          }
        }
      }

      const complete = merged.subarray(0, validLen);
      pending = flush ? new Uint8Array(0) : merged.slice(validLen);

      let binary = '';
      for (let idx = 0; idx < complete.length; idx += 1) {
        binary += String.fromCharCode(complete[idx]);
      }
      try {
        return decodeURIComponent(escape(binary));
      } catch (_) {
        return binary;
      }
    },
  };
}

function createSSEParser({ onChunk, onDone, onError }) {
  const utf8 = createUTF8StreamDecoder();
  let sseBuffer = '';
  let terminated = false;

  const finishDone = () => {
    if (terminated) return;
    terminated = true;
    if (onDone) onDone();
  };

  const finishError = (err) => {
    if (terminated) return;
    terminated = true;
    if (onError) onError(err);
  };

  const processLines = (lines) => {
    for (let i = 0; i < lines.length; i += 1) {
      if (terminated) return;
      const line = (lines[i] || '').replace(/\r$/, '').trim();
      if (!line.startsWith('data:')) continue;

      const payload = line.slice(5).trim();
      if (!payload) continue;
      if (payload === '[DONE]') {
        finishDone();
        return;
      }

      try {
        const json = JSON.parse(payload);
        if (json.error) {
          finishError(new Error(json.error));
          return;
        }
        if (onChunk) {
          onChunk({
            type: json.type || 'content',
            content: json.content || '',
            agent_id: json.agent_id || '',
          });
        }
      } catch (_) {}
    }
  };

  return {
    push(arrayBuffer) {
      if (terminated) return;
      sseBuffer += utf8.decode(arrayBuffer, false);
      const lines = sseBuffer.split('\n');
      sseBuffer = lines.pop() || '';
      processLines(lines);
    },
    end() {
      if (terminated) return;
      sseBuffer += utf8.decode(null, true);
      if (sseBuffer.trim()) {
        processLines(sseBuffer.split('\n'));
      }
      finishDone();
    },
    fail(err) {
      finishError(err);
    },
    isTerminated() {
      return terminated;
    },
  };
}

function streamRequest({ url, data, onChunk, onDone, onError }) {
  const app = getApp();
  if (!app?.isAuthenticated()) {
    if (onError) onError(new Error('登录后才能使用，请先登录'));
    return { abort() {} };
  }
  const headers = {
    'Content-Type': 'application/json',
    Accept: 'text/event-stream',
  };

  if (app?.globalData?.auth?.token) {
    headers.Authorization = `Bearer ${app.globalData.auth.token}`;
  }

  let task = null;
  const parser = createSSEParser({
    onChunk,
    onDone,
    onError: (err) => {
      if (task && typeof task.abort === 'function') {
        try { task.abort(); } catch (_) {}
      }
      if (onError) onError(err);
    },
  });

  task = wx.request({
    url: `${getBaseURL()}${url}`,
    method: 'POST',
    header: headers,
    data,
    enableChunked: true,
    responseType: 'arraybuffer',
    success: (res) => {
      if (res.statusCode < 200 || res.statusCode >= 300) {
        if (res.statusCode === 401 && app && typeof app.clearAuth === 'function') {
          app.clearAuth();
        }
        if ((res.header || {})['ngrok-error-code'] === 'ERR_NGROK_3200') {
          parser.fail(new Error('接口隧道当前离线，请启动 ngrok 后重试'));
          return;
        }
        const msg = res.data?.error || `HTTP ${res.statusCode}`;
        parser.fail(new Error(msg));
        return;
      }
      parser.end();
    },
    fail: (err) => {
      parser.fail(new Error(normalizeErrorMessage(err.errMsg)));
    },
  });

  if (task && task.onChunkReceived) {
    task.onChunkReceived((res) => {
      parser.push(res.data || new ArrayBuffer(0));
    });
  }

  return task;
}

module.exports = {
  request,
  streamRequest,
  createSSEParser,
};

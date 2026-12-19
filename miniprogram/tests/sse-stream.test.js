const test = require('node:test');
const assert = require('node:assert/strict');
const { createSSEParser } = require('../utils/api');

test('createSSEParser decodes multi-byte Chinese characters split across chunks', () => {
  const chunks = [];
  let doneCount = 0;
  let errorCount = 0;

  const parser = createSSEParser({
    onChunk: (c) => chunks.push(c),
    onDone: () => { doneCount += 1; },
    onError: () => { errorCount += 1; },
  });

  const payload = Buffer.from('data: {"type":"content","content":"贵州茅台涨势良好"}\r\ndata: [DONE]\r\n', 'utf8');
  // Split right inside a 3-byte Chinese UTF-8 sequence.
  const splitAt = payload.indexOf(Buffer.from('茅', 'utf8')) + 1;
  parser.push(payload.buffer.slice(payload.byteOffset, payload.byteOffset + splitAt));
  const tail = payload.subarray(splitAt);
  parser.push(tail.buffer.slice(tail.byteOffset, tail.byteOffset + tail.byteLength));
  parser.end();

  assert.equal(errorCount, 0);
  assert.equal(doneCount, 1);
  assert.equal(chunks.length, 1);
  assert.equal(chunks[0].content, '贵州茅台涨势良好');
});

test('createSSEParser does not call onDone after stream error', () => {
  let doneCount = 0;
  let lastError = '';

  const parser = createSSEParser({
    onChunk: () => {},
    onDone: () => { doneCount += 1; },
    onError: (err) => { lastError = err.message; },
  });

  const buf = Buffer.from('data: {"error":"rate limited"}\n', 'utf8');
  parser.push(buf.buffer.slice(buf.byteOffset, buf.byteOffset + buf.byteLength));
  parser.end();

  assert.equal(lastError, 'rate limited');
  assert.equal(doneCount, 0);
});

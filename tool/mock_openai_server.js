// Minimal OpenAI-compatible mock for testing LibreChat locally. Streams words;
// if the last user message contains "calc" and no tool result yet, calls the calculator tool.
const http = require('http');
http.createServer((req, res) => {
  let body = '';
  req.on('data', (c) => (body += c));
  req.on('end', () => {
    if (req.url.endsWith('/models')) {
      res.writeHead(200, { 'content-type': 'application/json' });
      return res.end(JSON.stringify({ object: 'list', data: [{ id: 'mock-1', object: 'model' }] }));
    }
    let j = {};
    try { j = JSON.parse(body || '{}'); } catch {}
    const msgs = j.messages || [];
    const last = msgs[msgs.length - 1] || {};
    const lastUser = [...msgs].reverse().find((m) => m.role === 'user') || {};
    const userText = typeof lastUser.content === 'string' ? lastUser.content : JSON.stringify(lastUser.content);
    const wantsTool = /calc/i.test(userText) && last.role !== 'tool' && (j.tools || []).length;
    const id = 'chatcmpl-' + Date.now();
    const chunk = (delta, finish = null) => `data: ${JSON.stringify({ id, object: 'chat.completion.chunk', created: Math.floor(Date.now() / 1000), model: 'mock-1', choices: [{ index: 0, delta, finish_reason: finish }] })}\n\n`;
    if (!j.stream) {
      res.writeHead(200, { 'content-type': 'application/json' });
      return res.end(JSON.stringify({ id, object: 'chat.completion', model: 'mock-1', choices: [{ index: 0, message: { role: 'assistant', content: 'Mock title' }, finish_reason: 'stop' }], usage: { prompt_tokens: 1, completion_tokens: 1, total_tokens: 2 } }));
    }
    res.writeHead(200, { 'content-type': 'text/event-stream' });
    const parts = [];
    if (wantsTool) {
      const toolName = j.tools[0].function.name;
      parts.push(chunk({ role: 'assistant', tool_calls: [{ index: 0, id: 'call_1', type: 'function', function: { name: toolName, arguments: '' } }] }));
      parts.push(chunk({ tool_calls: [{ index: 0, function: { arguments: '{"input":' } }] }));
      parts.push(chunk({ tool_calls: [{ index: 0, function: { arguments: '"2+2"}' } }] }));
      parts.push(chunk({}, 'tool_calls'));
    } else {
      const reply = last.role === 'tool' ? 'The calculator says 4.' : 'Hello from the **mock** model. You said: ' + userText.slice(0, 60);
      parts.push(chunk({ role: 'assistant', content: '' }));
      for (const w of reply.split(/(\s+)/)) parts.push(chunk({ content: w }));
      parts.push(chunk({}, 'stop'));
    }
    parts.push(`data: ${JSON.stringify({ id, object: 'chat.completion.chunk', model: 'mock-1', choices: [], usage: { prompt_tokens: 5, completion_tokens: 5, total_tokens: 10 } })}\n\n`);
    parts.push('data: [DONE]\n\n');
    let i = 0;
    const t = setInterval(() => { if (i < parts.length) res.write(parts[i++]); else { clearInterval(t); res.end(); } }, 30);
  });
}).listen(4010, () => console.log('mock on 4010'));

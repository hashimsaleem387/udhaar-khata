// A pretend internet connection between the phone and the LOCAL Firestore
// emulator, for integration_test/network_test.dart. The test chooses how
// bad it is:  http://127.0.0.1:8091/<mode>
//   good   everything passes
//   slow   every piece takes 400 ms longer, in both directions
//   dead   connections open, but nothing ever comes through
//   mute   what the phone sends arrives, but every answer is lost
//   cut    connections break off and new ones are refused
import net from 'node:net';
import http from 'node:http';
import fs from 'node:fs';

let mode = 'good';
const open = new Set();
net.createServer((phone) => {
  if (mode === 'cut') return phone.destroy();
  const server = net.connect(8080, '127.0.0.1');
  open.add(phone);
  const pass = (from, to, lostIn) => {
    let due = 0; // keeps the pieces in order when they are delayed
    from.on('data', (piece) => {
      if (lostIn.includes(mode)) return;
      const at = mode === 'slow' ? Date.now() + 400 : Date.now();
      due = Math.max(due, at);
      setTimeout(() => { if (!to.destroyed) to.write(piece); }, due - Date.now());
    });
    from.on('close', () => { open.delete(phone); to.destroy(); });
    from.on('error', () => {});
  };
  pass(phone, server, ['dead']);
  pass(server, phone, ['dead', 'mute']);
}).listen(8090, '127.0.0.1');

// http://127.0.0.1:8091/refuse : the LOCAL emulator refuses to save
// customers; /allow puts the real rules back. Never the real project.
const RULES = fs.readFileSync(new URL('../firestore.rules', import.meta.url), 'utf8');
const setRules = (content) => fetch(
  'http://127.0.0.1:8080/emulator/v1/projects/udhaar-khata-22658:securityRules',
  { method: 'PUT', body: JSON.stringify({ rules: { files: [{ name: 'firestore.rules', content }] } }) });

http.createServer(async (request, response) => {
  if (request.url === '/refuse' || request.url === '/allow') {
    const refuse = request.url === '/refuse';
    const rules = refuse
      ? RULES.replace(/(match \/customers\/\{id\} \{[\s\S]*?allow create: if )/, '$1false && ')
      : RULES;
    const answer = await setRules(rules);
    response.statusCode = answer.status;
    return response.end(await answer.text());
  }
  mode = request.url.slice(1);
  // Pieces were lost: like a real network, those connections are over.
  if (mode === 'cut' || mode === 'good') for (const socket of open) socket.destroy();
  response.end(mode);
}).listen(8091, '127.0.0.1');

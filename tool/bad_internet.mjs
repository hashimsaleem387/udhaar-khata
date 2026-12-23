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

http.createServer((request, response) => {
  mode = request.url.slice(1);
  // Pieces were lost: like a real network, those connections are over.
  if (mode === 'cut' || mode === 'good') for (const socket of open) socket.destroy();
  response.end(mode);
}).listen(8091, '127.0.0.1');

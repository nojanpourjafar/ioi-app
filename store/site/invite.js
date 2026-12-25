// The code sits after the #, so it is never sent to the web server. It is someone else's text:
// used only when it looks exactly like a code, and only ever as text.
const code = location.hash.slice(1).toUpperCase();
if (/^[A-Z0-9]{10}$/.test(code)) {
  document.getElementById('code').textContent = code;
  document.getElementById('open').href = 'ioi://invite/' + code;
  document.getElementById('invite').hidden = false;
  document.getElementById('none').hidden = true;
}
// A second invite link opened in the same tab only changes the part after the #.
addEventListener('hashchange', () => location.reload());

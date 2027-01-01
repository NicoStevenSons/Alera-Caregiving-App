// Node 22+ | node tool/browser-alera.mjs [development-api-origin]
// Use a designated test household. Generating a code changes backend state.
import { createServer } from 'node:http';

const api = new URL(process.argv[2] || 'http://127.0.0.1:8000');
if (api.href !== api.origin + '/' ||
    !(api.protocol === 'https:' || (api.protocol === 'http:' &&
      ['localhost', '127.0.0.1', '[::1]'].includes(api.hostname)))) {
  throw Error('Use an HTTPS origin or local HTTP development server.');
}

const local = 'http://127.0.0.1:4173';
const page = `<!doctype html>
<html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Alera · Caregiver debug</title>
<style>
*{box-sizing:border-box}
body{background:#f2f7f7;color:#193746;font:17px/1.5 system-ui;margin:6vh auto;padding:16px;max-width:510px}
main{background:white;border:1px solid #dbe7e8;border-radius:24px;padding:clamp(20px,5vw,36px)}
strong{color:#086c66}h1{font-size:26px;margin:8px 0}
p{font-size:15px;overflow-wrap:anywhere}
input,select,button{width:100%;font:inherit;padding:12px;border:1px solid #9badb6;border-radius:12px;margin:5px 0 18px}
button{background:#076b65;color:white;font-weight:600;cursor:pointer;border:none}
button:disabled{opacity:.55;cursor:wait}
#logout{background:#e8f4f3;color:#095e57}
output{display:block;font:bold 28px monospace;text-align:center;overflow-wrap:anywhere}
#message{color:#88350c}p:empty{margin:0}
</style>
<main>
<strong>Alera &nbsp; / &nbsp; Browser debug</strong>
<p>Test accounts only · ${api.origin}</p>
<form id="login" autocomplete="off">
<h1>Caregiver sign in</h1>
<label>Household code<input name="household_code" required></label>
<label>Email<input type="email" name="email" required></label>
<label>Password<input type="password" name="password" required></label>
<button>Sign in</button>
</form>
<form hidden id="codes">
<h1>Patient login code</h1>
<label>Test patient<select required id="patient"></select></label>
<p>Request a single-use code valid for up to 24 hours. A new code may replace a pending one.</p>
<button id="generate">Generate code</button>
<output id="code"></output><p id="expiry"></p>
<button type="button" id="logout">Sign out</button>
</form>
<p role="alert" id="message"></p>
</main>
<script>
const get = id => document.getElementById(id);
let token;
function clearCode() {
  get('code').textContent = get('expiry').textContent = '';
}
function reset() {
  token = null;
  clearCode();
  get('login').reset();
  get('patient').replaceChildren();
  get('codes').hidden = true;
  get('login').hidden = false;
  get('message').textContent = '';
}
get('logout').onclick = reset;
get('patient').onchange = clearCode;
window.onpageshow = event => { if (event.persisted) location.reload(); };

async function request(path, body) {
  const headers = {'Content-Type':'application/json'};
  if (token) headers.Authorization = 'Bearer ' + token;
  const response = await fetch(path, {
    method: body ? 'POST' : 'GET', headers, body: JSON.stringify(body)
  });
  if (!response.ok) {
    if (response.status === 401) reset();
    throw Error(response.status === 502 ? 'Check the development API connection.' :
      'Request failed (HTTP ' + response.status + '). Check your account and permissions.');
  }
  return response.json();
}

async function run(event, action) {
  event.preventDefault();
  const controls = document.querySelectorAll('button,select');
  controls.forEach(c => c.disabled = true);
  get('message').textContent = 'Working…';
  try {
    await action();
    get('message').textContent = '';
  } catch (error) {
    if (!get('login').hidden) token = null;
    get('message').textContent = error.message;
  } finally {
    controls.forEach(c => c.disabled = false);
  }
}

get('login').onsubmit = event => run(event, async () => {
  const form = event.target;
  const credentials = Object.fromEntries(new FormData(form));
  form.elements.password.value = '';
  credentials.household_code = credentials.household_code.trim();
  const auth = await request('/login', credentials);
  if (typeof auth.access_token !== 'string' || !auth.access_token.trim() ||
      (auth.token_type ?? 'bearer').toLowerCase() !== 'bearer') throw Error('Invalid login response.');
  token = auth.access_token;
  const patients = get('patient');
  patients.replaceChildren(new Option('Choose a patient', ''));
  for (let offset = 0; ; offset += 100) {
    const {items, total} = await request('/patients/' + offset);
    if (!Array.isArray(items)) throw Error('Invalid patient list.');
    for (const item of items) {
      patients.add(new Option(item.full_name + ' · ' + item.patient_id.slice(-6), item.patient_id));
    }
    if (items.length < 100 || offset + 100 >= total || offset >= 9900) break;
  }
  if (patients.length === 1) throw Error('No patients linked to this caregiver.');
  form.reset();
  form.hidden = true;
  get('codes').hidden = false;
});

get('codes').onsubmit = event => run(event, async () => {
  clearCode();
  const id = get('patient').value;
  const data = await request('/codes/' + encodeURIComponent(id), {});
  if (data.patient_id !== id || !data.access_code) throw Error('Invalid code response.');
  get('code').textContent = data.access_code;
  get('expiry').textContent = 'Expires ' + new Date(data.expires_at).toLocaleString();
});
</script></html>`;

createServer(async (req, res) => {
  res.setHeader('Cache-Control', 'no-store');
  res.setHeader('Content-Security-Policy',
    "default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src 'self'; frame-ancestors 'none'; form-action 'none'");
  const fail = status => res.writeHead(status).end();
  if (req.headers.host !== '127.0.0.1:4173') return fail(403);
  if (req.method === 'GET' && req.url === '/') {
    return res.writeHead(200, {'Content-Type':'text/html; charset=utf-8'}).end(page);
  }
  if (req.headers['content-type'] !== 'application/json' ||
      (req.method === 'POST' && req.headers.origin !== local)) return fail(403);

  try {
    const headers = {'Content-Type':'application/json'};
    let path, body;
    if (req.method === 'POST' && req.url === '/login') {
      path = '/auth/caregiver/login';
      body = '';
      req.setEncoding('utf8');
      for await (const chunk of req) {
        body += chunk;
        if (body.length > 8192) return fail(413);
      }
    } else {
      if (!req.headers.authorization?.startsWith('Bearer ')) return fail(401);
      headers.Authorization = req.headers.authorization;
      const list = req.url.match(/^\/patients\/(\d+)$/);
      const code = req.url.match(/^\/codes\/([a-fA-F0-9-]{36})$/);
      if (req.method === 'GET' && list) {
        path = '/patients?limit=100&offset=' + list[1];
      } else if (req.method === 'POST' && code) {
        path = '/patients/' + code[1] + '/access-codes';
        body = JSON.stringify({expires_in_hours:24});
      } else return fail(404);
    }
    const result = await fetch(api.origin + '/api/v1' + path, {
      method:req.method, headers, body, redirect:'error', signal:AbortSignal.timeout(30000)
    });
    if (!result.ok) return fail(result.status);
    const data = await result.json();
    res.writeHead(200, {'Content-Type':'application/json'}).end(JSON.stringify(data));
  } catch {
    fail(502);
  }
}).listen(4173, '127.0.0.1', () => console.log('Open', local, '· API', api.origin));

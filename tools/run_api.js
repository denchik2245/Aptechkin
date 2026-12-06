// Development account server (server/) for local testing of sign-in — the
// same as tools/run_api.sh, for the `account-api` preview configuration on
// any system (Windows has no `sh` there). The pepper is generated once and
// kept in server/.data/ (not in Git); codes are shown in the app only for
// addresses at example.test (APP_DEV_MAIL=1), real mail is not sent.
//
// server/.data/admins (one address per line, also not in Git) lists the
// operator's own addresses: their sign-in code is printed in this console,
// and only their accounts keep kits in the cloud.
const { spawn, spawnSync } = require('child_process');
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');

const root = path.join(__dirname, '..');
const dataDir = path.join(root, 'server', '.data');
const pepperFile = path.join(dataDir, 'pepper');
const adminsFile = path.join(dataDir, 'admins');

fs.mkdirSync(dataDir, { recursive: true });
if (!fs.existsSync(pepperFile) || fs.statSync(pepperFile).size === 0) {
  fs.writeFileSync(pepperFile, crypto.randomBytes(48).toString('base64url') + '\n', {
    mode: 0o600,
  });
}

function readAdmins() {
  if (!fs.existsSync(adminsFile)) return '';
  return fs
    .readFileSync(adminsFile, 'utf8')
    .split(/\r?\n/)
    .map((line) => line.replace(/#.*/, '').trim().toLowerCase())
    .filter(Boolean)
    .join(',');
}

// python3 on macOS; on Windows «python3» may be the Microsoft Store stub,
// so fall back to the «py -3» launcher.
const works = (command, args) =>
  spawnSync(command, [...args, '-c', ''], { stdio: 'ignore' }).status === 0;
const [python, ...pythonArgs] = works('python3', [])
  ? ['python3']
  : ['py', '-3'];
if (!works(python, pythonArgs)) {
  console.error('Python 3 not found (python3 or py -3).');
  process.exit(1);
}

const child = spawn(python, [...pythonArgs, '-m', 'server.app'], {
  cwd: root,
  stdio: 'inherit',
  env: {
    ...process.env,
    APP_PEPPER: fs.readFileSync(pepperFile, 'utf8').trim(),
    APP_DEV_MAIL: '1',
    APP_ADMIN_EMAILS: readAdmins(),
    // Cloud for every test account that signs the health-data consent
    // (web/legal/health-consent.html), as in production. APP_CLOUD_FOR_ALL=0
    // — only the admin accounts, as before 2026-12-06.
    APP_CLOUD_FOR_ALL: process.env.APP_CLOUD_FOR_ALL ?? '1',
    // The console shows the admin's code in Russian.
    PYTHONIOENCODING: 'utf-8',
  },
});
for (const signal of ['SIGINT', 'SIGTERM']) {
  process.on(signal, () => child.kill(signal));
}
child.on('exit', (code) => process.exit(code ?? 0));

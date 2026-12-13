import { createHash, randomBytes, randomUUID } from 'node:crypto';
import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import { chmodSync, existsSync, lstatSync, mkdirSync, readFileSync, readdirSync, realpathSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { createServer, request } from 'node:http';
import { createServer as createNetServer } from 'node:net';
import { basename, delimiter, dirname, join, relative, resolve } from 'node:path';
import { fileURLToPath } from 'node:url';

const runId = randomUUID().replaceAll('-', '');
const iosRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const candidateRoot = resolve(iosRoot, '..');
const backendRepo = '/Users/leomendez/Documents/Wokant/Lumino Worktrees/Web/LuminoWeb-Sprint02-BackendGrant-Integrated';
const backendRoot = join(backendRepo, 'backend');
const approvedBackendHead = '115df972b1a1e077af30c0bd51bfd9d7a030e57b';
const backendEntrypoint = join(iosRoot, 'scripts/test-support/ls-sp01-08-backend-entrypoint.ts');
const fixtureScript = join(iosRoot, 'scripts/test-support/ls-sp03-02-1-live-fixture.mjs');
const testFile = join(iosRoot, 'LuminoStudyUITests/LuminoStudyUITests.swift');
const unitTestFile = join(iosRoot, 'LuminoStudyTests/StudentDashboardTests.swift');
const xcodeProject = join(iosRoot, 'LuminoStudy.xcodeproj');
const sharedScheme = join(xcodeProject, 'xcshareddata/xcschemes/LuminoStudy.xcscheme');
const deviceId = '968274C2-91EC-461B-94BD-5837A9F77CE1';
const evidenceRoot = '/Users/leomendez/Documents/Wokant/Lumino Docs/Evidence';
const evidenceBase = '/Users/leomendez/Documents/Wokant/Lumino Docs/Evidence/Sprint03/iOS/LS-SP03-02.1-live';
const dependencyManifest = '/Users/leomendez/Documents/Wokant/Lumino Docs/Evidence/Sprint02/iOS/LS-SP02-05/467f88e1ec444033be865b29ae7ba84d/dependency-restoration-manifest.json';
const evidence = join(evidenceBase, runId);
const derivedData = join(evidence, 'DerivedData');
const productsDirectory = join(derivedData, 'Build/Products');
const image = 'postgres:16-alpine';
const database = `lumino_ls03021_${runId.slice(0, 16)}`;
const containerName = `lumino-ls03021-ios-${runId.slice(0, 16)}`;
const labels = { 'com.lumino.ls03021.run': runId, 'com.lumino.ls03021.database': database };
const selectors = [
  ['session', 'LuminoStudyUITests/LuminoStudyUITests/testLiveStudentPortalScreensUseRealMobileSessionAndCaptureEvidence'],
  ['session-renewal', 'LuminoStudyUITests/LuminoStudyUITests/testLiveDashboardRefreshAfterAccessTokenExpiry'],
  ['logout', 'LuminoStudyUITests/LuminoStudyUITests/testLiveLogoutAllRevokesRefreshAndClearsDashboard'],
  ['dashboard', 'LuminoStudyUITests/LuminoStudyUITests/testLiveDashboardPhysicalPullToRefresh'],
  ['schedule', 'LuminoStudyUITests/LuminoStudyUITests/testLiveStudentScheduleScreenUsesRealMobileSessionAndCapturesEvidence'],
  ['live-repository-mapping', 'LuminoStudyTests/StudentDashboardTests/liveBackendResponseMapsThroughNetworkingRepositoryAndViewModel()'],
];
const liveRoutes = new Set([
  'POST /api/v1/auth/mobile/login', 'POST /api/v1/auth/login', 'POST /api/v1/auth/refresh',
  'POST /api/v1/auth/mobile/logout', 'POST /api/v1/auth/logout-all', 'GET /api/v1/auth/me',
  'GET /api/v1/student-portal/dashboard', 'GET /api/v1/student-portal/subjects',
  'GET /api/v1/student-portal/schedule', 'GET /api/v1/student-portal/grades', 'GET /api/v1/student-portal/attendance',
]);
const apiPortBlacklist = new Set([3212, 3213, 3214, 3215]);
const dbPassword = randomBytes(32).toString('base64url');
const jwtSecret = randomBytes(48).toString('base64url');
const startedAt = new Date().toISOString();
const events = [];
const markerCounts = { handler: 0, viewModel: 0, repository: 0 };
let fixture;
let dbPort = 0;
let apiPort = 0;
let proxyPort = 0;
let containerId = '';
let backend;
let proxy;
let xctestrunTempFile = '';
let timedOut = false;
let stage = 'PREFLIGHT';
let error = null;
let testStarted = false;
const accessExpiries = new Map();
let lastExpiryDelayMs = 0;
let delayNextExpiredDashboard = false;
let isolatedNodeModules = '';

const sha = (value) => createHash('sha256').update(value).digest('hex');
const fileSha = (path) => sha(readFileSync(path));
function redact(value) {
  let text = String(value ?? '');
  for (const secret of [dbPassword, jwtSecret, fixture?.email, fixture?.guardianEmail, fixture?.password].filter(Boolean)) text = text.split(secret).join('[SYNTHETIC SECRET REDACTED]');
  return text.replace(/\bLUMINO_MOBILE_TEST_(?:EMAIL|PASSWORD|GUARDIAN_EMAIL)\s*[=:]\s*[^\s,;]+/gi, 'LUMINO_MOBILE_TEST_VALUE=[REDACTED]')
    .replace(/\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b/gi, '[EMAIL REDACTED]')
    .replace(/\beyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\b/g, '[JWT REDACTED]')
    .replace(/(^|[\r\n])([ \t]*(?:cookie|set-cookie|authorization|proxy-authorization)\s*:\s*)[^\r\n]*/gim, '$1$2[REDACTED]')
    .replace(/postgres(?:ql)?:\/\/[^\s"']+/gi, '[DATABASE URL REDACTED]');
}
function command(name, args, { cwd, env = safeEnv(), timeout = 120_000, check = true } = {}) {
  const result = spawnSync(name, args, { cwd, env, encoding: 'utf8', timeout, maxBuffer: 16 * 1024 * 1024 });
  if (result.error || (check && result.status !== 0)) throw new Error(`${name} failed (exit ${result.status ?? result.error?.code ?? 'unknown'}).`);
  return { status: result.status, stdout: result.stdout ?? '', stderr: result.stderr ?? '' };
}
function safeEnv(extra = {}) {
  const keep = ['PATH', 'HOME', 'TMPDIR', 'LANG', 'LC_ALL', 'DEVELOPER_DIR'];
  const env = Object.fromEntries(keep.filter((key) => process.env[key] !== undefined).map((key) => [key, process.env[key]]));
  env.PATH = [dirname(process.execPath), ...(env.PATH ?? '').split(delimiter).filter((item) => item && item !== dirname(process.execPath))].join(delimiter);
  return { ...env, ...extra };
}
function xcodeEnv() {
  const env = safeEnv();
  for (const key of ['XPC_FLAGS', 'XPC_SERVICE_NAME']) if (process.env[key] !== undefined) env[key] = process.env[key];
  return env;
}
function privateWrite(path, content) {
  const temp = `${path}.tmp-${randomBytes(6).toString('hex')}`;
  let tempCreated = false;
  try {
    writeFileSync(temp, content, { encoding: 'utf8', flag: 'wx', mode: 0o600 });
    tempCreated = true;
    chmodSync(temp, 0o600);
    requireOwnedFile(temp);
    writeFileSync(path, readFileSync(temp), { flag: 'wx', mode: 0o600 });
    rmSync(temp); tempCreated = false;
    chmodSync(path, 0o600);
    requireOwnedFile(path);
  } finally {
    if (tempCreated && existsSync(temp)) rmSync(temp);
  }
}
function requireOwnedDirectory(path, privateMode = true) {
  const stat = lstatSync(path);
  if (stat.isSymbolicLink() || !stat.isDirectory() || stat.uid !== process.getuid() || (privateMode && (stat.mode & 0o777) !== 0o700) || realpathSync(path) !== path) throw new Error('Run directory failed ownership, symlink, or private-mode verification.');
}
function requireOwnedFile(path, privateMode = true) {
  const stat = lstatSync(path);
  if (stat.isSymbolicLink() || !stat.isFile() || stat.uid !== process.getuid() || (privateMode && (stat.mode & 0o777) !== 0o600) || realpathSync(path) !== path) throw new Error('Evidence file failed ownership, symlink, or private-mode verification.');
}
function treeDigest(root) {
  const entries = [];
  const visit = (directory, prefix = '') => {
    for (const item of readdirSync(directory).sort()) {
      const path = join(directory, item);
      const name = prefix ? `${prefix}/${item}` : item;
      const stat = lstatSync(path);
      if (stat.isSymbolicLink()) throw new Error('Symlinks are not accepted in the isolated dependency tree.');
      if (stat.isDirectory()) { entries.push({ path: name, type: 'directory' }); visit(path, name); }
      else if (stat.isFile()) entries.push({ path: name, type: 'file', size: stat.size, sha256: fileSha(path) });
      else throw new Error('Unexpected entry type in the isolated dependency tree.');
    }
  };
  visit(root);
  return sha(`${JSON.stringify(entries)}\n`);
}
function verifyIsolatedNodemailer() {
  requireOwnedFile(dependencyManifest);
  const manifest = JSON.parse(readFileSync(dependencyManifest, 'utf8'));
  const tmpRoot = realpathSync('/private/tmp');
  const packageJson = JSON.parse(readFileSync(join(backendRoot, 'package.json'), 'utf8'));
  const lock = JSON.parse(readFileSync(join(backendRoot, 'package-lock.json'), 'utf8'));
  const locked = lock.packages?.['node_modules/nodemailer'];
  if (manifest.package !== 'nodemailer' || manifest.version !== '10.6.1' || manifest.projectManifestsModified !== false
    || manifest.ignoreScripts !== true || manifest.npmExitCode !== 0 || manifest.runtimeDependencies?.length !== 0
    || packageJson.dependencies?.nodemailer !== manifest.version || locked?.version !== manifest.version
    || manifest.packageJsonSha256 !== fileSha(join(backendRoot, 'package.json'))
    || manifest.packageLockSha256 !== fileSha(join(backendRoot, 'package-lock.json'))
    || manifest.lockfileIntegrity !== locked.integrity) throw new Error('Existing synthetic-runner dependency receipt does not match the approved Backend lockfile.');
  const candidates = readdirSync(tmpRoot).filter((name) => /^lumino-ls07-nodemailer\.[A-Za-z0-9]+$/.test(name)).map((name) => join(tmpRoot, name, 'node_modules'));
  const matching = [];
  for (const candidate of candidates) {
    try {
      const tempRoot = dirname(candidate);
      if (realpathSync(candidate) !== candidate || realpathSync(tempRoot) !== tempRoot) continue;
      requireOwnedDirectory(tempRoot); requireOwnedDirectory(candidate, false);
      if ((lstatSync(tempRoot).mode & 0o777) !== 0o700) continue;
      const packagePath = join(candidate, 'nodemailer');
      requireOwnedDirectory(packagePath, false);
      if (treeDigest(packagePath) === manifest.installedPackageTreeSha256
        && fileSha(join(packagePath, 'package.json')) === manifest.installedPackageJsonSha256) matching.push(candidate);
    } catch { /* Ignore unrelated or incomplete temp package directories. */ }
  }
  if (matching.length !== 1) throw new Error('Exactly one existing isolated dependency tree must match the approved restoration receipt.');
  const path = matching[0];
  if (basename(path) !== 'node_modules' || !path.startsWith(`${tmpRoot}/`)
    || !/^lumino-ls07-nodemailer\.[A-Za-z0-9]+$/.test(basename(dirname(path)))) throw new Error('Verified dependency directory escaped the approved isolated temp root.');
  requireOwnedDirectory(dirname(path)); requireOwnedDirectory(path, false);
  const packagePath = join(path, 'nodemailer'); requireOwnedDirectory(packagePath, false);
  const metadata = JSON.parse(readFileSync(join(packagePath, 'package.json'), 'utf8'));
  if (metadata.name !== 'nodemailer' || metadata.version !== '10.6.1' || manifest.package !== metadata.name
    || manifest.version !== metadata.version || manifest.projectManifestsModified !== false || manifest.ignoreScripts !== true
    || manifest.npmExitCode !== 0 || manifest.runtimeDependencies?.length !== 0
    || packageJson.dependencies?.nodemailer !== metadata.version || locked?.version !== metadata.version
    || manifest.packageJsonSha256 !== fileSha(join(backendRoot, 'package.json'))
    || manifest.packageLockSha256 !== fileSha(join(backendRoot, 'package-lock.json'))
    || manifest.lockfileIntegrity !== locked.integrity || manifest.installedPackageJsonSha256 !== fileSha(join(packagePath, 'package.json'))
    || manifest.installedPackageTreeSha256 !== treeDigest(packagePath)) {
    throw new Error('The existing isolated dependency does not match its restoration receipt and Backend lockfile.');
  }
  return { path, package: metadata.name, version: metadata.version, manifestSha256: fileSha(dependencyManifest), treeSha256: manifest.installedPackageTreeSha256 };
}
function writeEvidence(name, value) { privateWrite(join(evidence, name), `${JSON.stringify(value, null, 2)}\n`); }
function replaceProgressEvidence(name, value) {
  const path = join(evidence, name);
  requireOwnedDirectory(evidence);
  if (existsSync(path)) requireOwnedFile(path);
  const temp = `${path}.tmp-${randomBytes(6).toString('hex')}`;
  let tempCreated = false;
  try {
    writeFileSync(temp, `${JSON.stringify(value, null, 2)}\n`, { encoding: 'utf8', flag: 'wx', mode: 0o600 });
    tempCreated = true;
    chmodSync(temp, 0o600);
    requireOwnedFile(temp);
    if (existsSync(path)) requireOwnedFile(path);
    renameSync(temp, path);
    tempCreated = false;
    requireOwnedFile(path);
  } finally {
    if (tempCreated && existsSync(temp)) rmSync(temp);
  }
}
function under(path, parent) {
  const rel = relative(parent, path);
  if (!rel || rel.startsWith('..') || resolve(parent, rel) !== path) throw new Error('Path escaped its approved run-owned root.');
}
function ensureEvidenceBase() {
  requireOwnedDirectory(evidenceRoot, false);
  let current = evidenceRoot;
  const relativeBase = relative(evidenceRoot, evidenceBase);
  if (relativeBase.startsWith('..') || resolve(evidenceRoot, relativeBase) !== evidenceBase) throw new Error('Evidence base escaped the canonical evidence root.');
  const components = relativeBase.split('/');
  for (let index = 0; index < components.length; index += 1) {
    current = join(current, components[index]);
    if (existsSync(current)) {
      requireOwnedDirectory(current, index === components.length - 1);
    } else {
      mkdirSync(current, { mode: 0o700 });
      requireOwnedDirectory(current, true);
    }
  }
}
function candidateState() {
  const statusOutput = command('git', ['status', '--porcelain=v1', '--untracked-files=all'], { cwd: candidateRoot }).stdout;
  const status = statusOutput ? statusOutput.replace(/\n$/, '').split('\n') : [];
  const changed = status.map((line) => line.slice(3));
  const safePath = (path) => path === 'LuminoStudy/LuminoStudy/ContentView.swift'
    || path === 'LuminoStudy/LuminoStudyTests/StudentDashboardTests.swift'
    || path === 'LuminoStudy/LuminoStudyUITests/LuminoStudyUITests.swift'
    || path === 'LuminoStudy/scripts/run-ls-sp02-08-ios-attendance.mjs'
    || path === 'LuminoStudy/scripts/run-ls-sp03-02-1-ios-live.mjs'
    || path === 'LuminoStudy/scripts/test-support/ls-sp01-09-attendance-fixture.mjs'
    || path === 'LuminoStudy/scripts/test-support/ls-sp03-02-1-live-fixture.mjs'
    || path === 'LuminoStudy/LuminoStudy/LuminoStudy.xcodeproj/xcshareddata/xcschemes/LuminoStudy.xcscheme'
    || path === 'LuminoStudy/LuminoStudy/Features/ContextSelection/ContextSelectionViews.swift'
    || path.startsWith('LuminoStudy/LuminoStudy/Features/ContextSelection/')
    || path.startsWith('LuminoStudy/LuminoStudy/Features/Student/')
    || path.startsWith('LuminoStudy/LuminoStudy/Features/PreviewSupport/')
    || path.startsWith('LuminoStudy/LuminoStudy/Data/StudentDashboard/')
    || path.startsWith('LuminoStudy/LuminoStudy/Domain/StudentDashboard/')
    || path.startsWith('LuminoStudy/LuminoStudy/Domain/Student/')
    || path.startsWith('LuminoStudy/LuminoStudy/Data/Student/');
  const unexpected = changed.filter((path) => !safePath(path));
  if (unexpected.length) throw new Error('Candidate contains modified paths outside the authorized architecture/test scope.');
  if (command('git', ['branch', '--show-current'], { cwd: candidateRoot }).stdout.trim() !== 'codex/sprint03-02-1-ios-architecture') throw new Error('Unexpected iOS candidate branch.');
  return {
    branch: 'codex/sprint03-02-1-ios-architecture',
    head: command('git', ['rev-parse', 'HEAD'], { cwd: candidateRoot }).stdout.trim(),
    worktreeChanges: status,
    liveUITestSha256: fileSha(testFile),
    liveUnitTestSha256: fileSha(unitTestFile),
    fixtureSha256: fileSha(fixtureScript),
    backendEntrypointSha256: fileSha(backendEntrypoint),
    runnerSha256: fileSha(fileURLToPath(import.meta.url)),
  };
}
async function freeLoopbackPort() {
  const server = createNetServer();
  await new Promise((resolveListen, rejectListen) => { server.once('error', rejectListen); server.listen(0, '127.0.0.1', resolveListen); });
  const port = server.address().port;
  await new Promise((resolveClose) => server.close(resolveClose));
  return port;
}
function wait(ms) { return new Promise((resolveWait) => setTimeout(resolveWait, ms)); }
function appendLog(path, stream, text) {
  writeFileSync(path, `[${stream}] ${redact(text)}\n`, { encoding: 'utf8', flag: 'a', mode: 0o600 });
}
async function runXcodebuild(args, logPath) {
  return new Promise((resolveRun, rejectRun) => {
    const child = spawn('xcodebuild', args, { cwd: iosRoot, env: xcodeEnv(), stdio: ['ignore', 'pipe', 'pipe'] });
    const buffers = { stdout: '', stderr: '' };
    for (const stream of ['stdout', 'stderr']) child[stream].setEncoding('utf8').on('data', (chunk) => {
      buffers[stream] += chunk;
      const lines = buffers[stream].split(/\r?\n/); buffers[stream] = lines.pop() ?? '';
      for (const line of lines) appendLog(logPath, stream, line);
    });
    const timer = setTimeout(() => { timedOut = true; child.kill('SIGTERM'); }, 40 * 60_000);
    child.once('error', (failure) => { clearTimeout(timer); rejectRun(new Error(`xcodebuild launch failed (${failure.code ?? 'unknown'}).`)); });
    child.once('close', (code, signal) => {
      clearTimeout(timer);
      for (const [stream, tail] of Object.entries(buffers)) if (tail) appendLog(logPath, stream, tail);
      chmodSync(logPath, 0o600);
      resolveRun({ code, signal });
    });
  });
}
function parseJwtExpiry(token) {
  try {
    const payload = JSON.parse(Buffer.from(token.split('.')[1], 'base64url').toString('utf8'));
    if (Number.isInteger(payload.exp) && payload.exp > 0) return payload.exp * 1000;
  } catch { /* Never persist or report malformed token content. */ }
  return null;
}
function auditPayload() {
  const statusCounts = {};
  for (const event of events) statusCounts[String(event.status)] = (statusCounts[String(event.status)] ?? 0) + 1;
  const expiry = [...accessExpiries.values()].at(-1) ?? 0;
  return {
    requests: events.length, statusCounts,
    refreshHandlerCalls: markerCounts.handler, refreshViewModelCalls: markerCounts.viewModel,
    refreshRepositoryCalls: markerCounts.repository,
    expiryDelayMs: lastExpiryDelayMs,
    millisecondsUntilAccessExpiry: Math.max(0, expiry - Date.now()),
    events: events.map(({ sequence, method, path, status }) => ({ sequence, method, path, status })),
  };
}
function recordEvent(method, path, status) { events.push({ sequence: events.length + 1, method, path, status }); }
function startProxy() {
  proxy = createServer((input, output) => {
    const parsed = new URL(input.url ?? '/', 'http://127.0.0.1');
    const path = parsed.pathname;
    if (input.method === 'GET' && path === '/refresh-audit') {
      input.resume(); output.writeHead(200, { 'content-type': 'application/json', 'cache-control': 'no-store' }); output.end(JSON.stringify(auditPayload())); return;
    }
    const marker = path.match(/^\/refresh-(handler|view-model|repository)$/);
    if (input.method === 'POST' && marker) {
      const markerKey = marker[1] === 'view-model' ? 'viewModel' : marker[1];
      markerCounts[markerKey] += 1; input.resume(); output.writeHead(204, { 'cache-control': 'no-store' }); output.end(); return;
    }
    const apiPath = `${path}${parsed.search}`;
    const method = input.method ?? 'UNKNOWN';
    const permittedPath = liveRoutes.has(`${method} ${path}`)
      || (method === 'GET' && /^\/api\/v1\/student-portal\/subjects\/[a-f0-9-]+$/.test(path))
      || (method === 'GET' && /^\/api\/v1\/guardian-portal\/children\/[a-f0-9-]+\/grades$/.test(path));
    if (!apiPath.startsWith('/api/v1/') || !permittedPath || input.headers.host !== `127.0.0.1:${proxyPort}`) {
      input.resume(); output.writeHead(403, { 'cache-control': 'no-store' }); output.end(); return;
    }
    const requestPath = path.replace(/\/[0-9a-f]{8}-(?:[0-9a-f]{4}-){3}[0-9a-f]{12}(?=\/|$)/gi, '/:id');
    const authorization = input.headers.authorization;
    let tokenExpiry = null;
    if (typeof authorization === 'string' && authorization.startsWith('Bearer ')) tokenExpiry = parseJwtExpiry(authorization.slice(7));
    const forward = () => {
      const upstream = request({ hostname: '127.0.0.1', port: apiPort, method, path: apiPath, headers: { ...input.headers, host: `127.0.0.1:${apiPort}` } }, (response) => {
        const chunks = [];
        response.on('data', (chunk) => chunks.push(chunk));
        response.on('end', () => {
          const body = Buffer.concat(chunks);
          if (method === 'POST' && requestPath === '/api/v1/auth/mobile/login' && response.statusCode === 200) {
            try { const parsedBody = JSON.parse(body.toString('utf8')); const exp = parseJwtExpiry(parsedBody.accessToken); if (exp) accessExpiries.set(parsedBody.sessionId ?? String(events.length), exp); } catch { /* Audit remains status/path only. */ }
          }
          if (method === 'POST' && requestPath === '/api/v1/auth/refresh' && response.statusCode === 200) {
            try { const parsedBody = JSON.parse(body.toString('utf8')); const exp = parseJwtExpiry(parsedBody.accessToken); if (exp) accessExpiries.set(parsedBody.sessionId ?? String(events.length), exp); } catch { /* No response contents are recorded. */ }
          }
          recordEvent(method, requestPath, response.statusCode ?? 502);
          output.writeHead(response.statusCode ?? 502, response.headers);
          output.end(body);
        });
      });
      upstream.on('error', () => { recordEvent(method, requestPath, 502); if (!output.headersSent) output.writeHead(502); output.end(); });
      input.pipe(upstream);
    };
    const remainingMs = tokenExpiry ? tokenExpiry - Date.now() : Number.POSITIVE_INFINITY;
    if (requestPath === '/api/v1/student-portal/dashboard' && method === 'GET' && delayNextExpiredDashboard && remainingMs > 0 && remainingMs <= 15_000) {
      delayNextExpiredDashboard = false;
      const delayMs = Math.max(0, remainingMs + 200);
      lastExpiryDelayMs = delayMs;
      setTimeout(forward, delayMs);
    } else forward();
  });
  return new Promise((resolveListen, rejectListen) => { proxy.once('error', rejectListen); proxy.listen(proxyPort, '127.0.0.1', resolveListen); });
}
function inspectContainer() {
  const result = command('docker', ['inspect', containerId, '--format', '{{.Id}}|{{.Name}}|{{index .Config.Labels "com.lumino.ls03021.run"}}|{{index .Config.Labels "com.lumino.ls03021.database"}}|{{.State.Running}}|{{range .NetworkSettings.Ports}}{{(index . 0).HostIp}}:{{(index . 0).HostPort}}{{end}}']);
  const [id, name, ownerRun, ownerDatabase, running, published] = result.stdout.trim().split('|');
  if (id !== containerId || name !== `/${containerName}` || ownerRun !== runId || ownerDatabase !== database) throw new Error('PostgreSQL container identity or run ownership is ambiguous.');
  if (!new RegExp(`^127\\.0\\.0\\.1:${dbPort}$`).test(published ?? '')) throw new Error('PostgreSQL is not exposed only on this run-owned loopback port.');
  return running === 'true';
}
async function waitForPostgres() {
  const end = Date.now() + 60_000;
  while (Date.now() < end) {
    if (inspectContainer() && command('docker', ['exec', containerId, 'pg_isready', '-U', database, '-d', database], { check: false, timeout: 10_000 }).status === 0) return;
    await wait(500);
  }
  throw new Error('Run-owned synthetic PostgreSQL readiness timed out.');
}
async function waitForBackend(readyFile, port) {
  const end = Date.now() + 60_000;
  while (Date.now() < end) {
    if (backend.exitCode !== null) throw new Error('Synthetic Backend exited before readiness.');
    if (existsSync(readyFile)) {
      const proof = JSON.parse(readFileSync(readyFile, 'utf8'));
      if (proof.runId !== runId || proof.address !== '127.0.0.1' || Number(proof.port) !== port) throw new Error('Backend readiness proof did not match this isolated run.');
      const status = await new Promise((resolveStatus) => {
        const req = request(`http://127.0.0.1:${port}/api/v1/docs`, { timeout: 1500 }, (response) => { response.resume(); response.once('end', () => resolveStatus(response.statusCode ?? 0)); });
        req.on('error', () => resolveStatus(0)); req.on('timeout', () => { req.destroy(); resolveStatus(0); }); req.end();
      });
      if (status === 200) return;
    }
    await wait(300);
  }
  throw new Error('Synthetic Backend did not pass the loopback health check.');
}
function createXctestrunCopy(sourcePath, env) {
  if (dirname(sourcePath) !== productsDirectory) throw new Error('xctestrun source was not in the verified run Products directory.');
  const sourceHash = fileSha(sourcePath);
  xctestrunTempFile = join(productsDirectory, `LuminoStudy-${runId}-synthetic.xctestrun`);
  const patcher = [
    'import os, plistlib, sys',
    'source, destination = sys.argv[1:3]',
    'with open(source, "rb") as stream: payload = plistlib.load(stream)',
    'keys = tuple(k for k in os.environ if k.startswith("LUMINO_MOBILE_TEST_") or k == "LUMINO_UI_TEST_RUN_ID")',
    'if len(keys) < 10: raise SystemExit("Required synthetic environment is incomplete")',
    'targets = ("LuminoStudyUITests", "LuminoStudyTests")',
    'for name in targets:',
    ' target = payload.get(name)',
    ' if not isinstance(target, dict): raise SystemExit("Expected test target is absent")',
    ' variables = target.get("EnvironmentVariables")',
    ' if not isinstance(variables, dict): raise SystemExit("Test target environment map is absent")',
    ' variables.update({key: os.environ[key] for key in keys if key in os.environ})',
    'descriptor = os.open(destination, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)',
    'with os.fdopen(descriptor, "wb") as stream: plistlib.dump(payload, stream, fmt=plistlib.FMT_BINARY, sort_keys=False)',
    'with open(destination, "rb") as stream: written = plistlib.load(stream)',
    'for name in targets:',
    ' variables = written[name]["EnvironmentVariables"]',
    ' if any(variables.get(key) != os.environ[key] for key in keys if key in os.environ): raise SystemExit("Test settings did not persist")',
  ].join('\n');
  command('python3', ['-c', patcher, sourcePath, xctestrunTempFile], { env: safeEnv(env), timeout: 30_000 });
  chmodSync(xctestrunTempFile, 0o600); requireOwnedFile(xctestrunTempFile); under(xctestrunTempFile, productsDirectory);
  if (fileSha(sourcePath) !== sourceHash) throw new Error('The source xctestrun changed during test environment injection.');
  return { sourceSha256: sourceHash, injectedCopySha256: fileSha(xctestrunTempFile), filename: basename(xctestrunTempFile), mode: '0600', targetCount: 2, rawValuesPersistedToEvidence: false };
}
function summarizeResult(resultPath, selector, expected = 1) {
  const output = command('xcrun', ['xcresulttool', 'get', 'test-results', 'summary', '--path', resultPath, '--format', 'json']).stdout;
  const summary = JSON.parse(output);
  const actual = { result: summary.result, total: Number(summary.totalTestCount ?? summary.totalTests ?? 0), passed: Number(summary.passedTests ?? summary.passedTestsCount ?? 0), failed: Number(summary.failedTests ?? summary.failedTestsCount ?? 0), skipped: Number(summary.skippedTests ?? summary.skippedTestsCount ?? 0) };
  if (actual.result !== 'Passed' || actual.total !== expected || actual.passed !== expected || actual.failed !== 0 || actual.skipped !== 0) throw new Error(`${selector} xcresult did not show ${expected} passing test(s) with no failures or skips.`);
  return { selector, ...actual };
}
function assertAudit() {
  const successful = (routePath) => events.some((event) => event.path === routePath && event.status >= 200 && event.status < 300);
  for (const path of ['/api/v1/auth/mobile/login', '/api/v1/student-portal/dashboard', '/api/v1/student-portal/schedule', '/api/v1/student-portal/subjects', '/api/v1/student-portal/grades', '/api/v1/student-portal/attendance']) {
    if (!successful(path)) throw new Error(`Live audit did not observe a successful synthetic HTTP response for ${path}.`);
  }
  const refreshPatterns = [
    [
      'GET /api/v1/student-portal/dashboard 401',
      'POST /api/v1/auth/refresh 200',
      'GET /api/v1/auth/me 200',
      'GET /api/v1/student-portal/dashboard 200',
    ],
    [
      'GET /api/v1/student-portal/dashboard 401',
      'POST /api/v1/auth/refresh 200',
      'GET /api/v1/student-portal/dashboard 200',
      'GET /api/v1/auth/me 200',
    ],
  ];
  const refreshFlowCount = events.reduce((count, _, index) => {
    const signature = events.slice(index, index + 4).map((event) => `${event.method} ${event.path} ${event.status}`);
    return count + Number(refreshPatterns.some((pattern) => signature.length === pattern.length && signature.every((entry, offset) => entry === pattern[offset])));
  }, 0);
  if (refreshFlowCount !== 1 || lastExpiryDelayMs <= 0) throw new Error('Live audit did not prove exactly one expiry-driven refresh, context revalidation, and dashboard retry.');
  if (!events.some((event) => event.path === '/api/v1/auth/refresh' && event.status === 401)) throw new Error('Live audit did not observe refresh rejection after synthetic logout-all revocation.');
  if (markerCounts.handler < 1 || markerCounts.viewModel < 1 || markerCounts.repository < 1) throw new Error('Refresh handler/ViewModel/repository markers were incomplete.');
  return {
    backendSourceOnly: true, hostBinding: '127.0.0.1', routeStatusCount: events.length,
    successfulRequiredRoutes: true, expiryFlow401Refresh200Retry200: true, expiryRefreshContextRevalidationCount: refreshFlowCount, expiryDelayMs: lastExpiryDelayMs,
    revokedRefreshRejected401: true, refreshMarkers: markerCounts,
  };
}
async function main() {
  const began = Date.now();
  let xcodeExitCode = null;
  let executableSha256 = null;
  let backendStopped = true;
  let cleanupVerified = false;
  let testResults = [];
  let auditSummary = null;
  let testOutcome = 'NOT_STARTED';
  let evidenceDirectoryReady = false;
  let destinationAttempts = 0;
  try {
    if (!/^v22\.(?:2[3-9]|[3-9]\d)\./.test(process.version)) throw new Error('Node 22.23.5 or newer is required.');
    if (resolve(candidateRoot) !== '/Users/leomendez/Documents/Wokant/Lumino Worktrees/iOS/Luminoios-Sprint03-02.1-Architecture') throw new Error('Unexpected candidate worktree root.');
    const candidate = candidateState();
    const backendStatus = command('git', ['status', '--porcelain=v1', '--', 'backend', 'prisma', 'package.json', 'package-lock.json'], { cwd: backendRepo }).stdout.trim();
    if (backendStatus) throw new Error('Backend, Prisma, or dependency manifest has local modifications; refuse the synthetic runner.');
    const backendHead = command('git', ['rev-parse', 'HEAD'], { cwd: backendRepo }).stdout.trim();
    const backendBranch = command('git', ['branch', '--show-current'], { cwd: backendRepo }).stdout.trim();
    if (backendHead !== approvedBackendHead || backendBranch !== 'develop') throw new Error('Synthetic Backend source does not match the verified develop baseline.');
    isolatedNodeModules = verifyIsolatedNodemailer().path;
    const schema = join(backendRepo, 'prisma/schema.prisma');
    const generated = join(backendRoot, 'node_modules/.prisma/client/schema.prisma');
    if (!existsSync(generated) || fileSha(schema) === '') throw new Error('The existing generated Prisma client is unavailable.');
    const schemaFingerprint = (path) => readFileSync(path, 'utf8').replace(/\/\*[\s\S]*?\*\/|\/\/[^\n]*/g, '').replace(/\s+/g, ' ').trim();
    if (schemaFingerprint(schema) !== schemaFingerprint(generated)) throw new Error('Generated Prisma model does not match the committed Backend schema.');
    const scheme = readFileSync(sharedScheme, 'utf8');
    if (!scheme.includes('LuminoStudyUITests.xctest') || /<EnvironmentVariable\b[^>]*key="LUMINO_MOBILE_TEST_(?:BASE_URL|EMAIL|PASSWORD)"/.test(scheme)) throw new Error('Shared scheme test targets or credential-source policy failed.');
    const uiSource = readFileSync(testFile, 'utf8');
    const unitSource = readFileSync(unitTestFile, 'utf8');
    for (const [, selector] of selectors) {
      const method = selector.split('/').at(-1);
      const source = selector.startsWith('LuminoStudyUITests/') ? uiSource : unitSource;
      if ([...source.matchAll(new RegExp(`func\\s+${method}\\s*\\(`, 'g'))].length !== 1) throw new Error(`Authorized live XCTest selector is absent or ambiguous: ${selector}.`);
    }
    const postgresImageId = command('docker', ['image', 'inspect', image, '--format', '{{.Id}}']).stdout.trim();
    const nodeModules = join(backendRoot, 'node_modules');
    for (const path of [fixtureScript, backendEntrypoint, join(backendRoot, 'src/main.ts'), join(backendRoot, 'tsconfig.json'), join(backendRoot, 'node_modules/.bin/prisma'), join(nodeModules, 'ts-node/register/index.js'), join(nodeModules, '@prisma/client'), join(nodeModules, 'argon2')]) if (!existsSync(path)) throw new Error('Required existing Backend test dependency was not found.');
    if (existsSync(evidence)) throw new Error('Unique evidence directory already exists; refusing reuse.');
    ensureEvidenceBase();
    mkdirSync(evidence, { mode: 0o700 }); requireOwnedDirectory(evidence); under(evidence, evidenceBase);
    evidenceDirectoryReady = true;
    let destinationListed = false;
    for (; destinationAttempts < 3; destinationAttempts += 1) {
      const destinations = command('xcodebuild', ['-showdestinations', '-project', xcodeProject, '-scheme', 'LuminoStudy'], { cwd: iosRoot, env: xcodeEnv(), timeout: 60_000 }).stdout;
      if (destinations.includes(deviceId)) { destinationListed = true; destinationAttempts += 1; break; }
      if (destinationAttempts < 2) await wait(1_000);
    }
    if (!destinationListed) throw new Error('Authorized iPhone 18 Pro virtual destination was not listed after three bounded Xcode discovery queries.');
    writeEvidence('preflight.json', {
      runId, result: 'PASS', task: 'SCRUM-34 / LS-SP03-02.1', branch: candidate.branch, candidateHead: candidate.head,
      candidateChanges: candidate.worktreeChanges, selectorCount: selectors.length, selectors: selectors.map(([name, selector]) => ({ name, selector })),
      destinationId: deviceId, listedByXcode: true, destinationDiscoveryAttempts: destinationAttempts, nodeVersion: process.version, backendSourceClean: true,
      schemaMatchesGeneratedClient: true, backendSource: { repository: 'LuminoWeb', branch: backendBranch, head: backendHead, approvedHead: approvedBackendHead, clean: true },
      isolatedNodemailer: verifyIsolatedNodemailer().version, postgresqlImage: image, postgresqlImageId: postgresImageId,
      evidenceDirectoryMode: '0700', credentialsPersisted: false, secretTransport: 'temporary xctestrun copied with mode 0600',
    });

    stage = 'PORT_ALLOCATION';
    [dbPort, apiPort, proxyPort] = await Promise.all([freeLoopbackPort(), freeLoopbackPort(), freeLoopbackPort()]);
    if (new Set([dbPort, apiPort, proxyPort]).size !== 3 || [dbPort, apiPort, proxyPort].some((port) => apiPortBlacklist.has(port))) throw new Error('Allocated loopback ports overlap or are duplicated.');
    stage = 'POSTGRES_START';
    containerId = command('docker', ['run', '--detach', '--pull=never', '--name', containerName,
      '--label', `com.lumino.ls03021.run=${runId}`, '--label', `com.lumino.ls03021.database=${database}`,
      '--publish', `127.0.0.1:${dbPort}:5432`, '--tmpfs', '/var/lib/postgresql/data:rw,size=1073741824',
      '-e', 'POSTGRES_DB', '-e', 'POSTGRES_USER', '-e', 'POSTGRES_PASSWORD', image,
    ], { env: safeEnv({ POSTGRES_DB: database, POSTGRES_USER: database, POSTGRES_PASSWORD: dbPassword }), timeout: 120_000 }).stdout.trim();
    if (!/^[0-9a-f]{64}$/i.test(containerId)) throw new Error('New PostgreSQL container ID was malformed.');
    writeEvidence('resources-created.json', { runId, containerName, containerId, labels, database, image, dbPort, apiPort, proxyPort, hostBindings: '127.0.0.1', storage: 'run-owned container tmpfs only' });
    await waitForPostgres();
    const databaseUrl = `postgresql://${database}:${dbPassword}@127.0.0.1:${dbPort}/${database}?schema=public`;
    stage = 'MIGRATIONS';
    const migration = command(join(backendRoot, 'node_modules/.bin/prisma'), ['migrate', 'deploy', '--schema', '../prisma/schema.prisma'], { cwd: backendRoot, env: safeEnv({ DATABASE_URL: databaseUrl, NODE_ENV: 'test' }), timeout: 300_000 });
    writeEvidence('migrations.json', { exitCode: migration.status, stdoutSha256: sha(redact(migration.stdout + migration.stderr)), rawOutputPersisted: false });
    stage = 'FIXTURE';
    const fixtureOutput = command(process.execPath, [fixtureScript], { cwd: candidateRoot, env: safeEnv({ DATABASE_URL: databaseUrl, LUMINO_BACKEND_ROOT: backendRoot, LUMINO_EXPECTED_DATABASE: database, LUMINO_EXPECTED_DATABASE_USER: database }), timeout: 180_000 }).stdout;
    fixture = JSON.parse(fixtureOutput);
    for (const key of ['email','guardianEmail','password','schoolId','otherSchoolId','studentId']) if (!fixture[key]) throw new Error('Synthetic fixture omitted an expected field.');
    writeEvidence('fixture-summary.json', {
      runId, fixture: 'synthetic student, guardian, teacher, one authorized school and one non-member school',
      accountEmailsPersisted: false, passwordPersisted: false, schoolLabel: fixture.schoolLabel,
      schoolIdSha256: sha(fixture.schoolId), otherSchoolIdSha256: sha(fixture.otherSchoolId), studentIdSha256: sha(fixture.studentId),
      academicYearLabel: fixture.academicYearLabel, periodLabel: fixture.academicPeriodLabel,
      academicPeriodIdPersisted: false, syntheticSubjects: [fixture.subjectLabel],
    });
    stage = 'BACKEND_START';
    const readyFile = join(evidence, 'backend-ready.json');
    const diagnosticFile = join(evidence, 'backend-bootstrap-diagnostic.json');
    const backendTsConfig = join(backendRoot, 'tsconfig.json');
    const tsNode = join(backendRoot, 'node_modules/ts-node/register/index.js');
    backend = spawn(process.execPath, ['-r', tsNode, backendEntrypoint], {
      cwd: backendRoot,
      env: safeEnv({ NODE_ENV: 'test', TS_NODE_PROJECT: backendTsConfig, TS_NODE_TRANSPILE_ONLY: 'true', PORT: String(apiPort), CORS_ORIGIN: 'http://127.0.0.1',
        DATABASE_URL: databaseUrl, JWT_SECRET: jwtSecret, JWT_ACCESS_TTL: '1m', JWT_ACCESS_TTL_SECONDS: '60',
        LUMINO_BACKEND_ROOT: backendRoot, LUMINO_TEST_RUN_ID: runId, LUMINO_TEST_READY_FILE: readyFile, LUMINO_TEST_DIAGNOSTIC_FILE: diagnosticFile,
        NODE_PATH: [isolatedNodeModules, nodeModules].join(delimiter) }), stdio: ['ignore','pipe','pipe'],
    });
    for (const stream of ['stdout','stderr']) backend[stream].on('data', () => {});
    await new Promise((resolveSpawn, rejectSpawn) => { backend.once('spawn', resolveSpawn); backend.once('error', (failure) => rejectSpawn(new Error(`Backend process launch failed (${failure.code ?? 'unknown'}).`))); });
    stage = 'BACKEND_READY'; await waitForBackend(readyFile, apiPort);
    await startProxy();
    writeEvidence('backend-proxy-ready.json', { runId, status: 'READY', backendSource: true, bindAddress: '127.0.0.1', databaseIdentityVerified: true, postgresqlContainerIdentityVerified: inspectContainer(), apiHealth: 200, proxyAddress: '127.0.0.1', noProductBackendChanges: true });

    stage = 'BUILD_FOR_TESTING';
    const logPath = join(evidence, 'xcodebuild.log'); writeFileSync(logPath, '', { flag: 'wx', mode: 0o600 });
    const build = await runXcodebuild(['build-for-testing','-project',xcodeProject,'-scheme','LuminoStudy','-configuration','Debug','-destination',`id=${deviceId}`,'-derivedDataPath',derivedData], logPath);
    writeEvidence('build-for-testing.json', { exitCode: build.code, signal: build.signal, result: build.code === 0 ? 'BUILD_SUCCEEDED' : 'BUILD_FAILED', derivedDataRunOwned: true });
    if (build.code !== 0 || timedOut) throw new Error('Candidate build-for-testing did not succeed.');
    requireOwnedDirectory(productsDirectory, false); under(productsDirectory, derivedData);
    const runs = readdirSync(productsDirectory, { withFileTypes: true }).filter((entry) => entry.isFile() && entry.name.endsWith('.xctestrun'));
    if (runs.length !== 1) throw new Error('Fresh build did not produce exactly one xctestrun artifact.');
    const xctestrunSource = join(productsDirectory, runs[0].name); requireOwnedFile(xctestrunSource, false);
    const commonEnv = {
      LUMINO_MOBILE_TEST_BASE_URL: `http://127.0.0.1:${proxyPort}/api/v1`,
      LUMINO_MOBILE_TEST_EMAIL: fixture.email, LUMINO_MOBILE_TEST_PASSWORD: fixture.password,
      LUMINO_MOBILE_TEST_GUARDIAN_EMAIL: fixture.guardianEmail,
      LUMINO_MOBILE_TEST_SCHOOL_ID: fixture.schoolId, LUMINO_MOBILE_TEST_OTHER_SCHOOL_ID: fixture.otherSchoolId,
      LUMINO_MOBILE_TEST_STUDENT_ID: fixture.studentId,
      LUMINO_MOBILE_TEST_REFRESH_OBSERVER_URL: `http://127.0.0.1:${proxyPort}/refresh-audit`,
      LUMINO_MOBILE_TEST_REFRESH_HANDLER_URL: `http://127.0.0.1:${proxyPort}/refresh-handler`,
      LUMINO_UI_TEST_RUN_ID: runId,
    };
    const injected = createXctestrunCopy(xctestrunSource, commonEnv);
    writeEvidence('xctestrun-injection.json', injected);
    for (const [name, selector] of selectors) {
      stage = `XCTEST_${name.toUpperCase()}`;
      const resultPath = join(evidence, `${name}.xcresult`);
      const testArgs = ['test-without-building','-xctestrun',xctestrunTempFile,'-destination',`id=${deviceId}`,'-parallel-testing-enabled','NO','-resultBundlePath',resultPath,`-only-testing:${selector}`];
      if (name === 'session-renewal') delayNextExpiredDashboard = true;
      testStarted = true;
      const outcome = await runXcodebuild(testArgs, logPath);
      xcodeExitCode = outcome.code;
      if (outcome.code !== 0 || timedOut) throw new Error(`${name} XCTest exited ${outcome.code ?? 'unknown'}.`);
      testResults.push(summarizeResult(resultPath, selector));
      replaceProgressEvidence('live-xctest-progress.json', { runId, completed: testResults, total: selectors.length });
    }
    if (delayNextExpiredDashboard) throw new Error('The token-expiry UI test did not reach its delayed dashboard request.');
    auditSummary = assertAudit();
    writeEvidence('http-audit-summary.json', { runId, ...auditSummary });
    writeEvidence('http-events.json', { runId, events: events.map(({ sequence, method, path, status }) => ({ sequence, method, path, status })), rawBodiesOrHeadersPersisted: false });
    const executable = join(derivedData, 'Build/Products/Debug-iphonesimulator/LuminoStudy.app/LuminoStudy');
    if (!existsSync(executable)) throw new Error('The built app executable was not found for provenance.');
    executableSha256 = fileSha(executable);
    writeEvidence('candidate-executable.json', { runId, sha256: executableSha256, deviceId });
    for (const [name, selector] of selectors) {
      const attachmentDir = join(evidence, `${name}-attachments`);
      command('xcrun', ['xcresulttool','export','attachments','--path',join(evidence,`${name}.xcresult`),'--output-path',attachmentDir], { timeout: 120_000 });
      if (!existsSync(join(attachmentDir, 'manifest.json'))) throw new Error(`XCTest attachment manifest is missing for ${name}.`);
    }
    testOutcome = 'XCTESTS_PASS_CLEANUP_PENDING';
    writeEvidence('xctest-results.json', { runId, result: testOutcome, selectorResults: testResults, httpAudit: auditSummary, appBinarySha256: executableSha256, deviceId });
  } catch (failure) {
    error = redact(failure instanceof Error ? failure.message : 'Unclassified runner failure.');
  } finally {
    if (proxy?.listening) await new Promise((resolveClose) => proxy.close(resolveClose));
    if (backend && backend.exitCode === null) {
      backend.kill('SIGTERM');
      backendStopped = await new Promise((resolveClose) => { const timer = setTimeout(() => resolveClose(false), 8_000); backend.once('close', () => { clearTimeout(timer); resolveClose(true); }); });
      if (!backendStopped) {
        backend.kill('SIGKILL');
        backendStopped = await new Promise((resolveClose) => { const timer = setTimeout(() => resolveClose(false), 3_000); backend.once('close', () => { clearTimeout(timer); resolveClose(true); }); });
      }
    }
    if (!backendStopped) error ??= 'Run-owned synthetic Backend process did not terminate after SIGTERM/SIGKILL.';
    if (xctestrunTempFile && existsSync(xctestrunTempFile)) {
      try { requireOwnedDirectory(productsDirectory, false); under(xctestrunTempFile, productsDirectory); requireOwnedFile(xctestrunTempFile); rmSync(xctestrunTempFile); } catch { error ??= 'Temporary xctestrun ownership could not be verified for cleanup.'; }
    }
    if (containerId) {
      try {
        const inspect = () => command('docker', ['inspect', containerId, '--format', '{{.Id}}|{{.Name}}|{{index .Config.Labels "com.lumino.ls03021.run"}}|{{index .Config.Labels "com.lumino.ls03021.database"}}'], { check: false });
        const before = inspect();
        if (before.status !== 0) {
          cleanupVerified = /no such (?:object|container)/i.test(before.stderr);
          if (!cleanupVerified) error ??= 'Docker could not verify whether the run-owned PostgreSQL container still exists.';
        } else if (before.stdout.trim() !== `${containerId}|/${containerName}|${runId}|${database}`) {
          error ??= 'PostgreSQL cleanup skipped because exact run ownership could not be verified.';
        } else {
          const removed = command('docker', ['rm','-f',containerId], { check: false });
          if (removed.status !== 0) error ??= 'Docker did not confirm removal of the exact run-owned PostgreSQL container.';
          const after = inspect();
          cleanupVerified = after.status !== 0 && /no such (?:object|container)/i.test(after.stderr);
          if (!cleanupVerified) error ??= 'PostgreSQL removal could not be independently verified.';
        }
      } catch { error ??= 'PostgreSQL owned-resource cleanup could not be verified.'; cleanupVerified = false; }
    } else cleanupVerified = true;
    if (!cleanupVerified) error ??= 'Owned PostgreSQL cleanup did not complete with verified absence.';
    if (evidenceDirectoryReady && existsSync(evidence)) {
      try { requireOwnedDirectory(evidence); writeEvidence('cleanup.json', { runId, backendStopped, proxyClosed: !proxy?.listening, temporaryXctestrunRemoved: !xctestrunTempFile || !existsSync(xctestrunTempFile), postgresRemovedOrNotCreated: cleanupVerified, finishedAt: new Date().toISOString() }); } catch { error ??= 'Cleanup evidence could not be verified.'; }
      if (!error && testOutcome === 'XCTESTS_PASS_CLEANUP_PENDING') {
        testOutcome = 'PASS';
        writeEvidence('run-result.json', { runId, task: 'LS-SP03-02.1 live backend validation', result: testOutcome, selectorResults: testResults, httpAudit: auditSummary, appBinarySha256: executableSha256, deviceId, cleanupVerified: true });
      }
      try { writeEvidence('terminal-state.json', { runId, state: error ? testStarted ? 'TEST_FAILED_OR_INCOMPLETE' : 'BLOCKED_BEFORE_TEST' : 'COMPLETED', stage, error, candidateBranch: 'codex/sprint03-02-1-ios-architecture', deviceId, xcodeExitCode, candidateExecutableSha256: executableSha256, ownedResourceCleanupVerified: cleanupVerified, durationMs: Date.now() - began }); } catch { error ??= 'Final run manifest could not be written.'; }
    }
  }
  if (error) { process.stderr.write(`LS-SP03-02.1 live validation blocked/failed; runId=${runId}; ${error}\n`); process.exitCode = 1; }
  else process.stdout.write(`LS-SP03-02.1 live validation passed; runId=${runId}; isolated cleanup verified.\n`);
}

main().catch((failure) => { process.stderr.write(`LS-SP03-02.1 runner terminated before completion; ${redact(failure instanceof Error ? failure.message : 'unknown failure')}\n`); process.exitCode = 1; });

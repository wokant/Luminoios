import { createHash, randomBytes, randomUUID } from 'node:crypto';
import { spawn, spawnSync } from 'node:child_process';
import { chmodSync, existsSync, lstatSync, mkdirSync, readFileSync, readdirSync, realpathSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { createServer, request } from 'node:http';
import { createServer as createNetServer } from 'node:net';
import { basename, delimiter, dirname, join, relative, resolve, sep } from 'node:path';
import { fileURLToPath } from 'node:url';

const runId = randomUUID().replaceAll('-', '');
const iosRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const candidateRoot = resolve(iosRoot, '..');
const backendRoot = '/Users/leomendez/Documents/Wokant/LuminoWeb-AttendanceCandidate/backend';
const backendRepo = '/Users/leomendez/Documents/Wokant/LuminoWeb-AttendanceCandidate';
const backendTsConfig = join(backendRoot, 'tsconfig.json');
const backendTsNodeRegister = join(backendRoot, 'node_modules/ts-node/register/index.js');
const backendTsNodeTranspileOnly = true;
const testFile = join(iosRoot, 'LuminoStudyUITests/LuminoStudyUITests.swift');
const fixtureScript = join(iosRoot, 'scripts/test-support/ls-sp01-09-attendance-fixture.mjs');
const backendEntrypoint = join(iosRoot, 'scripts/test-support/ls-sp01-09-backend-entrypoint.ts');
const xcodeProject = join(iosRoot, 'LuminoStudy.xcodeproj');
const sharedScheme = join(xcodeProject, 'xcshareddata/xcschemes/LuminoStudy.xcscheme');
const deviceId = '968274C2-91EC-461B-94BD-5837A9F77CE1';
const retryScenario = process.argv.includes('--retry-503');
const diagnosticLoadingScenario = process.argv.includes('--diagnose-loading-200');
if (retryScenario && diagnosticLoadingScenario) throw new Error('Choose either the live retry scenario or the 200-only loading diagnostic.');
const scenarioName = diagnosticLoadingScenario ? 'attendance-loading-diagnostic-200' : retryScenario ? 'attendance-503-retry' : 'attendance-period-filter';
const selector = diagnosticLoadingScenario
  ? 'LuminoStudyUITests/LuminoStudyUITests/testDiagnosticAttendanceLoadingAccessibilityDuringFilteredRequest'
  : 'LuminoStudyUITests/LuminoStudyUITests/testLiveStudentAttendancePeriodSelectionFiltersAndCapturesEvidence';
const evidenceBase = '/Users/leomendez/Documents/Wokant/MD/LuminoStudy/QA-Evidence/Sprint01/iOS/LS-SP01-09';
const evidence = join(evidenceBase, runId);
const approvedBuildEvidence = join(evidenceBase, 'build-20261206-attendance-11');
const buildManifestPath = join(approvedBuildEvidence, 'build-manifest.json');
const derivedData = join(approvedBuildEvidence, 'DerivedData');
const xcresult = join(evidence, 'attendance-ui-tests.xcresult');
const attachments = join(evidence, 'attachments');
const diagnosticScreenshotPath = join(evidence, 'attendance-loading-diagnostic.png');
const backendReadyFile = join(evidence, 'backend-loopback-ready.json');
const backendDiagnosticFile = join(evidence, 'backend-bootstrap-diagnostic.json');
const image = 'postgres:16-alpine';
const containerName = `lumino-ls09-ios-${runId.slice(0, 16)}`;
const database = `lumino_ls09_${runId.slice(0, 16)}`;
const dbPassword = randomBytes(32).toString('base64url');
const jwtSecret = randomBytes(48).toString('base64url');
const excludedPorts = new Set([3213, 3214, 3215]);
const labels = { 'com.lumino.ls09.run': runId, 'com.lumino.ls09.database': database };
const startedAt = new Date().toISOString();
const preflightOnly = process.argv.includes('--preflight-only');
const diagnoseBackendOnly = process.argv.includes('--diagnose-backend-only');
const explicitDestinationAttempt = process.argv.includes('--explicit-destination-attempt');
const events = [];
let containerId = '';
let dbPort = 0;
let apiPort = 0;
let proxyPort = 0;
let backend = null;
let proxy = null;
let fixture = null;
let xcodeExit = null;
let executableSha256 = null;
let testStarted = false;
let timedOut = false;
let stage = 'PREFLIGHT';
let backendProcessResult = null;
let backendSpawnErrorCode = null;
let backendOutput = { stdout: { tail: '', bytes: 0 }, stderr: { tail: '', bytes: 0 } };
let backendClosed = Promise.resolve(null);
let terminalStatePersisted = false;
let isolatedDependency = null;
let xctestrunTempFile = null;
let injectedAttendanceFailure = false;
let diagnosticScreenshotEvidence = null;
let diagnosticAccessibilityNodes = null;

const sha = (data) => createHash('sha256').update(data).digest('hex');
const fileSha = (path) => sha(readFileSync(path));
const json = (name, value) => privateWrite(join(evidence, name), `${JSON.stringify(value, null, 2)}\n`);
function privateWrite(path, contents) {
  const temp = `${path}.tmp-${randomBytes(6).toString('hex')}`;
  writeFileSync(temp, contents, { encoding: 'utf8', flag: 'wx', mode: 0o600 });
  chmodSync(temp, 0o600);
  renameSync(temp, path);
  chmodSync(path, 0o600);
}
function redact(value) {
  let result = String(value ?? '');
  for (const secret of [dbPassword, jwtSecret, fixture?.email, fixture?.password].filter(Boolean)) result = result.split(secret).join('[SYNTHETIC SECRET REDACTED]');
  return result.replace(/\bLUMINO_MOBILE_TEST_PASSWORD\s*[=:]\s*[^\s,;]+/gi, 'LUMINO_MOBILE_TEST_PASSWORD=[REDACTED]')
    .replace(/\bLUMINO_MOBILE_TEST_EMAIL\s*[=:]\s*[^\s,;]+/gi, 'LUMINO_MOBILE_TEST_EMAIL=[REDACTED]')
    .replace(/\b[A-Z0-9._%+-]+@[A-Z0-9.-]+\.[A-Z]{2,}\b/gi, '[EMAIL REDACTED]')
    .replace(/\beyJ[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\.[A-Za-z0-9_-]+\b/g, '[JWT REDACTED]')
    .replace(/(^|[\r\n])([ \t]*(?:cookie|set-cookie|authorization|proxy-authorization)\s*:\s*)[^\r\n]*/gim, '$1$2[REDACTED]')
    .replace(/postgres(?:ql)?:\/\/[^\s"']+/gi, '[DATABASE URL REDACTED]');
}
function captureTail(stream, chunk) {
  stream.bytes += chunk.length;
  stream.tail = (stream.tail + chunk.toString('utf8')).slice(-65_536);
}
function backendFailureSummary() {
  const combined = redact(`${backendOutput.stderr.tail}\n${backendOutput.stdout.tail}`);
  let helperDiagnostic = null;
  if (existsSync(backendDiagnosticFile)) {
    const stat = lstatSync(backendDiagnosticFile);
    if (stat.isSymbolicLink() || !stat.isFile() || stat.uid !== process.getuid() || (stat.mode & 0o777) !== 0o600
      || realpathSync(backendDiagnosticFile) !== backendDiagnosticFile) {
      throw new Error('Backend bootstrap diagnostic failed run ownership or private-mode verification.');
    }
    const parsed = JSON.parse(readFileSync(backendDiagnosticFile, 'utf8'));
    const stages = new Set(['ENVIRONMENT', 'IMPORT_REFLECT_METADATA', 'IMPORT_NEST_PACKAGES', 'IMPORT_APP_MODULE', 'IMPORT_EXCEPTION_FILTER', 'IMPORT_STRUCTURED_LOGGER', 'NEST_CREATE', 'CONFIGURE_APP', 'SWAGGER_DOCUMENT_BUILD', 'SWAGGER_CREATE_DOCUMENT', 'SWAGGER_SETUP', 'LISTEN', 'VERIFY_LOOPBACK', 'WRITE_READY']);
    const errorFamilies = new Set(['swagger_generation', 'module_resolution', 'database_connectivity', 'address_bind', 'configuration', 'filesystem', 'network_or_transport', 'bootstrap']);
    const validName = (value) => typeof value === 'string' && /^[A-Za-z][A-Za-z0-9_$]{0,79}$/.test(value);
    const validCode = (value) => value === null || (typeof value === 'string' && /^(?:ERR_[A-Z0-9_]+|MODULE_NOT_FOUND|E[A-Z0-9_]+|P[0-9]+)$/.test(value));
    const validPackage = (value) => value === null || (typeof value === 'string' && /^(?:@[a-z0-9][a-z0-9._-]*\/)?[a-z0-9][a-z0-9._-]*(?:\/[a-z0-9._-]+)*$/i.test(value));
    const validSanitizedMessage = (value) => value === null || (typeof value === 'string' && value.length > 0 && value.length <= 180
      && /^[A-Za-z][A-Za-z0-9 .,'()_-]*$/.test(value)
      && !/(?:\/|\\|@|password|passwd|secret|token|authorization|cookie|credential|database[_ -]?url|postgres(?:ql)?|mongodb|bearer|api[_ -]?key)/i.test(value));
    const validMessageHash = (value) => value === null || (typeof value === 'string' && /^[a-f0-9]{64}$/.test(value));
    if (parsed.runId !== runId || parsed.state !== 'FAILED' || !stages.has(parsed.stage)
      || parsed.plannedProcessExitCode !== 1 || parsed.plannedSignal !== null
      || !validName(parsed.exceptionClass) || !validCode(parsed.errorCode) || !validPackage(parsed.missingPackage)
      || typeof parsed.category !== 'string' || !errorFamilies.has(parsed.errorFamily)
      || !validSanitizedMessage(parsed.errorMessageSanitized) || !validMessageHash(parsed.errorMessageSha256)
      || (parsed.errorMessageSanitized !== null) === (parsed.errorMessageSha256 !== null)
      || parsed.rawMessagePersisted !== false
      || parsed.stackPersisted !== false || parsed.absolutePathsPersisted !== false) {
      throw new Error('Backend bootstrap diagnostic failed schema or runId reconciliation.');
    }
    helperDiagnostic = parsed;
  }
  const exceptionClass = helperDiagnostic?.exceptionClass ?? combined.match(/(?:^|\n)[^\n]*?\b((?:[A-Za-z][A-Za-z0-9]*(?:Error|Exception))|Error|Exception)(?::|\b)/m)?.[1] ?? null;
  const errorCode = helperDiagnostic?.errorCode ?? combined.match(/\b(ERR_[A-Z0-9_]+|EADDRINUSE|ECONNREFUSED|EACCES|ENOENT|MODULE_NOT_FOUND|P1001|P1000)\b/)?.[1] ?? backendSpawnErrorCode;
  const missingRaw = combined.match(/Cannot find (?:module|package) ['"]([^'"]+)['"]/i)?.[1] ?? null;
  const packagePattern = /^(?:@[a-z0-9][a-z0-9._-]*\/)?[a-z0-9][a-z0-9._-]*(?:\/[a-z0-9._-]+)*$/i;
  const missingPackage = helperDiagnostic?.missingPackage ?? (missingRaw && packagePattern.test(missingRaw) ? missingRaw : null);
  let category = 'unknown';
  if (helperDiagnostic?.category) category = helperDiagnostic.category;
  else if (/cannot find module|module not found|ERR_MODULE_NOT_FOUND/i.test(combined)) category = 'module-resolution';
  else if (/P1001|P1000|ECONNREFUSED|can't reach database|cannot reach database/i.test(combined)) category = 'database-connectivity';
  else if (/EADDRINUSE|address already in use/i.test(combined)) category = 'address-bind';
  else if (/validation error|validation failed|Joi|configuration/i.test(combined)) category = 'configuration';
  else if (/tsx|transform|typescript|ERR_UNKNOWN_FILE_EXTENSION|experimental-loader/i.test(combined)) category = 'typescript-bootstrap';
  else if (backendSpawnErrorCode) category = 'process-spawn';
  return {
    runId, stage: helperDiagnostic?.stage ?? stage, exitCode: backendProcessResult?.exitCode ?? null, signal: backendProcessResult?.signal ?? null,
    spawnErrorCode: backendSpawnErrorCode, exceptionClass, errorCode, category, missingPackage,
    errorFamily: helperDiagnostic?.errorFamily ?? null,
    errorMessageSanitized: helperDiagnostic?.errorMessageSanitized ?? null,
    errorMessageSha256: helperDiagnostic?.errorMessageSha256 ?? null,
    helperDiagnosticPersisted: Boolean(helperDiagnostic),
    diagnosticReconciled: helperDiagnostic ? backendProcessResult?.exitCode === helperDiagnostic.plannedProcessExitCode && backendProcessResult?.signal === helperDiagnostic.plannedSignal : null,
    stdoutBytesObserved: backendOutput.stdout.bytes, stderrBytesObserved: backendOutput.stderr.bytes,
    stdoutTruncatedInMemory: backendOutput.stdout.bytes > backendOutput.stdout.tail.length,
    stderrTruncatedInMemory: backendOutput.stderr.bytes > backendOutput.stderr.tail.length,
    rawOutputPersisted: false,
  };
}
function persistBackendFailure() {
  const summary = backendFailureSummary();
  json('backend-process-diagnostic.json', summary);
  const terminal = summary.diagnosticReconciled === false ? 'BOOTSTRAP_DIAGNOSTIC_EXIT_MISMATCH' : 'BACKEND_EXITED_BEFORE_READY';
  json('terminal-state.json', { runId, stage: summary.stage, state: terminal, processExitCode: summary.exitCode, signal: summary.signal, category: summary.category, errorFamily: summary.errorFamily, errorMessageSanitized: summary.errorMessageSanitized, errorMessageSha256: summary.errorMessageSha256, exceptionClass: summary.exceptionClass, errorCode: summary.errorCode, missingPackage: summary.missingPackage, helperDiagnosticPersisted: summary.helperDiagnosticPersisted, exitSignalReconciled: summary.diagnosticReconciled });
  terminalStatePersisted = true;
  return summary;
}
function command(name, args, options = {}) {
  const result = spawnSync(name, args, { cwd: options.cwd, env: options.env, encoding: 'utf8', timeout: options.timeout ?? 120_000, maxBuffer: 16 * 1024 * 1024 });
  if (result.error || (options.check !== false && result.status !== 0)) throw new Error(`${name} failed (exit ${result.status ?? result.error?.code ?? 'unknown'}).`);
  return { status: result.status, stdout: result.stdout ?? '', stderr: result.stderr ?? '', signal: result.signal ?? null };
}
function safeEnv(extra = {}) {
  const allowed = ['PATH', 'HOME', 'TMPDIR', 'LANG', 'LC_ALL', 'DEVELOPER_DIR'];
  const env = Object.fromEntries(allowed.filter((key) => process.env[key] !== undefined).map((key) => [key, process.env[key]]));
  env.PATH = [dirname(process.execPath), ...(env.PATH ?? '').split(delimiter).filter((entry) => entry && entry !== dirname(process.execPath))].join(delimiter);
  return { ...env, ...extra };
}
function git(args) { return command('git', args, { cwd: candidateRoot }).stdout.trim(); }
function candidateState() {
  const status = command('git', ['status', '--porcelain=v1', '--untracked-files=all'], { cwd: candidateRoot }).stdout.replace(/\r?\n$/, '');
  const allowed = new Set([
    'LuminoStudy/LuminoStudy/Features/Portals/PortalShellView.swift',
    'LuminoStudy/LuminoStudy/Features/StudentDashboard/StudentAcademicViews.swift',
    'LuminoStudy/LuminoStudy/Features/StudentDashboard/StudentDashboardView.swift',
    'LuminoStudy/LuminoStudyTests/StudentDashboardTests.swift',
    'LuminoStudy/LuminoStudyUITests/LuminoStudyUITests.swift',
    'LuminoStudy/scripts/run-ls-sp01-09-ios-attendance.mjs',
    'LuminoStudy/scripts/test-support/ls-sp01-09-attendance-fixture.mjs',
    'LuminoStudy/scripts/test-support/ls-sp01-09-backend-entrypoint.ts',
  ]);
  const paths = status.split('\n').filter(Boolean).map((line) => line.slice(3));
  const unexpected = paths.filter((path) => !allowed.has(path));
  if (unexpected.length) throw new Error(`Unexpected candidate paths: ${unexpected.join(', ')}.`);
  return {
    branch: git(['branch', '--show-current']),
    head: git(['rev-parse', 'HEAD']),
    headTree: git(['rev-parse', 'HEAD^{tree}']),
    worktreeStatus: status.split('\n').filter(Boolean),
    testSha256: fileSha(testFile),
    fixtureHelperSha256: fileSha(fixtureScript),
    backendEntrypointSha256: fileSha(backendEntrypoint),
    sharedSchemeSha256: fileSha(sharedScheme),
    runnerSha256: fileSha(fileURLToPath(import.meta.url)),
  };
}
function schemaFingerprint(path) {
  const source = readFileSync(path, 'utf8');
  let normalized = '', quoted = false, escaped = false, lineComment = false, blockComment = false;
  for (let index = 0; index < source.length; index += 1) {
    const char = source[index], next = source[index + 1];
    if (lineComment) { if (char === '\n') lineComment = false; continue; }
    if (blockComment) { if (char === '*' && next === '/') { blockComment = false; index += 1; } continue; }
    if (quoted) { normalized += char; if (escaped) escaped = false; else if (char === '\\') escaped = true; else if (char === '"') quoted = false; continue; }
    if (char === '"') { quoted = true; normalized += char; continue; }
    if (char === '/' && next === '/') { lineComment = true; index += 1; continue; }
    if (char === '/' && next === '*') { blockComment = true; index += 1; continue; }
    if (!/\s/.test(char)) normalized += char;
  }
  return sha(normalized);
}
function contained(path, root) {
  const relativePath = relative(resolve(root), resolve(path));
  if (!relativePath || relativePath === '..' || relativePath.startsWith(`..${sep}`)) throw new Error('Run path escaped its owner root.');
}
function verifyOwnedDirectory(path) {
  const absolute = resolve(path);
  const stat = lstatSync(absolute);
  if (stat.isSymbolicLink() || !stat.isDirectory() || realpathSync(absolute) !== absolute || stat.uid !== process.getuid()) {
    throw new Error('A Lumino-owned directory failed realpath, type, or ownership verification.');
  }
}
function protectTree(path) {
  const stat = lstatSync(path);
  if (stat.isSymbolicLink()) throw new Error('Symlinks are not allowed in run evidence.');
  if (stat.isDirectory()) {
    chmodSync(path, 0o700);
    for (const entry of readdirSync(path)) protectTree(join(path, entry));
  } else if (stat.isFile()) chmodSync(path, 0o600);
}
async function freePort() {
  for (let tries = 0; tries < 60; tries += 1) {
    const server = createNetServer();
    const port = 40_000 + randomBytes(2).readUInt16BE(0) % 20_000;
    if (excludedPorts.has(port)) continue;
    try {
      await new Promise((resolveListen, rejectListen) => { server.once('error', rejectListen); server.listen(port, '127.0.0.1', resolveListen); });
      await new Promise((resolveClose) => server.close(resolveClose));
      return port;
    } catch { server.close(); }
  }
  throw new Error('No run-owned loopback port was available.');
}
function treeHash(root) {
  const entries = [];
  const visit = (dir) => readdirSync(dir).sort().forEach((name) => {
    const path = join(dir, name);
    const stat = lstatSync(path);
    const rel = relative(root, path).split(sep).join('/');
    if (stat.isSymbolicLink()) entries.push({ path: rel, type: 'symlink' });
    else if (stat.isDirectory()) { entries.push({ path: rel, type: 'directory' }); visit(path); }
    else if (stat.isFile()) entries.push({ path: rel, type: 'file', size: stat.size, sha256: fileSha(path) });
  });
  visit(root);
  const canonical = `${JSON.stringify(entries)}\n`;
  return { method: 'SHA-256 of sorted relative path/type/size/file hash canonical JSON', sha256: sha(canonical), entries };
}
function verifyLockedDependencies() {
  const nodeModulesPath = join(backendRoot, 'node_modules');
  const packageJsonPath = join(backendRoot, 'package.json');
  const packageLockPath = join(backendRoot, 'package-lock.json');
  const packageJson = JSON.parse(readFileSync(packageJsonPath, 'utf8'));
  const packageLock = JSON.parse(readFileSync(packageLockPath, 'utf8'));
  const requiredPackages = ['@nestjs/core', '@prisma/client', 'argon2', 'nodemailer', 'ts-node', 'typescript', 'prisma'];
  const versions = {};
  for (const name of requiredPackages) {
    const path = join(nodeModulesPath, name, 'package.json');
    if (!existsSync(path)) throw new Error(`Locked Backend dependency is absent: ${name}.`);
    const metadata = JSON.parse(readFileSync(path, 'utf8'));
    const lockPath = `node_modules/${name}`;
    const locked = packageLock.packages?.[lockPath];
    if (!locked || metadata.version !== locked.version) throw new Error(`Installed Backend dependency does not match package-lock: ${name}.`);
    if (packageJson.dependencies?.[name] === undefined && packageJson.devDependencies?.[name] === undefined) {
      throw new Error(`Backend dependency is absent from the current manifest: ${name}.`);
    }
    versions[name] = { version: metadata.version, resolved: locked.resolved ?? null, integrity: locked.integrity ?? null };
  }
  const packageLockSha256 = fileSha(packageLockPath);
  return {
    nodeModulesPath,
    metadata: {
      packageManager: 'npm ci', packageJsonSha256: fileSha(packageJsonPath), packageLockSha256,
      nodeVersion: process.version, versions,
      installationPath: relative(backendRepo, nodeModulesPath), projectManifestsModified: false,
    },
  };
}
function civilDate(instant, timeZone) {
  const parts = new Intl.DateTimeFormat('en-CA', {
    timeZone, year: 'numeric', month: '2-digit', day: '2-digit',
  }).formatToParts(instant);
  const values = Object.fromEntries(parts.map(({ type, value }) => [type, value]));
  return `${values.year}-${values.month}-${values.day}`;
}
async function preflight() {
  verifyOwnedDirectory(candidateRoot);
  verifyOwnedDirectory(iosRoot);
  const evidenceParent = dirname(evidenceBase);
  verifyOwnedDirectory(evidenceParent);
  if (!existsSync(evidenceBase)) mkdirSync(evidenceBase, { mode: 0o700 });
  verifyOwnedDirectory(evidenceBase);
  chmodSync(evidenceBase, 0o700);
  const source = readFileSync(testFile, 'utf8');
  const schemeSource = readFileSync(sharedScheme, 'utf8');
  const testActionSource = schemeSource.match(/<TestAction\b[\s\S]*?<\/TestAction>/)?.[0] ?? '';
  const schemeContainsUiTests = testActionSource.includes('LuminoStudyUITests.xctest')
    && testActionSource.includes('BlueprintName="LuminoStudyUITests"');
  const schemeContainsCredentialVariables = /<EnvironmentVariable\b[^>]*key="LUMINO_MOBILE_TEST_(?:BASE_URL|EMAIL|PASSWORD)"/.test(testActionSource);
  if (!schemeContainsUiTests || schemeContainsCredentialVariables) throw new Error('The shared TestAction target or credential-variable policy failed static verification.');
  if (!retryScenario && !diagnosticLoadingScenario) throw new Error('Select the controlled Retry scenario or the 200-only Attendance loading diagnostic.');
  const selectorMethod = diagnosticLoadingScenario
    ? 'testDiagnosticAttendanceLoadingAccessibilityDuringFilteredRequest'
    : 'testLiveStudentAttendancePeriodSelectionFiltersAndCapturesEvidence';
  const count = [...source.matchAll(new RegExp(`func\\s+${selectorMethod}\\s*\\(`, 'g'))].length;
  if (count !== 1) throw new Error('Focal Attendance selector must appear exactly once.');
  const runnerSource = readFileSync(fileURLToPath(import.meta.url), 'utf8');
  if (retryScenario && !runnerSource.includes('attendance-503-retry')) throw new Error('The controlled Attendance 503 scenario is absent from the runner.');
  if (diagnosticLoadingScenario && !runnerSource.includes('attendance-loading-diagnostic-200')) throw new Error('The 200-only loading diagnostic is absent from the runner.');
  const nodeVersion = process.version;
  if (!/^v22\.(2[3-9]|[3-9]\d)\./.test(nodeVersion)) throw new Error(`Node 22.23.5+ required; found ${nodeVersion}.`);
  const lockedDependencies = verifyLockedDependencies();
  for (const path of [fixtureScript, backendEntrypoint, sharedScheme, xcodeProject, join(backendRoot, 'src/main.ts'), backendTsConfig, backendTsNodeRegister, join(backendRoot, 'node_modules/.bin/prisma'), join(backendRoot, 'node_modules/@prisma/client'), join(backendRoot, 'node_modules/argon2')]) {
    if (!existsSync(path)) throw new Error(`Required existing test/backend component is absent: ${relative(candidateRoot, path)}.`);
  }
  const backendStatus = command('git', [
    'status', '--porcelain=v1', '--',
    'backend/src', 'backend/tsconfig.json', 'backend/package.json', 'backend/package-lock.json',
    'prisma/schema.prisma', 'prisma/migrations',
  ], { cwd: backendRepo }).stdout.trim();
  if (backendStatus) throw new Error('Backend or Prisma sources have local changes.');
  verifyOwnedDirectory(approvedBuildEvidence);
  verifyOwnedDirectory(derivedData);
  const approvedBuild = JSON.parse(readFileSync(buildManifestPath, 'utf8'));
  const currentCandidate = candidateState();
  const builtPaths = (approvedBuild.candidate?.status ?? []).map((line) => line.slice(2).trim()).sort();
  const currentPaths = currentCandidate.worktreeStatus.map((line) => line.slice(3)).sort();
  const buildLogPath = join(approvedBuildEvidence, 'xcodebuild.log');
  const buildLogStat = lstatSync(buildLogPath);
  const productSourceFiles = [
    join(iosRoot, 'LuminoStudy/Features/Portals/PortalShellView.swift'),
    join(iosRoot, 'LuminoStudy/Features/StudentDashboard/StudentAcademicViews.swift'),
    join(iosRoot, 'LuminoStudy/Features/StudentDashboard/StudentDashboardView.swift'),
    join(iosRoot, 'LuminoStudyTests/StudentDashboardTests.swift'),
    testFile,
  ];
  const sourcesPrecedeBuild = productSourceFiles.every((path) => lstatSync(path).mtimeMs <= buildLogStat.mtimeMs);
  const currentSourceHashes = Object.fromEntries(productSourceFiles.map((path) => [relative(iosRoot, path), fileSha(path)]));
  if (approvedBuild.result !== 'TEST BUILD SUCCEEDED' || approvedBuild.exitCode !== 0 || approvedBuild.testsExecuted !== false
    || approvedBuild.candidate?.head !== currentCandidate.head || approvedBuild.candidate?.headTree !== currentCandidate.headTree
    || JSON.stringify(builtPaths) !== JSON.stringify(currentPaths) || !sourcesPrecedeBuild
    || JSON.stringify(currentSourceHashes) !== JSON.stringify(approvedBuild.sourceSha256)) {
    throw new Error('The approved generic arm64 build no longer matches this candidate or its Attendance app/UI test sources.');
  }
  const productsDirectory = join(derivedData, 'Build/Products/Debug-iphonesimulator');
  const appExecutable = join(productsDirectory, 'LuminoStudy.app/LuminoStudy');
  const uiTestExecutable = join(productsDirectory, 'LuminoStudyUITests-Runner.app/PlugIns/LuminoStudyUITests.xctest/LuminoStudyUITests');
  if (fileSha(appExecutable) !== approvedBuild.artifacts?.appExecutable?.sha256
    || fileSha(uiTestExecutable) !== approvedBuild.artifacts?.uiTestExecutable?.sha256) {
    throw new Error('The approved generic arm64 app/UI test binary hashes do not match the recorded build.');
  }
  const xctestrunFiles = readdirSync(join(derivedData, 'Build/Products'), { withFileTypes: true })
    .filter((entry) => entry.isFile() && entry.name.endsWith('.xctestrun'));
  if (xctestrunFiles.length !== 1) throw new Error('The approved generic arm64 build does not contain one unambiguous xctestrun artifact.');
  const schema = join(backendRepo, 'prisma/schema.prisma');
  const generatedSchema = join(backendRoot, 'node_modules/.prisma/client/schema.prisma');
  const schemaSha = fileSha(schema);
  if (!existsSync(generatedSchema) || schemaFingerprint(generatedSchema) !== schemaFingerprint(schema)) throw new Error('Generated Prisma client model does not match committed schema.');
  const tsNodeVersion = command(process.execPath, ['-e', "process.stdout.write(require('ts-node/package.json').version)"], { cwd: backendRoot, env: safeEnv() }).stdout.trim();
  if (!/^\d+\.\d+\.\d+$/.test(tsNodeVersion)) throw new Error('The existing ts-node runtime version could not be verified.');
  const tsConfig = JSON.parse(readFileSync(backendTsConfig, 'utf8'));
  const emitDecoratorMetadata = tsConfig.compilerOptions?.emitDecoratorMetadata === true;
  if (!emitDecoratorMetadata) throw new Error('The Backend tsconfig must enable decorator metadata for runtime transpilation.');
  const imageInfo = command('docker', ['image', 'inspect', image, '--format', '{{.Id}}']);
  const migrations = join(backendRepo, 'prisma/migrations');
  const migrationDirs = readdirSync(migrations, { withFileTypes: true }).filter((entry) => entry.isDirectory()).sort((a, b) => a.name.localeCompare(b.name));
  if (migrationDirs.length === 0) throw new Error('Committed migration inventory is empty.');
  verifyOwnedDirectory(evidenceBase);
  if ((lstatSync(evidenceBase).mode & 0o777) !== 0o700) throw new Error('Central evidence root must already have mode 0700.');
  if (existsSync(evidence)) throw new Error('The unique run evidence path already exists; refusing reuse.');
  mkdirSync(evidence, { mode: 0o700 });
  verifyOwnedDirectory(evidence);
  chmodSync(evidence, 0o700);
  contained(evidence, evidenceBase);
  const screenshotProbe = join(evidence, '.attendance-screenshot-output-probe');
  writeFileSync(screenshotProbe, 'ready\n', { encoding: 'utf8', flag: 'wx', mode: 0o600 });
  chmodSync(screenshotProbe, 0o600);
  const screenshotProbeStat = lstatSync(screenshotProbe);
  if (screenshotProbeStat.isSymbolicLink() || !screenshotProbeStat.isFile() || screenshotProbeStat.uid !== process.getuid()
    || realpathSync(screenshotProbe) !== screenshotProbe) throw new Error('Attendance screenshot output preflight failed ownership verification.');
  rmSync(screenshotProbe);
  if (existsSync(screenshotProbe)) throw new Error('Attendance screenshot output preflight could not remove its own probe.');
  const destinations = explicitDestinationAttempt ? '' : command('xcodebuild', [
    '-showdestinations', '-project', xcodeProject, '-scheme', 'LuminoStudy',
    `-only-testing:${selector}`, '-derivedDataPath', derivedData,
  ], { cwd: iosRoot, timeout: 60_000 }).stdout;
  const destinationListedByXcode = explicitDestinationAttempt ? null : destinations.includes(deviceId);
  const bootedDevices = command('xcrun', ['simctl', 'list', 'devices', 'booted'], { cwd: iosRoot, timeout: 30_000 }).stdout;
  const simulatorBooted = bootedDevices.includes(deviceId) && bootedDevices.includes('iPhone 18 Pro');
  json('destination-check.json', {
    runId,
    xcodebuild: explicitDestinationAttempt
      ? { invoked: false, reason: 'owner-authorized explicit destination attempt; actual test-without-building will decide acceptance' }
      : { invoked: true, exitCode: 0, selectedDeviceListed: destinationListedByXcode, outputBytes: Buffer.byteLength(destinations), outputSha256: sha(destinations) },
    simctl: { exitCode: 0, selectedDeviceBooted: simulatorBooted, outputBytes: Buffer.byteLength(bootedDevices), outputSha256: sha(bootedDevices) },
  });
  if ((!explicitDestinationAttempt && !destinationListedByXcode) || !simulatorBooted) {
    throw new Error(`Authorized simulator preflight failed (explicitAttempt=${explicitDestinationAttempt}; xcodeDestination=${destinationListedByXcode}; bootedDevice=${simulatorBooted}).`);
  }
  const backendPaths = [
    'src/main.ts', 'src/app.module.ts', 'src/config/configuration.ts', 'src/config/env.validation.ts',
    'src/common/filters/http-exception.filter.ts', 'src/common/logging/structured.logger.ts',
    'src/database/database.module.ts', 'src/modules/auth/auth.controller.ts', 'src/modules/auth/auth.service.ts',
    'src/modules/client-readiness/client-readiness.controller.ts', 'src/modules/client-readiness/client-readiness.service.ts',
    'package.json', 'package-lock.json',
  ];
  const state = {
    runId, startedAt, task: 'LS-SP01-09 iOS Asistencia only', scenario: scenarioName, candidate: candidateState(),
    lockedDependencies: lockedDependencies.metadata,
    backend: {
      repositoryHead: command('git', ['rev-parse', 'HEAD'], { cwd: backendRepo }).stdout.trim(),
      repositoryTree: command('git', ['rev-parse', 'HEAD^{tree}'], { cwd: backendRepo }).stdout.trim(),
    entrypoint: 'test-only iOS helper imports the existing AppModule and mirrors the common main.ts bootstrap; explicit 127.0.0.1 bind',
      sourceHashes: [...backendPaths.map((path) => ({ path, sha256: fileSha(join(backendRoot, path)) })), { path: 'LuminoStudy/scripts/test-support/ls-sp01-09-backend-entrypoint.ts', sha256: fileSha(backendEntrypoint) }],
      schemaSha256: schemaSha, generatedSchemaSha256: fileSha(generatedSchema), schemaModelFingerprint: schemaFingerprint(schema),
      backendTypeScriptRuntime: { nodeVersion, tsNodeVersion, registerPath: relative(backendRepo, backendTsNodeRegister), tsConfigPath: relative(backendRepo, backendTsConfig), tsConfigSha256: fileSha(backendTsConfig), transpileOnly: backendTsNodeTranspileOnly, emitDecoratorMetadata },
      migrationCount: migrationDirs.length, migrationHashes: migrationDirs.map((entry) => ({ name: entry.name, sha256: fileSha(join(migrations, entry.name, 'migration.sql')) })),
      postgresqlImage: image, postgresqlImageId: imageInfo.stdout.trim(), backendStatus: backendStatus.split('\n').filter(Boolean),
    },
    xcode: {
      project: 'LuminoStudy.xcodeproj', scheme: 'LuminoStudy', sharedSchemeSha256: fileSha(sharedScheme),
      testActionContainsUITests: schemeContainsUiTests, schemeCredentialVariablesAbsent: !schemeContainsCredentialVariables,
      credentialDelivery: 'temporary xctestrun copy at generated Products location', selector, selectorCount: count,
      deviceId, destinationListedByXcode, simulatorBooted, explicitDestinationAttempt,
      destinationSource: explicitDestinationAttempt ? 'owner-authorized explicit xcodebuild destination' : 'Xcode compatible destination list',
      derivedDataPath: relative(evidenceBase, derivedData), reusedApprovedBuild: true,
      approvedBuildManifestSha256: fileSha(buildManifestPath), approvedAppSha256: approvedBuild.artifacts.appExecutable.sha256,
      approvedUiTestSha256: approvedBuild.artifacts.uiTestExecutable.sha256,
    },
    excludedPorts: [...excludedPorts], noHistoricalContainersInspected: true,
  };
  json('initial-context-manifest.json', state);
  json('preflight.json', { runId, result: 'PASS', scenario: scenarioName, nodeVersion, selectorCount: count, simulatorUuid: deviceId, destinationListedByXcode, explicitDestinationAttempt, simulatorBooted, schemeDiscovered: true, backendSourceClean: true, generatedSchemaMatches: true, postgresqlImageAvailable: true, lockedDependencies: lockedDependencies.metadata, backendTranspileOnly: backendTsNodeTranspileOnly, emitDecoratorMetadata, dependenciesRestoredBeforePreflight: true });
  isolatedDependency = lockedDependencies;
  return state;
}
function inspectContainer() {
  const result = command('docker', ['inspect', containerId, '--format', '{{.Id}}|{{.Name}}|{{index .Config.Labels "com.lumino.ls09.run"}}|{{index .Config.Labels "com.lumino.ls09.database"}}|{{.State.Running}}|{{range .NetworkSettings.Ports}}{{(index . 0).HostIp}}:{{(index . 0).HostPort}}{{end}}']);
  const [id, name, ownerRun, ownerDb, running, port] = result.stdout.trim().split('|');
  if (id !== containerId || name !== `/${containerName}` || ownerRun !== runId || ownerDb !== database) throw new Error('Run-owned PostgreSQL identity could not be proved.');
  const match = port?.match(/^127\.0\.0\.1:(\d+)$/);
  if (!match || excludedPorts.has(Number(match[1]))) throw new Error('PostgreSQL binding overlaps a forbidden port or is not loopback.');
  dbPort = Number(match[1]);
  return running === 'true';
}
async function waitForPostgres() {
  const until = Date.now() + 60_000;
  while (Date.now() < until) {
    if (inspectContainer() && command('docker', ['exec', containerId, 'pg_isready', '-U', database, '-d', database], { check: false, timeout: 10_000 }).status === 0) return;
    await new Promise((resolveWait) => setTimeout(resolveWait, 750));
  }
  throw new Error('Run-owned PostgreSQL did not become ready.');
}
function dbUrl() { return `postgresql://${database}:${dbPassword}@127.0.0.1:${dbPort}/${database}?schema=public`; }
async function waitForBackend() {
  const until = Date.now() + 60_000;
  while (Date.now() < until) {
    if (backend.exitCode !== null) {
      await backendClosed;
      const summary = persistBackendFailure();
      throw new Error(`Backend source process exited before readiness (exit ${summary.exitCode ?? 'unknown'}).`);
    }
    if (!existsSync(backendReadyFile)) {
      await new Promise((resolveWait) => setTimeout(resolveWait, 250));
      continue;
    }
    let binding;
    try { binding = JSON.parse(readFileSync(backendReadyFile, 'utf8')); } catch { throw new Error('Backend loopback readiness proof is malformed.'); }
    if (binding.runId !== runId || binding.address !== '127.0.0.1' || Number(binding.port) !== apiPort) throw new Error('Backend loopback readiness proof did not match this run.');
    const status = await new Promise((done) => {
      const req = request(`http://127.0.0.1:${apiPort}/api/v1/docs`, { timeout: 1500 }, (response) => { response.resume(); response.once('end', () => done(response.statusCode ?? 0)); });
      req.once('error', () => done(0));
      req.once('timeout', () => { req.destroy(); done(0); });
      req.end();
    });
    if (status === 200) return;
    await new Promise((resolveWait) => setTimeout(resolveWait, 500));
  }
  throw new Error('Backend source did not answer its loopback readiness request.');
}
const auditedRoutes = new Set(['POST /auth/mobile/login', 'GET /auth/me', 'GET /student-portal/dashboard', 'GET /student-portal/attendance']);
function route(method, url) {
  const path = new URL(url, 'http://127.0.0.1').pathname.replace(/^\/api\/v1/, '');
  const candidate = `${method} ${path}`;
  return auditedRoutes.has(candidate) ? candidate : 'unclassified';
}
function persistEvents() {
  json('http-events.json', { runId, fields: ['sequence', 'method', 'normalizedRoute', 'status', 'elapsedMs', 'source', 'academicPeriodFilterPresent', 'academicPeriodIdSha256'], events });
}
function queryEvidence(input) {
  const value = new URL(input.url ?? '/', 'http://127.0.0.1').searchParams.get('academicPeriodId');
  return { academicPeriodFilterPresent: Boolean(value), academicPeriodIdSha256: value ? sha(value) : null };
}
function capturePendingAttendanceScreenshot() {
  verifyOwnedDirectory(evidence);
  command('xcrun', ['simctl', 'io', deviceId, 'screenshot', diagnosticScreenshotPath], { cwd: iosRoot, timeout: 30_000 });
  const file = lstatSync(diagnosticScreenshotPath);
  if (file.isSymbolicLink() || !file.isFile() || file.uid !== process.getuid() || realpathSync(diagnosticScreenshotPath) !== diagnosticScreenshotPath) {
    throw new Error('Loading diagnostic screenshot failed ownership verification.');
  }
  chmodSync(diagnosticScreenshotPath, 0o600);
  const bytes = readFileSync(diagnosticScreenshotPath);
  if (bytes.length < 8 || !bytes.subarray(0, 8).equals(Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]))) throw new Error('Loading diagnostic screenshot is not a PNG.');
  diagnosticScreenshotEvidence = { path: relative(evidence, diagnosticScreenshotPath), sha256: sha(bytes), sizeBytes: bytes.length, capturePoint: 'filtered attendance request pending; upstream not started' };
  json('attendance-loading-screenshot.json', { runId, ...diagnosticScreenshotEvidence });
}
function persistAllowlistedAccessibilitySnapshot(logPath) {
  const marker = 'ATTENDANCE_A11Y_DIAGNOSTIC=';
  const matches = readFileSync(logPath, 'utf8').split(/\r?\n/).filter((line) => line.includes(marker));
  if (matches.length !== 1) throw new Error('Expected exactly one sanitized Attendance accessibility snapshot from XCTest.');
  const encoded = matches[0].slice(matches[0].indexOf(marker) + marker.length);
  const nodes = JSON.parse(encoded);
  const allowedIdentifiers = new Set(['studentAttendance', 'studentAttendancePeriodFilter', 'studentAttendanceLoadingIndicator', 'studentAttendanceDate', 'studentAttendanceRetry']);
  const allowedLabels = new Set(['Actualizando asistencia…', 'Updating attendance…', 'Cargando asistencia…', 'Loading attendance…', 'Synthetic Attendance Period 1', 'Synthetic Attendance Mathematics', 'Ausente', 'Absent']);
  const allowedRoles = new Set(['StaticText', 'Other', 'Picker', 'Button', 'ScrollView', 'ProgressIndicator', 'ActivityIndicator']);
  if (!Array.isArray(nodes)) throw new Error('Attendance accessibility snapshot is not a node array.');
  const sanitized = nodes.map((node) => {
    if (!node || Object.keys(node).sort().join(',') !== 'identifier,label,role'
      || !allowedRoles.has(node.role)
      || !(allowedIdentifiers.has(node.identifier) || allowedLabels.has(node.label))
      || (node.identifier !== '' && !allowedIdentifiers.has(node.identifier))
      || (node.label !== '' && !allowedLabels.has(node.label))) {
      throw new Error('Attendance accessibility snapshot contained a field outside the allowlist.');
    }
    return { role: node.role, label: node.label, identifier: node.identifier };
  });
  diagnosticAccessibilityNodes = sanitized;
  json('attendance-accessibility-snapshot.json', { runId, capturePoint: 'filtered attendance request pending', allowedFields: ['role', 'label', 'identifier'], nodeCount: sanitized.length, nodes: sanitized });
}
function startProxy() {
  proxy = createServer(async (input, output) => {
    const started = process.hrtime.bigint();
    const normalizedRoute = route(input.method ?? 'UNKNOWN', input.url ?? '/');
    const query = queryEvidence(input);
    const isFilteredAttendance = normalizedRoute === 'GET /student-portal/attendance'
      && query.academicPeriodFilterPresent
      && query.academicPeriodIdSha256 === sha(fixture.academicPeriodId);
    if (diagnosticLoadingScenario && isFilteredAttendance && !diagnosticScreenshotEvidence) {
      input.resume();
      await new Promise((resolveWait) => setTimeout(resolveWait, 1_000));
      capturePendingAttendanceScreenshot();
      await new Promise((resolveWait) => setTimeout(resolveWait, 5_000));
    }
    if (retryScenario && isFilteredAttendance && !injectedAttendanceFailure) {
      injectedAttendanceFailure = true;
      input.resume();
      await new Promise((resolveDelay) => setTimeout(resolveDelay, 8_000));
      output.writeHead(503, { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' });
      output.end();
      events.push({ sequence: events.length + 1, method: input.method, normalizedRoute, status: 503, source: 'run-owned-proxy-control', elapsedMs: Number(process.hrtime.bigint() - started) / 1_000_000, ...query });
      persistEvents();
      return;
    }
    const upstream = request({ hostname: '127.0.0.1', port: apiPort, method: input.method, path: input.url, headers: input.headers }, (response) => {
      response.once('end', () => {
        events.push({ sequence: events.length + 1, method: input.method, normalizedRoute, status: response.statusCode ?? 502, source: 'synthetic-backend', elapsedMs: Number(process.hrtime.bigint() - started) / 1_000_000, ...query });
        persistEvents();
      });
      if (retryScenario && isFilteredAttendance && injectedAttendanceFailure) {
        response.pause();
        output.writeHead(response.statusCode ?? 502, response.headers);
        setTimeout(() => response.pipe(output), 1_500);
      } else {
        output.writeHead(response.statusCode ?? 502, response.headers);
        response.pipe(output);
      }
    });
    upstream.once('error', () => {
      if (!output.headersSent) output.writeHead(502);
      output.end();
      events.push({ sequence: events.length + 1, method: input.method, normalizedRoute, status: 502, source: 'upstream-error', ...query });
      persistEvents();
    });
    input.pipe(upstream);
  });
  return new Promise((resolveListen, rejectListen) => { proxy.once('error', rejectListen); proxy.listen(proxyPort, '127.0.0.1', resolveListen); });
}
function verifyXcresult() {
  const result = command('xcrun', ['xcresulttool', 'get', 'test-results', 'summary', '--path', xcresult, '--format', 'json']);
  const summary = JSON.parse(result.stdout);
  const total = Number(summary.totalTestCount ?? summary.totalTests ?? 0);
  const passed = Number(summary.passedTests ?? summary.passedTestsCount ?? 0);
  const failed = Number(summary.failedTests ?? summary.failedTestsCount ?? 0);
  const skipped = Number(summary.skippedTests ?? summary.skippedTestsCount ?? 0);
  if (summary.result !== 'Passed' || total !== 1 || passed !== 1 || failed !== 0 || skipped !== 0) throw new Error('xcresult did not prove one passing Attendance XCTest.');
  json('xcodebuild-result-summary.json', { runId, result: summary.result, totalTestCount: total, passedTests: passed, failedTests: failed, skippedTests: skipped, selector });
  return { total, passed, failed, skipped, result: summary.result };
}
async function runXcodebuild(args, logPath, env = safeEnv()) {
  return new Promise((done, fail) => {
    const child = spawn('xcodebuild', args, { cwd: iosRoot, env, stdio: ['ignore', 'pipe', 'pipe'] });
    const buffers = { stdout: '', stderr: '' };
    const append = (stream, chunk) => {
      buffers[stream] += chunk.toString('utf8');
      const lines = buffers[stream].split(/\r?\n/); buffers[stream] = lines.pop() ?? '';
      for (const line of lines) writeFileSync(logPath, `[${stream}] ${redact(line)}\n`, { encoding: 'utf8', flag: 'a', mode: 0o600 });
    };
    child.stdout.setEncoding('utf8').on('data', (chunk) => append('stdout', chunk));
    child.stderr.setEncoding('utf8').on('data', (chunk) => append('stderr', chunk));
    const timer = setTimeout(() => { timedOut = true; child.kill('SIGTERM'); }, 30 * 60_000);
    child.once('error', (failure) => { clearTimeout(timer); fail(new Error(`xcodebuild launch failed (${failure.code ?? 'unknown'}).`)); });
    child.once('close', (code, signal) => {
      clearTimeout(timer);
      for (const stream of ['stdout', 'stderr']) if (buffers[stream]) writeFileSync(logPath, `[${stream}] ${redact(buffers[stream])}\n`, { encoding: 'utf8', flag: 'a', mode: 0o600 });
      chmodSync(logPath, 0o600);
      done({ code, signal });
    });
  });
}
function createSecretXctestrunCopy(source, productsDirectory, environment) {
  const expectedProductsDirectory = join(derivedData, 'Build/Products');
  if (productsDirectory !== expectedProductsDirectory || dirname(source) !== productsDirectory) {
    throw new Error('The generated xctestrun is not in the verified Products directory.');
  }
  verifyOwnedDirectory(productsDirectory);
  contained(productsDirectory, derivedData);
  const originalSha256 = fileSha(source);
  xctestrunTempFile = join(productsDirectory, `LuminoStudy-${runId}-synthetic.xctestrun`);
  const patchScript = [
    'import os, plistlib, sys',
    'source, destination = sys.argv[1:3]',
    'with open(source, "rb") as stream: payload = plistlib.load(stream)',
    'target = payload.get("LuminoStudyUITests")',
    'if not isinstance(target, dict): raise SystemExit("Expected UI test target is absent")',
    'variables = target.get("EnvironmentVariables")',
    'if not isinstance(variables, dict): raise SystemExit("Test target environment dictionary is absent")',
    'keys = ("LUMINO_MOBILE_TEST_BASE_URL", "LUMINO_MOBILE_TEST_EMAIL", "LUMINO_MOBILE_TEST_PASSWORD")',
    'if any(not os.environ.get(key) for key in keys): raise SystemExit("Required synthetic test settings are absent")',
    'variables.update({key: os.environ[key] for key in keys})',
    'descriptor = os.open(destination, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)',
    'with os.fdopen(descriptor, "wb") as stream: plistlib.dump(payload, stream, fmt=plistlib.FMT_BINARY, sort_keys=False)',
    'with open(destination, "rb") as stream: written = plistlib.load(stream)',
    'written_variables = written["LuminoStudyUITests"].get("EnvironmentVariables", {})',
    'if any(written_variables.get(key) != os.environ[key] for key in keys): raise SystemExit("Synthetic test settings did not persist in xctestrun")',
  ].join('\n');
  command('python3', ['-c', patchScript, source, xctestrunTempFile], { cwd: iosRoot, env: safeEnv(environment), timeout: 30_000 });
  chmodSync(xctestrunTempFile, 0o600);
  const copied = lstatSync(xctestrunTempFile);
  if (copied.isSymbolicLink() || !copied.isFile() || copied.uid !== process.getuid()
    || (copied.mode & 0o777) !== 0o600 || realpathSync(xctestrunTempFile) !== xctestrunTempFile) {
    throw new Error('The credential-bearing xctestrun copy failed private file verification.');
  }
  if (dirname(xctestrunTempFile) !== productsDirectory) throw new Error('The copied xctestrun is not adjacent to its source.');
  contained(xctestrunTempFile, productsDirectory);
  if (fileSha(source) !== originalSha256) throw new Error('The source xctestrun changed while creating its private copy.');
  return {
    targetName: 'LuminoStudyUITests',
    sourceSha256: originalSha256,
    patchedSha256: fileSha(xctestrunTempFile),
    patchedSizeBytes: copied.size,
    copyName: basename(xctestrunTempFile),
    copyAdjacentToSource: true,
    productsDirectoryRelative: relative(derivedData, productsDirectory),
    injectedVariableNames: ['LUMINO_MOBILE_TEST_BASE_URL', 'LUMINO_MOBILE_TEST_EMAIL', 'LUMINO_MOBILE_TEST_PASSWORD'],
    fileMode: '0600', syntheticValuesInManifest: false, removedByExactPathInFinally: true,
  };
}
function cleanupSecretXctestrunCopy() {
  if (!xctestrunTempFile) return 'NOT_CREATED';
  try {
    const productsDirectory = join(derivedData, 'Build/Products');
    verifyOwnedDirectory(productsDirectory);
    contained(productsDirectory, derivedData);
    if (dirname(xctestrunTempFile) !== productsDirectory || basename(xctestrunTempFile) !== `LuminoStudy-${runId}-synthetic.xctestrun`) return 'PRESERVED_PATH_MISMATCH';
    if (existsSync(xctestrunTempFile)) {
      const file = lstatSync(xctestrunTempFile);
      if (file.isSymbolicLink() || !file.isFile() || file.uid !== process.getuid() || realpathSync(xctestrunTempFile) !== xctestrunTempFile) return 'PRESERVED_IDENTITY_UNVERIFIED';
      rmSync(xctestrunTempFile);
    }
    return existsSync(xctestrunTempFile) ? 'REMOVE_NOT_VERIFIED' : 'REMOVED_VERIFIED';
  } catch {
    return 'CLEANUP_VERIFICATION_FAILED';
  }
}
function exactCleanup() {
  if (!containerId) return { postgres: 'NOT_CREATED', postgresVerified: true };
  const inspected = command('docker', ['inspect', containerId, '--format', '{{.Id}}|{{.Name}}|{{index .Config.Labels "com.lumino.ls09.run"}}|{{index .Config.Labels "com.lumino.ls09.database"}}'], { check: false });
  if (inspected.status !== 0) return { postgres: 'ALREADY_ABSENT', postgresVerified: true };
  if (inspected.stdout.trim() !== `${containerId}|/${containerName}|${runId}|${database}`) return { postgres: 'OWNERSHIP_MISMATCH_PRESERVED', postgresVerified: false };
  command('docker', ['rm', '-f', containerId]);
  const absent = command('docker', ['inspect', containerId], { check: false }).status !== 0;
  return { postgres: absent ? 'REMOVED_VERIFIED' : 'REMOVE_NOT_VERIFIED', postgresVerified: absent };
}
async function main() {
  let error = null;
  let result = null;
  let baseline = null;
  let cleanupStatus = {};
  try {
    baseline = await preflight();
    if (preflightOnly) return;
    stage = 'PORT_ALLOCATION';
    [dbPort, apiPort, proxyPort] = await Promise.all([freePort(), freePort(), freePort()]);
    if (new Set([dbPort, apiPort, proxyPort]).size !== 3 || [dbPort, apiPort, proxyPort].some((port) => excludedPorts.has(port))) throw new Error('Run-owned ports are duplicated or protected.');
    const env = safeEnv({ POSTGRES_DB: database, POSTGRES_USER: database, POSTGRES_PASSWORD: dbPassword });
    stage = 'POSTGRES_START';
    containerId = command('docker', [
      'run', '--detach', '--pull=never', '--name', containerName,
      '--label', `${Object.keys(labels)[0]}=${runId}`, '--label', `${Object.keys(labels)[1]}=${database}`,
      '--publish', `127.0.0.1:${dbPort}:5432`, '--tmpfs', '/var/lib/postgresql/data:rw,size=1073741824',
      '-e', 'POSTGRES_DB', '-e', 'POSTGRES_USER', '-e', 'POSTGRES_PASSWORD', image,
    ], { env, timeout: 120_000 }).stdout.trim();
    if (!/^[0-9a-f]{64}$/i.test(containerId) || !inspectContainer()) throw new Error('New PostgreSQL container identity/running state failed verification.');
    json('resources.json', { runId, containerName, containerId, labels, database, image, dbPort, apiPort, proxyPort, bindAddress: '127.0.0.1' });
    stage = 'POSTGRES_READINESS';
    await waitForPostgres();
    const url = dbUrl();
    stage = 'MIGRATIONS';
    const migration = command(join(backendRoot, 'node_modules/.bin/prisma'), ['migrate', 'deploy', '--schema', '../prisma/schema.prisma'], { cwd: backendRoot, env: safeEnv({ DATABASE_URL: url, NODE_ENV: 'test' }), timeout: 300_000 });
    json('migration-result.json', { runId, exitCode: migration.status, outputSha256: sha(redact(migration.stdout + migration.stderr)) });
    stage = 'FIXTURE_SETUP';
    fixture = JSON.parse(command(process.execPath, [fixtureScript], { cwd: candidateRoot, env: safeEnv({ DATABASE_URL: url, LUMINO_BACKEND_ROOT: backendRoot, LUMINO_EXPECTED_DATABASE: database, LUMINO_EXPECTED_DATABASE_USER: database }), timeout: 180_000 }).stdout);
    json('fixture-summary.json', {
      runId, account: 'unique synthetic credentials held in memory only', school: fixture.schoolLabel, role: fixture.role,
      academicPeriodLabel: fixture.academicPeriodLabel, academicPeriodIdSha256: sha(fixture.academicPeriodId),
      classroom: fixture.classroomLabel, subject: fixture.subjectLabel, attendanceDate: fixture.attendanceDate,
      dayOfWeek: fixture.dayOfWeek, status: fixture.status, note: fixture.note, summary: fixture.summary,
      scenario: scenarioName,
    });

    stage = 'BACKEND_STARTUP';
    backendOutput = { stdout: { tail: '', bytes: 0 }, stderr: { tail: '', bytes: 0 } };
    isolatedDependency = verifyLockedDependencies();
    backend = spawn(process.execPath, ['-r', backendTsNodeRegister, backendEntrypoint], {
      cwd: backendRoot,
      env: safeEnv({ NODE_ENV: 'test', TS_NODE_PROJECT: backendTsConfig, TS_NODE_TRANSPILE_ONLY: String(backendTsNodeTranspileOnly), PORT: String(apiPort), CORS_ORIGIN: 'http://127.0.0.1', DATABASE_URL: url, JWT_SECRET: jwtSecret, JWT_ACCESS_TTL: '15m', JWT_ACCESS_TTL_SECONDS: '900', LUMINO_BACKEND_ROOT: backendRoot, LUMINO_TEST_RUN_ID: runId, LUMINO_TEST_READY_FILE: backendReadyFile, LUMINO_TEST_DIAGNOSTIC_FILE: backendDiagnosticFile, NODE_PATH: [isolatedDependency.nodeModulesPath, join(backendRoot, 'node_modules')].join(delimiter) }),
      stdio: ['ignore', 'pipe', 'pipe'],
    });
    backend.stdout.on('data', (chunk) => captureTail(backendOutput.stdout, chunk));
    backend.stderr.on('data', (chunk) => captureTail(backendOutput.stderr, chunk));
    backendClosed = new Promise((resolveClose) => backend.once('close', (exitCode, signal) => {
      backendProcessResult = { exitCode, signal };
      resolveClose(backendProcessResult);
    }));
    await new Promise((resolveSpawn, rejectSpawn) => {
      backend.once('spawn', resolveSpawn);
      backend.once('error', (failure) => { backendSpawnErrorCode = failure.code ?? 'UNKNOWN'; rejectSpawn(new Error(`Backend process could not start (${backendSpawnErrorCode}).`)); });
    });
    stage = 'BACKEND_READINESS';
    await waitForBackend();
    json('backend-process-diagnostic.json', { runId, state: 'READY', stage, exitCode: null, signal: null, boundAddress: '127.0.0.1', readyProofSha256: fileSha(backendReadyFile), rawOutputPersisted: false, stdoutBytesObserved: backendOutput.stdout.bytes, stderrBytesObserved: backendOutput.stderr.bytes });
    if (diagnoseBackendOnly) {
      stage = 'BACKEND_READY_DIAGNOSTIC_ONLY';
      json('terminal-state.json', { runId, state: 'DIAGNOSTIC_READY', stage, backendReadyProofSha256: fileSha(backendReadyFile), testStarted: false });
      terminalStatePersisted = true;
      return;
    }
    stage = 'PROXY_STARTUP';
    await startProxy();
    json('pre-live-ready.json', { runId, status: 'READY', backendSource: true, backendBoundAddress: '127.0.0.1', backendLoopbackProofSha256: fileSha(backendReadyFile), postgresOwned: inspectContainer(), backendHealth: 200, proxyListening: proxy.listening, selector, deviceId, scenario: scenarioName });

    const logPath = join(evidence, 'xcodebuild.log');
    writeFileSync(logPath, '', { flag: 'wx', mode: 0o600 });
    const productsPath = join(derivedData, 'Build/Products');
    verifyOwnedDirectory(productsPath);
    const generatedXctestruns = readdirSync(productsPath, { withFileTypes: true }).filter((entry) => entry.isFile() && entry.name.endsWith('.xctestrun'));
    if (generatedXctestruns.length !== 1) throw new Error('The current build did not produce one unambiguous xctestrun file.');
    const sourceXctestrun = join(productsPath, generatedXctestruns[0].name);
    const sourceStat = lstatSync(sourceXctestrun);
    if (sourceStat.isSymbolicLink() || !sourceStat.isFile() || sourceStat.uid !== process.getuid()
      || realpathSync(sourceXctestrun) !== sourceXctestrun) throw new Error('The generated xctestrun failed ownership verification.');
    contained(sourceXctestrun, derivedData);
    const testEnvironment = {
      LUMINO_MOBILE_TEST_BASE_URL: `http://127.0.0.1:${proxyPort}/api/v1`,
      LUMINO_MOBILE_TEST_EMAIL: fixture.email,
      LUMINO_MOBILE_TEST_PASSWORD: fixture.password,
    };
    const xctestrunProof = createSecretXctestrunCopy(sourceXctestrun, productsPath, testEnvironment);
    json('xctestrun-injection.json', { runId, ...xctestrunProof });

    stage = 'XCODE_TEST_WITHOUT_BUILDING';
    const approvedBuild = JSON.parse(readFileSync(buildManifestPath, 'utf8'));
    json('build-reuse.json', {
      runId, reused: true, buildRunId: 'build-20261206-attendance-11',
      buildManifestSha256: fileSha(buildManifestPath), approvedAppSha256: approvedBuild.artifacts.appExecutable.sha256,
      approvedUiTestSha256: approvedBuild.artifacts.uiTestExecutable.sha256,
      candidateHead: git(['rev-parse', 'HEAD']), candidateTree: git(['rev-parse', 'HEAD^{tree}']), rebuilding: false,
    });
    testStarted = true;
    const testArgs = [
      'test-without-building', '-xctestrun', xctestrunTempFile,
      '-destination', `id=${deviceId}`, '-resultBundlePath', xcresult,
      `-only-testing:${selector}`,
    ];
    const outcome = await runXcodebuild(testArgs, logPath);
    xcodeExit = outcome.code;
    json('xcodebuild-exit.json', { runId, exitCode: outcome.code, signal: outcome.signal, timedOut, selector, result: outcome.code === 0 ? 'EXITED_ZERO' : 'EXITED_NONZERO' });
    if (outcome.code !== 0 || timedOut) throw new Error(`Focal xcodebuild exited ${outcome.code ?? 'unknown'}.`);
    const testSummary = verifyXcresult();
    const appExecutable = join(derivedData, 'Build/Products/Debug-iphonesimulator/LuminoStudy.app/LuminoStudy');
    if (!existsSync(appExecutable)) throw new Error('Built app executable was not found before cleanup.');
    const executableDigest = fileSha(appExecutable);
    if (executableDigest !== approvedBuild.artifacts.appExecutable.sha256) throw new Error('The executed app binary no longer matches the approved generic arm64 build.');
    json('executable-provenance.json', { runId, path: relative(evidenceBase, appExecutable), sha256: executableDigest, deviceId, reusedBuildRunId: 'build-20261206-attendance-11' });
    const persistedExecutable = JSON.parse(readFileSync(join(evidence, 'executable-provenance.json'), 'utf8'));
    if (persistedExecutable.runId !== runId || persistedExecutable.sha256 !== executableDigest) throw new Error('Executable hash did not persist exactly before cleanup.');
    executableSha256 = executableDigest;
    if (diagnosticLoadingScenario) {
      persistAllowlistedAccessibilitySnapshot(logPath);
      if (!diagnosticScreenshotEvidence || !existsSync(diagnosticScreenshotPath)) throw new Error('Pending-loading screenshot was not captured before the upstream response.');
      json('screenshot-evidence.json', { runId, screenshots: [diagnosticScreenshotEvidence], source: 'simctl capture while synthetic proxy response was pending' });
    } else {
      command('xcrun', ['xcresulttool', 'export', 'attachments', '--path', xcresult, '--output-path', attachments], { timeout: 120_000 });
      const pngs = [];
      const walk = (dir) => readdirSync(dir, { withFileTypes: true }).forEach((entry) => { const path = join(dir, entry.name); if (entry.isDirectory()) walk(path); else if (entry.isFile() && entry.name.endsWith('.png')) pngs.push(path); });
      walk(attachments);
      const attachmentManifest = join(attachments, 'manifest.json');
      if (!existsSync(attachmentManifest)) throw new Error('Schedule screenshot manifest is missing.');
      const attachmentsManifest = JSON.parse(readFileSync(attachmentManifest, 'utf8'));
      const attachmentRecords = Array.isArray(attachmentsManifest) ? attachmentsManifest.flatMap((entry) => entry.attachments ?? []) : [];
      const expectedScreenshots = retryScenario
        ? ['LS-SP01-UI-ios-attendance-loading-period-selected', 'LS-SP01-UI-ios-attendance-http-503', 'LS-SP01-UI-ios-attendance-period-filtered']
        : ['LS-SP01-UI-ios-attendance-period-filtered'];
      const attachmentNames = attachmentRecords.map((entry) => String(entry.suggestedHumanReadableName ?? '').replace(/_\d+_[0-9A-F-]+\.png$/i, ''));
      if (pngs.length !== expectedScreenshots.length || expectedScreenshots.some((name) => !attachmentNames.includes(name))) {
        throw new Error('Attendance visual evidence is missing or ambiguous.');
      }
      const screenshotEvidence = pngs.map((path) => ({ path: relative(evidence, path), sha256: fileSha(path) }));
      json('screenshot-evidence.json', retryScenario
        ? { runId, screenshots: screenshotEvidence, attachmentManifestSha256: fileSha(attachmentManifest) }
        : { runId, ...screenshotEvidence[0], attachmentManifestSha256: fileSha(attachmentManifest) });
    }
    json('xcresult-integrity.json', { runId, ...treeHash(xcresult) });
    persistEvents();
    const login = events.some((item) => item.normalizedRoute === 'POST /auth/mobile/login' && item.status === 200);
    const dashboard = events.some((item) => item.normalizedRoute === 'GET /student-portal/dashboard' && item.status === 200);
    const attendanceRequests = events.filter((item) => item.normalizedRoute === 'GET /student-portal/attendance');
    const attendanceStatuses = attendanceRequests.map((item) => item.status);
    const periodRequest = attendanceRequests.find((item) => item.academicPeriodFilterPresent);
    const periodFilterMatchedFixture = Boolean(periodRequest && periodRequest.academicPeriodIdSha256 === sha(fixture.academicPeriodId));
    const injectedAttendance503 = retryScenario && attendanceRequests[1]?.source === 'run-owned-proxy-control';
    const retryHttpSequence = retryScenario && attendanceStatuses.length === 3
      && attendanceStatuses[0] === 200 && attendanceStatuses[1] === 503 && attendanceStatuses[2] === 200
      && attendanceRequests[0]?.source === 'synthetic-backend'
      && injectedAttendance503 && attendanceRequests[2]?.source === 'synthetic-backend'
      && attendanceRequests[1]?.academicPeriodIdSha256 === sha(fixture.academicPeriodId)
      && attendanceRequests[2]?.academicPeriodIdSha256 === sha(fixture.academicPeriodId);
    const diagnosticLoadingHttpSequence = diagnosticLoadingScenario && attendanceStatuses.length === 2
      && attendanceStatuses[0] === 200 && attendanceStatuses[1] === 200
      && attendanceRequests[0]?.source === 'synthetic-backend' && attendanceRequests[1]?.source === 'synthetic-backend'
      && periodFilterMatchedFixture && attendanceRequests[1]?.elapsedMs >= 5_000;
    result = {
      runId, scenario: scenarioName, loginHttp200: login, dashboardHttp200: dashboard,
      attendanceRequestCount: attendanceRequests.length, attendanceHttpStatuses: attendanceStatuses, periodFilterPresent: Boolean(periodRequest), periodFilterMatchedFixture,
      injectedAttendance503, retryHttpSequence: retryScenario ? retryHttpSequence : null, attendanceSequences: attendanceRequests.map((item) => item.sequence),
      diagnosticLoadingHttpSequence: diagnosticLoadingScenario ? diagnosticLoadingHttpSequence : null,
      diagnosticScreenshotCaptured: diagnosticLoadingScenario ? Boolean(diagnosticScreenshotEvidence) : null,
      diagnosticAccessibilityNodeCount: diagnosticLoadingScenario ? diagnosticAccessibilityNodes?.length ?? null : null,
      xctestTotal: testSummary.total, xctestPassed: testSummary.passed, xctestFailed: testSummary.failed, xcodeExitCode: xcodeExit,
    };
    json('focal-assertions.json', result);
    const validAttendanceEvents = retryScenario
      ? attendanceRequests.length === 3 && retryHttpSequence && periodFilterMatchedFixture
      : diagnosticLoadingScenario
        ? attendanceRequests.length === 2 && diagnosticLoadingHttpSequence && periodFilterMatchedFixture && Boolean(diagnosticScreenshotEvidence) && diagnosticAccessibilityNodes !== null
        : false;
    if (!login || !dashboard || !validAttendanceEvents) throw new Error('Observed live events do not match the selected Attendance scenario.');
    stage = 'RESULTS_PERSISTED';
    json('terminal-state.json', { runId, state: 'COMPLETED', stage, xcodeExitCode: xcodeExit, assertions: result });
    terminalStatePersisted = true;
  } catch (failure) {
    error = redact(failure instanceof Error ? failure.message : 'Unknown runner failure.');
    if (!terminalStatePersisted && backend && (backend.exitCode !== null || backendSpawnErrorCode)) {
      await backendClosed;
      persistBackendFailure();
    }
    if (existsSync(evidence) && !terminalStatePersisted) {
      json('terminal-state.json', { runId, state: testStarted ? 'TEST_FAILED_OR_INCOMPLETE' : 'BLOCKED_BEFORE_TEST', stage, error });
      terminalStatePersisted = true;
    }
  } finally {
    let backendStopped = true;
    if (proxy?.listening) await new Promise((done) => proxy.close(done));
    if (backend && backend.exitCode === null) {
      backend.kill('SIGTERM');
      backendStopped = await new Promise((done) => { const timer = setTimeout(() => done(false), 6_000); backend.once('close', () => { clearTimeout(timer); done(true); }); });
    }
    const xctestrunTempCleanup = cleanupSecretXctestrunCopy();
    const xctestrunCleanupVerified = ['NOT_CREATED', 'REMOVED_VERIFIED'].includes(xctestrunTempCleanup);
    if (!xctestrunCleanupVerified && !error) {
      error = 'Credential-bearing xctestrun cleanup could not be verified.';
      stage = 'XCTESTRUN_TEMP_CLEANUP';
      json('terminal-state.json', { runId, state: 'CLEANUP_FAILED', stage, error });
    }
    let derivedDataState = 'NOT_CREATED';
    if (existsSync(derivedData)) {
      verifyOwnedDirectory(approvedBuildEvidence);
      verifyOwnedDirectory(derivedData);
      if (!xctestrunCleanupVerified) {
        derivedDataState = 'PRESERVED_APPROVED_BUILD_XCTESTRUN_CLEANUP_UNVERIFIED';
      } else {
        derivedDataState = 'PRESERVED_APPROVED_GENERIC_ARM64_BUILD';
      }
    }
    const postgresCleanup = exactCleanup();
    const cleanup = { runId, backendStopped, backendExitCode: backendProcessResult?.exitCode ?? null, backendSignal: backendProcessResult?.signal ?? null, proxyClosed: !proxy?.listening, xctestrunTemporaryCopy: xctestrunTempCleanup, derivedData: derivedDataState, executableSha256Persisted: Boolean(executableSha256 && existsSync(join(evidence, 'executable-provenance.json'))), postgres: postgresCleanup, finishedAt: new Date().toISOString() };
    if (existsSync(evidence)) {
      json('cleanup.json', cleanup);
      const manifest = {
        runId, task: 'LS-SP01-09 iOS Asistencia only', scenario: scenarioName, startedAt, finishedAt: new Date().toISOString(),
        state: preflightOnly ? 'PREFLIGHT_ONLY' : diagnoseBackendOnly && !error ? 'DIAGNOSTIC_READY' : error ? (testStarted ? 'TEST_FAILED_OR_INCOMPLETE' : 'BLOCKED_BEFORE_TEST') : 'COMPLETED',
        error, stage, backendProcess: backendProcessResult, backendSpawnErrorCode, lockedDependencies: isolatedDependency?.metadata ?? null, candidate: (() => { try { return candidateState(); } catch { return { status: 'UNAVAILABLE_AFTER_RUNNER_ERROR' }; } })(), deviceId, selector, testStarted, xcodeExitCode: xcodeExit, executableSha256,
        httpEventsSha256: existsSync(join(evidence, 'http-events.json')) ? fileSha(join(evidence, 'http-events.json')) : null,
        xctestrunInjectionSha256: existsSync(join(evidence, 'xctestrun-injection.json')) ? fileSha(join(evidence, 'xctestrun-injection.json')) : null,
        cleanup, prohibitedResources: [],
      };
      json('run-manifest.json', manifest);
      protectTree(evidence);
      if (preflightOnly && !error) process.stdout.write(`LS-SP01-09 iOS preflight complete; runId=${runId}; no services or tests started.\n`);
      if (diagnoseBackendOnly && !error) process.stdout.write(`LS-SP01-09 iOS Backend diagnostic complete; runId=${runId}; testStarted=false.\n`);
    }
  }
  if (error) {
    process.stderr.write(`LS-SP01-09 iOS blocked/failed; runId=${runId}; ${error}\n`);
    process.exitCode = 1;
  } else if (preflightOnly) {
    process.stdout.write(`LS-SP01-09 iOS preflight complete; runId=${runId}; no services or tests started.\n`);
  } else if (diagnoseBackendOnly) {
    process.stdout.write(`LS-SP01-09 iOS Backend diagnostic complete; runId=${runId}; testStarted=false.\n`);
  } else {
    process.stdout.write(`LS-SP01-09 iOS attendance focal complete; runId=${runId}; test result and cleanup verified.\n`);
  }
}

await main();

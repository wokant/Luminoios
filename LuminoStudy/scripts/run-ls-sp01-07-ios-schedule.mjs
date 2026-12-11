import { createHash, randomBytes, randomUUID, timingSafeEqual } from 'node:crypto';
import { spawn, spawnSync } from 'node:child_process';
import { chmodSync, existsSync, lstatSync, mkdirSync, mkdtempSync, readFileSync, readdirSync, realpathSync, renameSync, rmSync, writeFileSync } from 'node:fs';
import { createServer as createHttpsServer } from 'node:https';
import { createServer, request } from 'node:http';
import { createServer as createNetServer } from 'node:net';
import { basename, delimiter, dirname, join, relative, resolve, sep } from 'node:path';
import { tmpdir } from 'node:os';
import { fileURLToPath } from 'node:url';

const wireFormatOnly = process.argv.includes('--wire-format-only');
const diagnoseBackendOnly = wireFormatOnly || process.argv.includes('--diagnose-backend-only');
const offlineColdStartScenario = process.argv.includes('--offline-cold-start')
  || process.argv.includes('--authorized-offline-active-session');
const onlineFirstStartupScenario = process.argv.includes('--online-first-startup');
const offlineConnectivityRecoveryScenario = process.argv.includes('--offline-connectivity-recovery');
const physicalOfflineConnectivityScenario = process.argv.includes('--offline-physical-connectivity');
const physicalModuleFlags = process.argv.slice(2).filter((argument) => argument === '--physical-module' || argument.startsWith('--physical-module='));
const physicalModule = physicalModuleFlags[0]?.split('=')[1] ?? null;
const physicalModuleFixtures = new Map([
  ['dashboard', 'ls-sp01-07-schedule-fixture.mjs'],
  ['subjects', 'ls-sp01-07-schedule-fixture.mjs'],
  ['schedule', 'ls-sp01-07-schedule-fixture.mjs'],
  ['grades', 'ls-sp01-08-grades-fixture.mjs'],
  ['attendance', 'ls-sp01-09-attendance-fixture.mjs'],
]);
if (physicalModuleFlags.length && (physicalModuleFlags.length !== 1 || !physicalModuleFixtures.has(physicalModule)
  || physicalModuleFlags[0] !== `--physical-module=${physicalModule}` || !physicalOfflineConnectivityScenario
  || diagnoseBackendOnly || offlineColdStartScenario || onlineFirstStartupScenario || offlineConnectivityRecoveryScenario
  || process.argv.includes('--retry-empty'))) {
  throw new Error('Select exactly one physical recovery module with --offline-physical-connectivity --physical-module=dashboard|subjects|schedule|grades|attendance.');
}
const physicalScenario = physicalModule ? `${physicalModule}-real-physical-path-recovery` : 'subjects-schedule-real-physical-path-recovery';
const physicalTask = physicalModule ? 'LS-SP02 iOS ONLINE-FIRST physical module recovery' : 'LS-SP02-05 iOS encrypted Subjects/Schedule persistence';
const configuredPhysicalDeviceId = process.env.LUMINO_IOS_PHYSICAL_DEVICE_ID?.trim() || null;
const suppliedRunId = process.env.LUMINO_LS07_RUN_ID;
const runId = suppliedRunId ?? randomUUID().replaceAll('-', '');
if (!/^[a-f0-9]{32}$/.test(runId)) throw new Error('Run ID must be 32 lowercase hexadecimal characters.');
const iosRoot = resolve(dirname(fileURLToPath(import.meta.url)), '..');
const candidateRoot = resolve(iosRoot, '..');
const backendRoot = '/Users/leomendez/Documents/Wokant/LuminoWeb/backend';
const backendRepo = '/Users/leomendez/Documents/Wokant/LuminoWeb';
const backendTsConfig = join(backendRoot, 'tsconfig.json');
const backendTsNodeRegister = join(backendRoot, 'node_modules/ts-node/register/index.js');
const backendTsNodeTranspileOnly = true;
const testFile = join(iosRoot, 'LuminoStudyUITests/LuminoStudyUITests.swift');
const fixtureScript = join(iosRoot, 'scripts/test-support', physicalModuleFixtures.get(physicalModule) ?? 'ls-sp01-07-schedule-fixture.mjs');
const backendEntrypoint = join(iosRoot, 'scripts/test-support/ls-sp01-07-backend-entrypoint.ts');
const xcodeProject = join(iosRoot, 'LuminoStudy.xcodeproj');
const sharedScheme = join(xcodeProject, 'xcshareddata/xcschemes/LuminoStudy.xcscheme');
const deviceId = physicalOfflineConnectivityScenario ? configuredPhysicalDeviceId : '968274C2-91EC-461B-94BD-5837A9F77CE1';
const physicalBridgeInterface = 'en0';
let physicalBridgeAddress = null;
let physicalBridgeSubnet = null;
let physicalBridgePeer = null;
const retryEmptyScenario = process.argv.includes('--retry-empty');
const selector = onlineFirstStartupScenario
  ? 'LuminoStudyUITests/LuminoStudyUITests/testLiveStudentOfflineColdStartRequiresOnlineValidation'
  : offlineColdStartScenario
  ? 'LuminoStudyUITests/LuminoStudyUITests/testLiveSubjectsAndScheduleAreAvailableDuringAuthorizedOfflineSession'
  : physicalOfflineConnectivityScenario
  ? 'LuminoStudyUITests/LuminoStudyUITests/testLiveSubjectsAndScheduleAreAvailableDuringAuthorizedOfflineSession'
  : offlineConnectivityRecoveryScenario
  ? 'LuminoStudyUITests/LuminoStudyUITests/testSubjectsScheduleRefreshAfterRealSimulatorWiFiRecovery'
  : retryEmptyScenario
  ? 'LuminoStudyUITests/LuminoStudyUITests/testScheduleInterfaceMatrixAndLiveRetryToEmptyState'
  : 'LuminoStudyUITests/LuminoStudyUITests/testLiveStudentScheduleScreenUsesRealMobileSessionAndCapturesEvidence';
const evidenceBase = '/Users/leomendez/Documents/Wokant/Lumino Docs/Evidence/Sprint02/iOS/LS-SP02-05';
const evidence = join(evidenceBase, runId);
const derivedData = join(evidence, 'DerivedData');
const xcresult = join(evidence, 'schedule-ui-tests.xcresult');
const attachments = join(evidence, 'attachments');
const backendReadyFile = join(evidence, 'backend-loopback-ready.json');
const backendDiagnosticFile = join(evidence, 'backend-bootstrap-diagnostic.json');
const bridgeTempParent = '/private/tmp';
const approvedBridgeOpenSSLPath = '/opt/homebrew/bin/openssl';
const image = 'postgres:16-alpine';
const containerName = `lumino-ls07-ios-${runId.slice(0, 16)}`;
const database = `lumino_ls07_${runId.slice(0, 16)}`;
const dbPassword = randomBytes(32).toString('base64url');
const jwtSecret = randomBytes(48).toString('base64url');
const excludedPorts = new Set([3213, 3214, 3215]);
const labels = { 'com.lumino.ls07.run': runId, 'com.lumino.ls07.database': database };
const startedAt = new Date().toISOString();
const preflightOnly = process.argv.includes('--preflight-only');
const events = [];
const physicalModuleBoundaries = { offlineInstruction: null, restoreInstruction: null, uiRecovered: null };
const offlineDiagnosticEvents = [];
const offlineDiagnosticFields = {
  grant_receipt_verified: ['valid', 'expectedScope'],
  snapshot_save_result: ['processLeaseEnabled', 'contextMatches', 'expectedScope', 'saveSucceeded'],
  snapshot_read_result: ['scopeMatched', 'authorized', 'decryptionSucceeded'],
  snapshot_payload_decode: ['payloadDecoded'],
  subjects_request_returned: ['requestCancelled', 'generationCurrent'],
  subjects_view_model_outcome: ['requestReturned', 'requestCancelled', 'requestFailed', 'generationCurrent', 'stateApplied'],
};
function parseOfflineDiagnosticBody(body) {
  if (!Buffer.isBuffer(body) || body.length === 0 || body.length > 1024) return null;
  let message;
  try { message = JSON.parse(body.toString('utf8')); } catch { return null; }
  const event = typeof message?.event === 'string' ? message.event : '';
  const requiredFields = offlineDiagnosticFields[event];
  const fields = message?.fields;
  const fieldNames = fields && typeof fields === 'object' && !Array.isArray(fields) ? Object.keys(fields).sort() : [];
  const expectedFieldNames = requiredFields ? [...requiredFields].sort() : [];
  const valid = requiredFields !== undefined
    && JSON.stringify(fieldNames) === JSON.stringify(expectedFieldNames)
    && Object.values(fields).every((value) => typeof value === 'boolean')
    && message && typeof message === 'object' && !Array.isArray(message)
    && Object.keys(message).sort().join(',') === 'event,fields';
  return valid ? { event, fields } : null;
}
const bridgeTransportEvents = [];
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
let injectedScheduleFailure = false;
let proxyAvailable = true;
let bridgeSecret = null;
let bridgeCaBase64 = null;
let bridgeTempDirectory = null;
let bridgeKeyPath = null;
let bridgeCertificatePath = null;
let bridgeCaPath = null;
let bridgeExtensionPath = null;
let bridgeCleanup = 'NOT_CREATED';
let bridgeTlsStep = 'NOT_STARTED';
let bridgeOpenSSLBinary = null;
const physicalDeviceChecks = [];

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
  for (const secret of [dbPassword, jwtSecret, fixture?.email, fixture?.password, bridgeSecret, bridgeCaBase64].filter(Boolean)) result = result.split(secret).join('[SYNTHETIC SECRET REDACTED]');
  if (physicalOfflineConnectivityScenario) {
    result = result.split(deviceId).join('[DEVICE IDENTIFIER REDACTED]')
      .replace(/https?:\/\/(?:\d{1,3}\.){3}\d{1,3}:\d+/gi, '[PRIVATE TEST BRIDGE]');
    if (physicalBridgeAddress) result = result.split(physicalBridgeAddress).join('[PRIVATE BRIDGE ADDRESS REDACTED]');
    if (physicalBridgePeer) result = result.split(physicalBridgePeer).join('[DEVICE ADDRESS REDACTED]');
  }
  result = result.replace(/https:\/\/\[[0-9a-f:]+\]:\d+/gi, '[EPHEMERAL HTTPS BRIDGE]');
  return result.replace(/^.*Type\s+'[^']*'\s+into.*(?:loginEmailField|loginPasswordField).*$/gim, '[LOGIN INPUT ACTION REDACTED]')
    .replace(/\bLUMINO_MOBILE_TEST_PASSWORD\s*[=:]\s*[^\s,;]+/gi, 'LUMINO_MOBILE_TEST_PASSWORD=[REDACTED]')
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
  if (result.error || (options.check !== false && result.status !== 0)) {
    const exit = result.status ?? result.error?.code ?? 'unknown';
    if (name === 'openssl' || name === bridgeOpenSSLBinary) {
      const safeArguments = args.map((value) => {
        const argument = String(value);
        if (physicalBridgeAddress && argument.includes(physicalBridgeAddress)) return argument.replaceAll(physicalBridgeAddress, '[PRIVATE ADDRESS]');
        if (bridgeTempDirectory && argument.startsWith(bridgeTempDirectory)) return `[TEMPORARY TLS FILE]/${basename(argument)}`;
        if (/^0x[a-f0-9]+$/i.test(argument)) return '[EPHEMERAL SERIAL]';
        return argument;
      });
      const detail = redact(result.stderr ?? result.error?.message ?? '')
        .replace(/\b(?:10|172|192)\.\d{1,3}\.\d{1,3}\.\d{1,3}\b/g, '[PRIVATE ADDRESS]')
        .replace(/\/private\/tmp\/lumino-sp02-05-bridge-[^/\s]+/g, '[TEMPORARY TLS MATERIAL]')
        .trim().slice(0, 400);
      throw new Error(`openssl failed at ${bridgeTlsStep} (exit ${exit}); args=${safeArguments.join(' ')}${detail ? `; diagnostic=${detail}` : '.'}`);
    }
    throw new Error(`${name} failed (exit ${exit}).`);
  }
  return { status: result.status, stdout: result.stdout ?? '', stderr: result.stderr ?? '', signal: result.signal ?? null };
}
function safeEnv(extra = {}) {
  const allowed = ['PATH', 'HOME', 'TMPDIR', 'LANG', 'LC_ALL', 'DEVELOPER_DIR'];
  const env = Object.fromEntries(allowed.filter((key) => process.env[key] !== undefined).map((key) => [key, process.env[key]]));
  env.PATH = [dirname(process.execPath), ...(env.PATH ?? '').split(delimiter).filter((entry) => entry && entry !== dirname(process.execPath))].join(delimiter);
  return { ...env, ...extra };
}
function explicitDeviceLockState(value) {
  const states = new Set();
  const visit = (item) => {
    if (!item || typeof item !== 'object') return;
    for (const [key, entry] of Object.entries(item)) {
      const name = key.toLowerCase().replace(/[^a-z]/g, '');
      if (name === 'islocked' && typeof entry === 'boolean') states.add(entry ? 'LOCKED' : 'UNLOCKED');
      else if (name === 'isunlocked' && typeof entry === 'boolean') states.add(entry ? 'UNLOCKED' : 'LOCKED');
      else if (['lockstate', 'devicelockstate', 'deviceislocked'].includes(name) && typeof entry === 'string') {
        const normalized = entry.trim().toLowerCase();
        if (normalized === 'locked') states.add('LOCKED');
        else if (normalized === 'unlocked') states.add('UNLOCKED');
      }
      visit(entry);
    }
  };
  visit(value);
  return states.size === 1 ? [...states][0] : 'UNKNOWN';
}
function verifyPhysicalDeviceReadiness(phase) {
  if (!physicalOfflineConnectivityScenario) return null;
  if (!configuredPhysicalDeviceId || !/^[0-9A-Fa-f-]{20,40}$/.test(configuredPhysicalDeviceId)) {
    throw new Error('Set LUMINO_IOS_PHYSICAL_DEVICE_ID to the Owner-authorized physical iPhone UDID; no services or bridge will start.');
  }
  let xcodeDevice = null;
  let lockState = 'UNKNOWN';
  let devicectlQuerySucceeded = false;
  try {
    const listing = JSON.parse(command('xcrun', ['xcdevice', 'list'], { timeout: 20_000 }).stdout);
    xcodeDevice = Array.isArray(listing) ? listing.find((device) => device.identifier === deviceId) ?? null : null;
    const details = command('xcrun', ['devicectl', 'device', 'info', 'lockState', '--device', deviceId, '--timeout', '10', '--json-output', '-'], { check: false, timeout: 15_000 });
    if (details.status === 0) {
      try {
        lockState = explicitDeviceLockState(JSON.parse(details.stdout));
        devicectlQuerySucceeded = true;
      } catch {
        lockState = 'UNKNOWN';
      }
    }
  } catch {
    xcodeDevice = null;
  }
  const xcodeAvailable = xcodeDevice?.available === true && xcodeDevice?.simulator === false
    && xcodeDevice?.platform === 'com.apple.platform.iphoneos';
  const ownerConfirmedUnlocked = process.env.LUMINO_PHYSICAL_DEVICE_OWNER_CONFIRMED_UNLOCKED === '1';
  const permitted = xcodeAvailable && lockState !== 'LOCKED'
    && (lockState === 'UNLOCKED' || ownerConfirmedUnlocked);
  const check = {
    phase,
    checkedAt: new Date().toISOString(),
    xcodeDeviceListed: xcodeDevice !== null,
    xcodeAvailable,
    physicalIPhone: xcodeDevice?.simulator === false && xcodeDevice?.platform === 'com.apple.platform.iphoneos',
    lockState,
    devicectlQuerySucceeded,
    ownerConfirmedUnlocked,
    permitted,
  };
  physicalDeviceChecks.push(check);
  if (existsSync(evidence)) json('device-lock-preflight.json', { runId, checks: physicalDeviceChecks });
  if (!xcodeAvailable) throw new Error(`The authorized physical iPhone is not currently available to Xcode at ${phase}; no backend, database, or bridge will start.`);
  if (lockState === 'LOCKED') throw new Error(`Xcode reports the authorized iPhone is locked at ${phase}; unlock it manually. Automatic unlocking is not attempted.`);
  if (lockState === 'UNKNOWN' && !ownerConfirmedUnlocked) throw new Error(`Xcode does not expose the iPhone lock state at ${phase}; unlock it and confirm to the Owner before continuing. No backend, database, or bridge will start.`);
  return check;
}
function git(args) { return command('git', args, { cwd: candidateRoot }).stdout.trim(); }
function candidateState() {
  const status = command('git', ['status', '--porcelain=v1', '--untracked-files=all'], { cwd: candidateRoot }).stdout.replace(/\r?\n$/, '');
  const allowed = new Set([
    'LuminoStudy/scripts/run-ls-sp01-08-ios-grades.mjs',
    'LuminoStudy/scripts/run-ls-sp02-08-ios-attendance.mjs',
    'LuminoStudy/LuminoStudyUITests/LuminoStudyUITests.swift',
    'LuminoStudy/scripts/run-ls-sp01-07-ios-schedule.mjs',
    'LuminoStudy/LuminoStudy/Networking/HTTP/HTTPClient.swift',
    'LuminoStudy/scripts/test-support/ls-sp01-07-schedule-fixture.mjs',
    'LuminoStudy/scripts/test-support/ls-sp01-07-backend-entrypoint.ts',
    'LuminoStudy/LuminoStudy.xcodeproj/xcshareddata/xcschemes/LuminoStudy.xcscheme',
    'LuminoStudy/LuminoStudy/Data/OfflinePersistence/EncryptedOfflineSnapshotStore.swift',
    'LuminoStudy/LuminoStudy/Data/OfflinePersistence/OfflinePersistenceFactory.swift',
    'LuminoStudy/LuminoStudy/Data/OfflinePersistence/OfflinePersistenceRuntime.swift',
    'LuminoStudy/LuminoStudy/Data/OfflinePersistence/OfflineSubjectsScheduleCodec.swift',
    'LuminoStudy/LuminoStudy/Domain/OfflinePersistence/OfflinePersistenceTypes.swift',
    'LuminoStudy/LuminoStudyTests/OfflinePersistenceTests.swift',
    'LuminoStudy/LuminoStudyTests/StudentDashboardTests.swift',
    'LuminoStudy/LuminoStudy/Data/Authentication/PortalContextPreferenceStore.swift',
    'LuminoStudy/LuminoStudy/Domain/StudentDashboard/StudentDashboard.swift',
    'LuminoStudy/LuminoStudy/Data/StudentDashboard/StudentDashboardRemoteRepository.swift',
    'LuminoStudy/LuminoStudy/Features/StudentDashboard/StudentDashboardViewModel.swift',
    'LuminoStudy/LuminoStudy/Features/Navigation/AppRouter.swift',
    'LuminoStudy/LuminoStudy/Features/Portals/PortalShellView.swift',
    'LuminoStudy/LuminoStudy/Features/Login/LoginViewModel.swift',
    'LuminoStudy/LuminoStudy/Features/Login/LoginView.swift',
    'LuminoStudy/LuminoStudy/Features/Portals/PortalShellView.swift',
    'LuminoStudy/LuminoStudy/Data/OfflinePersistence/OfflineGrantVerifier.swift',
    'LuminoStudy/LuminoStudy/Data/Authentication/PendingMobileLogoutConnectivityMonitor.swift',
    'LuminoStudy/LuminoStudyTests/OnlineFirstPolicyTests.swift',
    'LuminoStudy/LuminoStudy/ContentView.swift',
    'LuminoStudy/LuminoStudy/Features/StudentDashboard/StudentDashboardView.swift',
    'LuminoStudy/LuminoStudy/Features/StudentDashboard/StudentDashboardViewModel.swift',
    'LuminoStudy/LuminoStudy/App/MobileAppDependencies.swift',
    'LuminoStudy/LuminoStudy/Data/OfflinePersistence/OfflineGrantReceiptSource.swift',
    'LuminoStudy/LuminoStudy/Data/OfflinePersistence/UITestOfflineGrantReceiptSource.swift',
    'LuminoStudy/LuminoStudy/Localization/Localizable.xcstrings',
    'LuminoStudy/LuminoStudy/Data/OfflinePersistence/EncryptedOfflineSnapshotStore.swift',
    'LuminoStudy/LuminoStudy/Data/OfflinePersistence/OfflinePersistenceRuntime.swift',
    'LuminoStudy/LuminoStudy/Data/OfflinePersistence/UITestOfflineGrantReceiptSource.swift',
    'LuminoStudy/LuminoStudy/Domain/OfflinePersistence/OfflinePersistenceTypes.swift',
    'LuminoStudy/LuminoStudyTests/OfflinePersistenceTests.swift',
    'LuminoStudy/LuminoStudyTests/PortalContextTests.swift',
    'LuminoStudy/LuminoStudy/Features/Navigation/AppRouter.swift',
    'LuminoStudy/LuminoStudy/Features/StudentDashboard/StudentDashboardView.swift',
    'LuminoStudy/LuminoStudy/Data/OfflinePersistence/OfflineGrantVerifier.swift',
    'LuminoStudy/LuminoStudy/Data/Authentication/PendingMobileLogoutConnectivityMonitor.swift',
    'LuminoStudy/LuminoStudy/Features/Login/LoginView.swift',
    'LuminoStudy/LuminoStudy/Features/Portals/PortalShellView.swift',
    'LuminoStudy/LuminoStudy/LuminoStudyApp.swift',
    'LuminoStudy/LuminoStudyTests/OnlineFirstPolicyTests.swift',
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
function ipv4ToInteger(address) {
  const octets = address.split('.').map(Number);
  if (octets.length !== 4 || octets.some((octet) => !Number.isInteger(octet) || octet < 0 || octet > 255)) return null;
  return (((octets[0] << 24) >>> 0) + (octets[1] << 16) + (octets[2] << 8) + octets[3]) >>> 0;
}
function isPrivateIPv4(address) {
  const octets = address.split('.').map(Number);
  return octets.length === 4 && (octets[0] === 10
    || (octets[0] === 172 && octets[1] >= 16 && octets[1] <= 31)
    || (octets[0] === 192 && octets[1] === 168));
}
function verifyPrivateWiFiInterface() {
  const hardwarePorts = command('networksetup', ['-listallhardwareports']).stdout;
  const isWiFiDevice = hardwarePorts.split(/\r?\n\r?\n/).some((block) =>
    /Hardware Port:\s*Wi-Fi/i.test(block) && new RegExp(`\\bDevice:\\s*${physicalBridgeInterface}\\b`).test(block));
  if (!isWiFiDevice) throw new Error('The configured interface is not the active Wi-Fi hardware port; no listener was opened.');
  const interfaceOutput = command('ifconfig', [physicalBridgeInterface]).stdout;
  const address = interfaceOutput.match(/inet\s+((?:\d{1,3}\.){3}\d{1,3})\s+netmask\s+(0x[0-9a-f]+)/i);
  const active = /\bstatus:\s+active\b/i.test(interfaceOutput);
  if (!address || !active || !isPrivateIPv4(address[1])) throw new Error('The expected active private Wi-Fi interface is unavailable; no listener was opened.');
  const hostInteger = ipv4ToInteger(address[1]);
  const maskInteger = Number.parseInt(address[2].slice(2), 16) >>> 0;
  const invertedMask = (~maskInteger) >>> 0;
  if (hostInteger === null || maskInteger === 0 || ((invertedMask & ((invertedMask + 1) >>> 0)) >>> 0) !== 0) {
    throw new Error('The private Wi-Fi netmask is invalid or non-contiguous; no listener was opened.');
  }
  const prefix = maskInteger.toString(2).replace(/0/g, '').length;
  physicalBridgeAddress = address[1];
  physicalBridgeSubnet = { network: (hostInteger & maskInteger) >>> 0, mask: maskInteger, prefix };
  return { interface: physicalBridgeInterface, privateAddressVerified: true, subnetVerified: true };
}
function peerIsInPrivateSubnet(address) {
  const peerInteger = ipv4ToInteger(address);
  return peerInteger !== null && physicalBridgeSubnet !== null
    && ((peerInteger & physicalBridgeSubnet.mask) >>> 0) === physicalBridgeSubnet.network;
}
function createPhysicalBridgeTLS() {
  if (!physicalOfflineConnectivityScenario) throw new Error('TLS bridge is restricted to the physical connectivity scenario.');
  verifyPrivateWiFiInterface();
  const canonicalParent = realpathSync(bridgeTempParent);
  if (canonicalParent !== bridgeTempParent) throw new Error('The private temporary parent failed its realpath guard.');
  bridgeTempDirectory = mkdtempSync(join(bridgeTempParent, `lumino-sp02-05-bridge-${runId}-`));
  chmodSync(bridgeTempDirectory, 0o700);
  verifyOwnedDirectory(bridgeTempDirectory);
  if ((lstatSync(bridgeTempDirectory).mode & 0o777) !== 0o700) throw new Error('The bridge certificate directory must be mode 0700.');
  bridgeKeyPath = join(bridgeTempDirectory, 'server.key');
  bridgeCertificatePath = join(bridgeTempDirectory, 'server.crt');
  bridgeCaPath = join(bridgeTempDirectory, 'ca.crt');
  bridgeExtensionPath = join(bridgeTempDirectory, 'server.ext');
  const caKeyPath = join(bridgeTempDirectory, 'ca.key');
  const csrPath = join(bridgeTempDirectory, 'server.csr');
  const serial = `0x${randomBytes(16).toString('hex')}`;
  bridgeTlsStep = 'CA_KEY_GENERATION';
  command(bridgeOpenSSLBinary, ['ecparam', '-name', 'prime256v1', '-genkey', '-noout', '-out', caKeyPath]);
  bridgeTlsStep = 'CA_CERTIFICATE_GENERATION';
  command(bridgeOpenSSLBinary, ['req', '-new', '-x509', '-key', caKeyPath, '-sha256', '-days', '1', '-out', bridgeCaPath,
    '-subj', '/CN=Lumino ephemeral UI test CA', '-addext', 'basicConstraints=critical,CA:TRUE',
    '-addext', 'keyUsage=critical,keyCertSign,cRLSign']);
  bridgeTlsStep = 'SERVER_KEY_GENERATION';
  command(bridgeOpenSSLBinary, ['ecparam', '-name', 'prime256v1', '-genkey', '-noout', '-out', bridgeKeyPath]);
  bridgeTlsStep = 'SERVER_CSR_GENERATION';
  command(bridgeOpenSSLBinary, ['req', '-new', '-key', bridgeKeyPath, '-out', csrPath, '-subj', `/CN=${physicalBridgeAddress}`]);
  writeFileSync(bridgeExtensionPath, `basicConstraints=critical,CA:FALSE\nkeyUsage=critical,digitalSignature,keyEncipherment\nextendedKeyUsage=serverAuth\nsubjectAltName=IP:${physicalBridgeAddress}\n`, { encoding: 'utf8', flag: 'wx', mode: 0o600 });
  chmodSync(bridgeExtensionPath, 0o600);
  bridgeTlsStep = 'SERVER_CERTIFICATE_SIGNING';
  command(bridgeOpenSSLBinary, ['x509', '-req', '-in', csrPath, '-CA', bridgeCaPath, '-CAkey', caKeyPath, '-set_serial', serial,
    '-days', '1', '-sha256', '-out', bridgeCertificatePath, '-extfile', bridgeExtensionPath]);
  bridgeTlsStep = 'SERVER_CERTIFICATE_VERIFICATION';
  const verification = command(bridgeOpenSSLBinary, ['verify', '-purpose', 'sslserver', '-CAfile', bridgeCaPath, '-verify_ip', physicalBridgeAddress, bridgeCertificatePath]);
  if (!verification.stdout.includes(': OK')) throw new Error('The ephemeral certificate failed CA/IP SAN verification.');
  for (const path of [caKeyPath, bridgeKeyPath, bridgeCertificatePath, bridgeCaPath, bridgeExtensionPath, csrPath]) chmodSync(path, 0o600);
  bridgeSecret = randomBytes(32).toString('base64url');
  bridgeCaBase64 = readFileSync(bridgeCaPath).toString('base64');
}
function cleanupPhysicalBridgeTLS() {
  if (!bridgeTempDirectory) return 'NOT_CREATED';
  try {
    verifyOwnedDirectory(bridgeTempDirectory);
    const expectedPrefix = `lumino-sp02-05-bridge-${runId}-`;
    if (dirname(bridgeTempDirectory) !== bridgeTempParent || !basename(bridgeTempDirectory).startsWith(expectedPrefix)) return 'PRESERVED_PATH_MISMATCH';
    rmSync(bridgeTempDirectory, { recursive: true });
    return existsSync(bridgeTempDirectory) ? 'REMOVE_NOT_VERIFIED' : 'REMOVED_VERIFIED';
  } catch {
    return 'CLEANUP_VERIFICATION_FAILED';
  } finally {
    bridgeSecret = null;
    bridgeCaBase64 = null;
  }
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
function verifyIsolatedNodemailer() {
  const suppliedPath = process.env.LUMINO_LS07_ISOLATED_NODE_MODULES;
  const suppliedManifest = process.env.LUMINO_LS07_DEPENDENCY_MANIFEST;
  if (!suppliedPath || !suppliedManifest) throw new Error('An isolated, lockfile-verified nodemailer installation is required for the synthetic Backend.');
  const nodeModulesPath = resolve(suppliedPath);
  const tempRoot = dirname(nodeModulesPath);
  const tempRootReal = realpathSync('/private/tmp');
  if (basename(nodeModulesPath) !== 'node_modules' || realpathSync(nodeModulesPath) !== nodeModulesPath
    || realpathSync(tempRoot) !== tempRoot || !/^lumino-ls07-nodemailer\.[A-Za-z0-9]+$/.test(basename(tempRoot))
    || !tempRoot.startsWith(`${tempRootReal}/`)) {
    throw new Error('The isolated dependency directory is outside its approved temporary root.');
  }
  verifyOwnedDirectory(tempRoot);
  verifyOwnedDirectory(nodeModulesPath);
  if ((lstatSync(tempRoot).mode & 0o777) !== 0o700) throw new Error('The isolated dependency root must be private to this user.');

  const packagePath = join(nodeModulesPath, 'nodemailer');
  const restoreManifestPath = resolve(suppliedManifest);
  const evidenceRoot = realpathSync(evidenceBase);
  if (!restoreManifestPath.startsWith(`${evidenceRoot}/`) || realpathSync(restoreManifestPath) !== restoreManifestPath) {
    throw new Error('The dependency restoration manifest is outside the approved evidence root.');
  }
  const manifestStat = lstatSync(restoreManifestPath);
  if (manifestStat.isSymbolicLink() || !manifestStat.isFile() || manifestStat.uid !== process.getuid()
    || (manifestStat.mode & 0o777) !== 0o600) throw new Error('The dependency restoration manifest failed privacy/ownership verification.');
  verifyOwnedDirectory(packagePath);

  const packageJsonPath = join(backendRoot, 'package.json');
  const packageLockPath = join(backendRoot, 'package-lock.json');
  const packageJson = JSON.parse(readFileSync(packageJsonPath, 'utf8'));
  const packageLock = JSON.parse(readFileSync(packageLockPath, 'utf8'));
  const locked = packageLock.packages?.['node_modules/nodemailer'];
  const declaredVersion = packageJson.dependencies?.nodemailer;
  if (declaredVersion !== '10.6.1' || locked?.version !== declaredVersion
    || locked?.resolved !== 'https://registry.npmjs.org/nodemailer/-/nodemailer-10.6.1.tgz'
    || typeof locked?.integrity !== 'string' || !locked.integrity.startsWith('sha512-')) {
    throw new Error('The current Backend manifests do not match the approved nodemailer lock entry.');
  }

  const restoreManifest = JSON.parse(readFileSync(restoreManifestPath, 'utf8'));
  const packageMetadata = JSON.parse(readFileSync(join(packagePath, 'package.json'), 'utf8'));
  const installedTree = treeHash(packagePath);
  if (installedTree.entries.some((entry) => entry.type === 'symlink')) throw new Error('Symlinks are not allowed in the isolated dependency package.');
  const packageJsonSha256 = fileSha(packageJsonPath);
  const packageLockSha256 = fileSha(packageLockPath);
  if (packageMetadata.name !== 'nodemailer' || packageMetadata.version !== declaredVersion
    || restoreManifest.package !== 'nodemailer' || restoreManifest.version !== declaredVersion
    || !/^npm \d+\.\d+\.\d+$/.test(restoreManifest.packageManager ?? '') || restoreManifest.npmExitCode !== 0
    || restoreManifest.ignoreScripts !== true || restoreManifest.projectManifestsModified !== false
    || !Array.isArray(restoreManifest.runtimeDependencies) || restoreManifest.runtimeDependencies.length !== 0
    || restoreManifest.packageJsonSha256 !== packageJsonSha256
    || restoreManifest.packageLockSha256 !== packageLockSha256
    || restoreManifest.resolved !== locked.resolved || restoreManifest.lockfileIntegrity !== locked.integrity
    || restoreManifest.downloadedTarballIntegrity !== locked.integrity
    || restoreManifest.installedPackageJsonSha256 !== fileSha(join(packagePath, 'package.json'))
    || restoreManifest.installedPackageTreeSha256 !== installedTree.sha256
    || restoreManifest.isolatedNodeModules !== nodeModulesPath) {
    throw new Error('The isolated nodemailer installation does not match its verified lockfile restoration.');
  }
  return {
    nodeModulesPath,
    manifestPath: restoreManifestPath,
    metadata: {
      package: 'nodemailer', packageVersion: declaredVersion, packageManager: 'npm',
      packageJsonSha256, packageLockSha256, lockfileResolved: locked.resolved,
      lockfileIntegrity: locked.integrity, downloadedTarballIntegrity: restoreManifest.downloadedTarballIntegrity,
      installedPackageJsonSha256: restoreManifest.installedPackageJsonSha256,
      installedPackageTreeSha256: installedTree.sha256, isolated: true, ignoreScripts: true,
      npmExitCode: restoreManifest.npmExitCode, manifestSha256: fileSha(restoreManifestPath),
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
function requestJSON(path, method, body, headers = {}) {
  const serialized = body === null ? null : JSON.stringify(body);
  return new Promise((resolveRequest, rejectRequest) => {
    const requestHeaders = { accept: 'application/json', ...headers };
    if (serialized !== null) requestHeaders['content-type'] = 'application/json';
    if (serialized !== null) requestHeaders['content-length'] = Buffer.byteLength(serialized);
    const req = request({ hostname: '127.0.0.1', port: apiPort, path: `/api/v1/${path}`, method, headers: requestHeaders, timeout: 8_000 }, (res) => {
      const chunks = [];
      let bytes = 0;
      res.on('data', (chunk) => {
        bytes += chunk.length;
        if (bytes > 1_048_576) { req.destroy(); rejectRequest(new Error('Synthetic response exceeded diagnostic size bound.')); return; }
        chunks.push(chunk);
      });
      res.once('end', () => {
        try {
          const text = Buffer.concat(chunks).toString('utf8');
          resolveRequest({ status: res.statusCode ?? 0, json: text ? JSON.parse(text) : null });
        } catch { rejectRequest(new Error('Synthetic response was not valid JSON.')); }
      });
    });
    req.once('error', () => rejectRequest(new Error('Synthetic Backend diagnostic request failed.')));
    req.once('timeout', () => req.destroy(new Error('Synthetic Backend diagnostic request timed out.')));
    if (serialized !== null) req.write(serialized);
    req.end();
  });
}
async function captureScheduleWireFormat() {
  stage = 'WIRE_DIAGNOSTIC_LOGIN';
  const login = await requestJSON('auth/mobile/login', 'POST', { email: fixture.email, password: fixture.password });
  if (login.status !== 200 || typeof login.json?.accessToken !== 'string') throw new Error('Synthetic mobile login did not return HTTP 200 with an access token.');
  const token = login.json.accessToken;
  stage = 'WIRE_DIAGNOSTIC_CONTEXT';
  const me = await requestJSON('auth/me', 'GET', null, { authorization: `Bearer ${token}` });
  if (me.status !== 200 || !Array.isArray(me.json?.memberships)) throw new Error('Synthetic /auth/me did not resolve a membership.');
  const schoolId = me.json.memberships[0]?.schoolId;
  if (typeof schoolId !== 'string' || !schoolId) throw new Error('Synthetic /auth/me did not resolve an institution identifier.');
  stage = 'WIRE_DIAGNOSTIC_SCHEDULE';
  const schedule = await requestJSON('student-portal/schedule', 'GET', null, {
    authorization: `Bearer ${token}`,
    'x-school-id': schoolId,
  });
  if (schedule.status !== 200 || !Array.isArray(schedule.json)) throw new Error('Synthetic Schedule endpoint did not return HTTP 200 with an array.');
  const summarizeTime = (value) => {
    if (typeof value !== 'string') return { type: typeof value, format: 'NOT_A_STRING', civilTime: null };
    const match = value.match(/^1970-01-01T((?:[01]\d|2[0-3]):[0-5]\d:[0-5]\d)(?:\.(\d{1,9}))?Z$/);
    if (match) return { type: 'string', format: 'ISO_UTC_SQL_TIME_ANCHOR', fractionDigits: match[2]?.length ?? 0, fractionIsZero: match[2] === '000', civilTime: match[1] };
    if (/^[0-2]\d:[0-5]\d$/.test(value)) return { type: 'string', format: 'HH_MM', civilTime: `${value}:00` };
    if (/^[0-2]\d:[0-5]\d:[0-5]\d$/.test(value)) return { type: 'string', format: 'HH_MM_SS', civilTime: value };
    return { type: 'string', format: 'UNSUPPORTED_STRING', civilTime: null };
  };
  const rows = schedule.json.map((row) => ({
    dayOfWeek: Number.isInteger(row?.dayOfWeek) ? row.dayOfWeek : null,
    startsAt: summarizeTime(row?.startsAt),
    endsAt: summarizeTime(row?.endsAt),
  }));
  json('schedule-wire-format.json', {
    runId,
    classification: 'DIAGNOSTIC_ONLY_NOT_ACCEPTANCE_PASS',
    source: 'run-owned synthetic Backend via real HTTP endpoint',
    route: 'GET /api/v1/student-portal/schedule',
    statuses: { login: login.status, authMe: me.status, schedule: schedule.status },
    rowCount: rows.length,
    rows,
    rawResponsePersisted: false,
    credentialsPersisted: false,
    tokensPersisted: false,
    identifiersPersisted: false,
  });
  stage = 'WIRE_DIAGNOSTIC_COMPLETE';
}
async function preflight() {
  verifyOwnedDirectory(candidateRoot);
  verifyOwnedDirectory(iosRoot);
  verifyOwnedDirectory(evidenceBase);
  if ((lstatSync(evidenceBase).mode & 0o777) !== 0o700) throw new Error('Central evidence root must already have mode 0700.');
  if (existsSync(evidence)) {
    verifyOwnedDirectory(evidence);
    if ((lstatSync(evidence).mode & 0o777) !== 0o700) throw new Error('Precreated run evidence directory must have mode 0700.');
    const existingNames = readdirSync(evidence).sort();
    const allowedNames = wireFormatOnly ? ['dependency-restoration-manifest.json'] : [];
    if (JSON.stringify(existingNames) !== JSON.stringify(allowedNames)) throw new Error('Precreated run evidence directory contains unexpected files.');
  } else {
    mkdirSync(evidence, { mode: 0o700 });
  }
  verifyOwnedDirectory(evidence);
  chmodSync(evidence, 0o700);
  contained(evidence, evidenceBase);
  if (physicalOfflineConnectivityScenario) {
    stage = 'DEVICE_LOCK_PREFLIGHT';
    verifyPhysicalDeviceReadiness('before_backend_postgres_and_bridge');
  }
  const source = readFileSync(testFile, 'utf8');
  const schemeSource = readFileSync(sharedScheme, 'utf8');
  const testActionSource = schemeSource.match(/<TestAction\b[\s\S]*?<\/TestAction>/)?.[0] ?? '';
  const schemeContainsUiTests = testActionSource.includes('LuminoStudyUITests.xctest')
    && testActionSource.includes('BlueprintName="LuminoStudyUITests"');
  const schemeContainsCredentialVariables = /<EnvironmentVariable\b[^>]*key="LUMINO_MOBILE_TEST_(?:BASE_URL|EMAIL|PASSWORD)"/.test(testActionSource);
  if (!schemeContainsUiTests || schemeContainsCredentialVariables) throw new Error('The shared TestAction target or credential-variable policy failed static verification.');
  const selectorMethod = onlineFirstStartupScenario
    ? 'testLiveStudentOfflineColdStartRequiresOnlineValidation'
    : offlineColdStartScenario
    ? 'testLiveSubjectsAndScheduleAreAvailableDuringAuthorizedOfflineSession'
    : physicalOfflineConnectivityScenario
    ? 'testLiveSubjectsAndScheduleAreAvailableDuringAuthorizedOfflineSession'
    : offlineConnectivityRecoveryScenario
    ? 'testSubjectsScheduleRefreshAfterRealSimulatorWiFiRecovery'
    : retryEmptyScenario
    ? 'testScheduleInterfaceMatrixAndLiveRetryToEmptyState'
    : 'testLiveStudentScheduleScreenUsesRealMobileSessionAndCapturesEvidence';
  const count = [...source.matchAll(new RegExp(`func\\s+${selectorMethod}\\s*\\(`, 'g'))].length;
  if (count !== 1) throw new Error('Focal Schedule selector must appear exactly once.');
  let privateNetworkPreflight = null;
  if (physicalOfflineConnectivityScenario) {
    const interfaceResult = verifyPrivateWiFiInterface();
    const opensslBinaryPath = realpathSync(approvedBridgeOpenSSLPath);
    const opensslVersion = command(opensslBinaryPath, ['version']).stdout.trim();
    const verifyHelp = command(opensslBinaryPath, ['verify', '-help'], { check: false });
    const verifyOptions = `${verifyHelp.stdout}\n${verifyHelp.stderr}`;
    if (!/^OpenSSL 3\./.test(opensslVersion) || !verifyOptions.includes('-verify_ip') || !verifyOptions.includes('-purpose')) {
      throw new Error('The approved OpenSSL binary lacks the required TLS verification options; no listener was opened.');
    }
    bridgeOpenSSLBinary = opensslBinaryPath;
    createPhysicalBridgeTLS();
    const caCertificateSha256 = sha(readFileSync(bridgeCaPath));
    const serverCertificateSha256 = sha(readFileSync(bridgeCertificatePath));
    const tlsMaterialCleanup = cleanupPhysicalBridgeTLS();
    if (tlsMaterialCleanup !== 'REMOVED_VERIFIED') throw new Error('Ephemeral TLS preflight material cleanup could not be verified.');
    bridgeTempDirectory = null;
    bridgeSecret = null;
    bridgeCaBase64 = null;
    privateNetworkPreflight = {
      interface: physicalBridgeInterface,
      identifiedAsWiFi: true,
      privateAddressVerified: interfaceResult.privateAddressVerified,
      subnetVerified: interfaceResult.subnetVerified,
      addressPersisted: false,
      certificateChainAndIpSanVerified: true,
      certificateAuthoritiesAndServerKeysRemoved: true,
      opensslVersion,
      opensslPath: '/opt/homebrew/bin/openssl',
      listenerOpened: false,
      caCertificateSha256,
      serverCertificateSha256,
    };
  }
  if (retryEmptyScenario) {
    const fixtureSource = readFileSync(fixtureScript, 'utf8');
    const runnerSource = readFileSync(fileURLToPath(import.meta.url), 'utf8');
    if (!fixtureSource.includes('empty-after-retry') || !runnerSource.includes('schedule-503-retry-empty')) {
      throw new Error('The controlled empty-after-retry fixture is not present in the test harness.');
    }
  }
  const nodeVersion = process.version;
  if (!/^v22\.(2[3-9]|[3-9]\d)\./.test(nodeVersion)) throw new Error(`Node 22.23.5+ required; found ${nodeVersion}.`);
  const isolatedNodemailer = verifyIsolatedNodemailer();
  for (const path of [fixtureScript, backendEntrypoint, sharedScheme, xcodeProject, join(backendRoot, 'src/main.ts'), backendTsConfig, backendTsNodeRegister, join(backendRoot, 'node_modules/.bin/prisma'), join(backendRoot, 'node_modules/@prisma/client'), join(backendRoot, 'node_modules/argon2')]) {
    if (!existsSync(path)) throw new Error(`Required existing test/backend component is absent: ${relative(candidateRoot, path)}.`);
  }
  const backendStatus = command('git', ['status', '--porcelain=v1', '--', 'backend', 'prisma'], { cwd: backendRepo }).stdout.trim();
  if (backendStatus) throw new Error('Backend or Prisma sources have local changes.');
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
  const destinations = command('xcodebuild', ['-showdestinations', '-project', xcodeProject, '-scheme', 'LuminoStudy', '-derivedDataPath', derivedData], { cwd: iosRoot, timeout: 60_000 }).stdout;
  const destinationListedByXcode = destinations.includes(deviceId);
  const backendPaths = [
    'src/main.ts', 'src/app.module.ts', 'src/config/configuration.ts', 'src/config/env.validation.ts',
    'src/common/filters/http-exception.filter.ts', 'src/common/logging/structured.logger.ts',
    'src/database/database.module.ts', 'src/modules/auth/auth.controller.ts', 'src/modules/auth/auth.service.ts',
    'src/modules/client-readiness/client-readiness.controller.ts', 'src/modules/client-readiness/client-readiness.service.ts',
    'package.json', 'package-lock.json',
  ];
  const state = {
    runId, startedAt,
    task: onlineFirstStartupScenario || offlineColdStartScenario || offlineConnectivityRecoveryScenario || physicalOfflineConnectivityScenario ? physicalTask : 'LS-SP01-07 iOS Horarios only',
    scenario: physicalOfflineConnectivityScenario ? physicalScenario : offlineConnectivityRecoveryScenario ? 'subjects-schedule-real-simulator-wifi-recovery' : onlineFirstStartupScenario ? 'online-first-startup-requires-validation' : offlineColdStartScenario ? 'subjects-schedule-authorized-offline-active-session' : retryEmptyScenario ? 'schedule-503-retry-empty' : 'schedule-populated', candidate: candidateState(),
    isolatedDependency: isolatedNodemailer.metadata,
    backend: {
      repositoryHead: command('git', ['rev-parse', 'HEAD'], { cwd: backendRepo }).stdout.trim(),
      repositoryTree: command('git', ['rev-parse', 'HEAD^{tree}'], { cwd: backendRepo }).stdout.trim(),
    entrypoint: 'test-only iOS helper imports the existing AppModule and mirrors the common main.ts bootstrap; explicit 127.0.0.1 bind',
      sourceHashes: [...backendPaths.map((path) => ({ path, sha256: fileSha(join(backendRoot, path)) })), { path: 'LuminoStudy/scripts/test-support/ls-sp01-07-backend-entrypoint.ts', sha256: fileSha(backendEntrypoint) }],
      schemaSha256: schemaSha, generatedSchemaSha256: fileSha(generatedSchema), schemaModelFingerprint: schemaFingerprint(schema),
      backendTypeScriptRuntime: { nodeVersion, tsNodeVersion, registerPath: relative(backendRepo, backendTsNodeRegister), tsConfigPath: relative(backendRepo, backendTsConfig), tsConfigSha256: fileSha(backendTsConfig), transpileOnly: backendTsNodeTranspileOnly, emitDecoratorMetadata },
      migrationCount: migrationDirs.length, migrationHashes: migrationDirs.map((entry) => ({ name: entry.name, sha256: fileSha(join(migrations, entry.name, 'migration.sql')) })),
      postgresqlImage: image, postgresqlImageId: imageInfo.stdout.trim(), backendStatus: backendStatus.split('\n').filter(Boolean), noBackendBuildOrDependencyInstall: true,
    },
    xcode: { project: 'LuminoStudy.xcodeproj', scheme: 'LuminoStudy', sharedSchemeSha256: fileSha(sharedScheme), testActionContainsUITests: schemeContainsUiTests, schemeCredentialVariablesAbsent: !schemeContainsCredentialVariables, credentialDelivery: 'temporary xctestrun copy at generated Products location', selector, selectorCount: count, deviceId: physicalOfflineConnectivityScenario ? 'authorized physical test device (identifier omitted)' : onlineFirstStartupScenario || offlineColdStartScenario || offlineConnectivityRecoveryScenario ? 'existing authorized simulator' : deviceId, destinationListedByXcode, destinationSource: 'existing authorized Xcode destination', derivedDataPath: relative(evidence, derivedData), privateNetworkBridge: privateNetworkPreflight },
    physicalDeviceChecks,
    excludedPorts: [...excludedPorts], noHistoricalContainersInspected: true,
  };
  json('initial-context-manifest.json', state);
  json('preflight.json', { runId, result: 'PASS', scenario: physicalOfflineConnectivityScenario ? physicalScenario : offlineConnectivityRecoveryScenario ? 'subjects-schedule-real-simulator-wifi-recovery' : onlineFirstStartupScenario ? 'online-first-startup-requires-validation' : offlineColdStartScenario ? 'subjects-schedule-authorized-offline-active-session' : retryEmptyScenario ? 'schedule-503-retry-empty' : 'schedule-populated', nodeVersion, selectorCount: count, xcodeDestination: physicalOfflineConnectivityScenario ? 'authorized physical device (identifier omitted)' : onlineFirstStartupScenario || offlineColdStartScenario || offlineConnectivityRecoveryScenario ? 'existing authorized simulator' : 'Device Hub', destinationListedByXcode, schemeDiscovered: true, backendSourceClean: true, generatedSchemaMatches: true, postgresqlImageAvailable: true, isolatedDependency: isolatedNodemailer.metadata, backendTranspileOnly: backendTsNodeTranspileOnly, emitDecoratorMetadata, privateNetworkBridge: privateNetworkPreflight, noDownloads: true });
  isolatedDependency = isolatedNodemailer;
  return state;
}
function inspectContainer() {
  const result = command('docker', ['inspect', containerId, '--format', '{{.Id}}|{{.Name}}|{{index .Config.Labels "com.lumino.ls07.run"}}|{{index .Config.Labels "com.lumino.ls07.database"}}|{{.State.Running}}|{{range .NetworkSettings.Ports}}{{(index . 0).HostIp}}:{{(index . 0).HostPort}}{{end}}']);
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
const auditedRoutes = new Set(['POST /auth/mobile/login', 'GET /auth/me', 'GET /student-portal/dashboard', 'GET /student-portal/subjects', 'GET /student-portal/schedule']);
const physicalModuleRoute = physicalModule ? `GET /student-portal/${physicalModule}` : null;
if (physicalModuleRoute) auditedRoutes.add(physicalModuleRoute);
function route(method, url) {
  const path = new URL(url, 'http://127.0.0.1').pathname.replace(/^\/api\/v1/, '');
  const candidate = `${method} ${path}`;
  return auditedRoutes.has(candidate) ? candidate : 'unclassified';
}
function persistEvents() {
  const fields = ['sequence', 'method', 'normalizedRoute', 'status', 'elapsedMs', 'source'];
  if (physicalModule) fields.push('requestPhase', 'fixturePeriodMatched');
  json('http-events.json', { runId, fields, events });
}
function persistOfflineDiagnosticEvents() {
  json('offline-diagnostics.json', {
    runId,
    schema: 'lumino-offline-diagnostic-v1',
    fields: ['sequence', 'event', 'fields'],
    events: offlineDiagnosticEvents,
  });
}
function persistBridgeTransportEvents() {
  json('bridge-transport-events.json', {
    runId,
    fields: ['sequence', 'phase', 'privatePeer', 'errorCode'],
    events: bridgeTransportEvents,
  });
}
function verifyPhysicalModuleAudit(module, fixturePeriodId, boundaries, httpEvents) {
  const { offlineInstruction, restoreInstruction, uiRecovered } = boundaries;
  const ordered = Number.isInteger(offlineInstruction) && Number.isInteger(restoreInstruction)
    && Number.isInteger(uiRecovered) && offlineInstruction <= restoreInstruction && restoreInstruction < uiRecovered;
  const successful = httpEvents.filter((event) => event.source === 'synthetic-backend' && event.status >= 200 && event.status < 300);
  const moduleRoute = `GET /student-portal/${module}`;
  const isModuleResponse = (event) => event.normalizedRoute === moduleRoute && (!fixturePeriodId || event.fixturePeriodMatched);
  const baseline = successful.find((event) => event.requestPhase === 'online-baseline'
    && event.sequence <= offlineInstruction && isModuleResponse(event));
  const restorationEvents = successful.filter((event) => event.requestPhase === 'during-restoration'
    && event.sequence > restoreInstruction && event.sequence <= uiRecovered);
  const revalidation = restorationEvents.find((event) => event.normalizedRoute === 'GET /auth/me');
  const recovered = revalidation && restorationEvents.find((event) => event.sequence > revalidation.sequence && isModuleResponse(event));
  return {
    module, boundaries, baseline: baseline?.sequence ?? null, revalidation: revalidation?.sequence ?? null,
    recovery: recovered?.sequence ?? null, verified: ordered && Boolean(baseline && recovered),
  };
}
function startProxy() {
  const handleRequest = async (input, output) => {
    const started = process.hrtime.bigint();
    if (physicalOfflineConnectivityScenario) {
      const remoteAddress = String(input.socket.remoteAddress ?? '').split('%')[0].toLowerCase();
      const supplied = input.headers['x-lumino-test-bridge-token'];
      const expectedBytes = Buffer.from(bridgeSecret ?? '', 'utf8');
      const suppliedBytes = typeof supplied === 'string' ? Buffer.from(supplied, 'utf8') : Buffer.alloc(0);
      const tokenMatches = expectedBytes.length === suppliedBytes.length && expectedBytes.length >= 32
        && timingSafeEqual(expectedBytes, suppliedBytes);
      const peerAddress = remoteAddress.startsWith('::ffff:') ? remoteAddress.slice(7) : remoteAddress;
      const peerAllowed = peerIsInPrivateSubnet(peerAddress) && (physicalBridgePeer === null || physicalBridgePeer === peerAddress);
      if (!peerAllowed || !tokenMatches) {
        input.resume();
        output.writeHead(403, { 'cache-control': 'no-store' });
        output.end();
        events.push({ sequence: events.length + 1, method: 'REJECTED', normalizedRoute: 'bridge-authentication', status: 403, source: !peerAllowed ? 'peer-not-allowlisted-or-not-pinned' : 'ephemeral-token-rejected', elapsedMs: Number(process.hrtime.bigint() - started) / 1_000_000 });
        persistEvents();
        return;
      }
      if (physicalBridgePeer === null) physicalBridgePeer = peerAddress;
    }
    const requestPath = new URL(input.url ?? '/', 'http://127.0.0.1').pathname;
    if (offlineColdStartScenario && input.method === 'POST'
      && requestPath === `/__test-controls__/offline-diagnostic/${runId}`) {
      const chunks = [];
      let bodyBytes = 0;
      for await (const chunk of input) {
        bodyBytes += chunk.length;
        if (bodyBytes > 1024) {
          output.writeHead(413, { 'cache-control': 'no-store' });
          output.end();
          return;
        }
        chunks.push(chunk);
      }
      const message = parseOfflineDiagnosticBody(Buffer.concat(chunks));
      if (!message || offlineDiagnosticEvents.length >= 64) {
        output.writeHead(400, { 'cache-control': 'no-store' });
        output.end();
        return;
      }
      offlineDiagnosticEvents.push({ sequence: offlineDiagnosticEvents.length + 1, receivedAt: new Date().toISOString(), event: message.event, fields: message.fields });
      persistOfflineDiagnosticEvents();
      output.writeHead(204, { 'cache-control': 'no-store' });
      output.end();
      return;
    }
    if ((offlineColdStartScenario || onlineFirstStartupScenario) && input.method === 'POST' && requestPath === '/__test-controls__/offline') {
      proxyAvailable = false;
      input.resume();
      output.writeHead(204, { 'cache-control': 'no-store' });
      output.end();
      return;
    }
    if ((offlineColdStartScenario || onlineFirstStartupScenario) && input.method === 'POST' && requestPath === '/__test-controls__/online') {
      proxyAvailable = true;
      input.resume();
      output.writeHead(204, { 'cache-control': 'no-store' });
      output.end();
      return;
    }
    const normalizedRoute = route(input.method ?? 'UNKNOWN', input.url ?? '/');
    const moduleAudit = physicalModule ? {
      requestPhase: physicalModuleBoundaries.uiRecovered !== null ? 'after-ui-recovery'
        : physicalModuleBoundaries.restoreInstruction !== null ? 'during-restoration'
        : physicalModuleBoundaries.offlineInstruction !== null ? 'after-offline-instruction' : 'online-baseline',
      fixturePeriodMatched: normalizedRoute === physicalModuleRoute && fixture?.academicPeriodId
        ? new URL(input.url ?? '/', 'http://127.0.0.1').searchParams.get('academicPeriodId') === fixture.academicPeriodId
        : null,
    } : {};
    if (!proxyAvailable) {
      input.resume();
      output.destroy();
      events.push({ sequence: events.length + 1, method: input.method, normalizedRoute, status: 0, source: 'run-owned-proxy-offline', elapsedMs: Number(process.hrtime.bigint() - started) / 1_000_000 });
      persistEvents();
      return;
    }
    if (retryEmptyScenario && normalizedRoute === 'GET /student-portal/schedule' && !injectedScheduleFailure) {
      injectedScheduleFailure = true;
      input.resume();
      await new Promise((resolveDelay) => setTimeout(resolveDelay, 8_000));
      output.writeHead(503, { 'content-type': 'application/json; charset=utf-8', 'cache-control': 'no-store' });
      output.end();
      events.push({ sequence: events.length + 1, method: input.method, normalizedRoute, status: 503, source: 'run-owned-proxy-control', elapsedMs: Number(process.hrtime.bigint() - started) / 1_000_000 });
      persistEvents();
      return;
    }
    const upstreamHeaders = { ...input.headers };
    delete upstreamHeaders['x-lumino-test-bridge-token'];
    delete upstreamHeaders['x-forwarded-for'];
    delete upstreamHeaders['x-real-ip'];
    upstreamHeaders.host = `127.0.0.1:${apiPort}`;
    const upstream = request({ hostname: '127.0.0.1', port: apiPort, method: input.method, path: input.url, headers: upstreamHeaders }, (response) => {
      output.writeHead(response.statusCode ?? 502, response.headers);
      response.pipe(output);
      response.once('end', () => {
        events.push({ sequence: events.length + 1, method: input.method, normalizedRoute, status: response.statusCode ?? 502, source: 'synthetic-backend', elapsedMs: Number(process.hrtime.bigint() - started) / 1_000_000, ...moduleAudit });
        persistEvents();
      });
    });
    upstream.once('error', () => {
      if (!output.headersSent) output.writeHead(502);
      output.end();
      events.push({ sequence: events.length + 1, method: input.method, normalizedRoute, status: 502, source: 'upstream-error' });
      persistEvents();
    });
    input.pipe(upstream);
  };
  if (physicalOfflineConnectivityScenario) {
    if (!bridgeTempDirectory || !bridgeSecret) throw new Error('Physical HTTPS bridge identity is missing; listener remains closed.');
    proxy = createHttpsServer({ key: readFileSync(bridgeKeyPath), cert: readFileSync(bridgeCertificatePath), minVersion: 'TLSv1.2' }, handleRequest);
    const recordTransport = (phase, socket, error = null) => {
      const remoteAddress = String(socket?.remoteAddress ?? '').split('%')[0].toLowerCase();
      const safeCode = typeof error?.code === 'string' && /^[A-Z0-9_]{1,64}$/.test(error.code) ? error.code : null;
      bridgeTransportEvents.push({
        sequence: bridgeTransportEvents.length + 1,
        phase,
        privatePeer: remoteAddress ? peerIsInPrivateSubnet(remoteAddress) : null,
        errorCode: safeCode,
      });
      try { persistBridgeTransportEvents(); } catch { /* diagnostics must not interrupt the synthetic bridge */ }
    };
    proxy.on('connection', (socket) => recordTransport('TCP_ACCEPTED', socket));
    proxy.on('secureConnection', (socket) => recordTransport('TLS_ESTABLISHED', socket));
    proxy.on('tlsClientError', (error, socket) => recordTransport('TLS_FAILED', socket, error));
  } else {
    proxy = createServer(handleRequest);
  }
  const bindAddress = physicalOfflineConnectivityScenario ? physicalBridgeAddress : '127.0.0.1';
  const listenPort = physicalOfflineConnectivityScenario ? 0 : proxyPort;
  return new Promise((resolveListen, rejectListen) => {
    proxy.once('error', rejectListen);
    proxy.listen(listenPort, bindAddress, () => {
      const address = proxy.address();
      if (!address || typeof address === 'string') return rejectListen(new Error('Run-owned proxy did not expose a verified TCP endpoint.'));
      proxyPort = address.port;
      resolveListen();
    });
  });
}
function verifyXcresult() {
  const result = command('xcrun', ['xcresulttool', 'get', 'test-results', 'summary', '--path', xcresult, '--format', 'json']);
  const summary = JSON.parse(result.stdout);
  const total = Number(summary.totalTestCount ?? summary.totalTests ?? 0);
  const passed = Number(summary.passedTests ?? summary.passedTestsCount ?? 0);
  const failed = Number(summary.failedTests ?? summary.failedTestsCount ?? 0);
  const skipped = Number(summary.skippedTests ?? summary.skippedTestsCount ?? 0);
  if (summary.result !== 'Passed' || total !== 1 || passed !== 1 || failed !== 0 || skipped !== 0) throw new Error('xcresult did not prove one passing Schedule XCTest.');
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
      for (const line of lines) {
        writeFileSync(logPath, `[${stream}] ${redact(line)}\n`, { encoding: 'utf8', flag: 'a', mode: 0o600 });
        if (physicalModule && line.includes(`LS-SP02 PHYSICAL OWNER OFFLINE: ${physicalModule}`)) {
          const baseline = verifyPhysicalModuleAudit(physicalModule, fixture.academicPeriodId, {
            ...physicalModuleBoundaries, offlineInstruction: events.length,
          }, events).baseline;
          if (!baseline) {
            process.stderr.write(`Preflight (${physicalModule}): data did not reach an audited online baseline; leave Wi-Fi enabled.\n`);
            child.kill('SIGTERM');
            continue;
          }
          physicalModuleBoundaries.offlineInstruction ??= events.length;
          process.stdout.write(`ACCIÓN DEL OWNER (${physicalModule}): activa Modo avión, confirma que Wi-Fi esté apagado y cierra Control Center dejando Lumino Study visible.\n`);
        } else if (physicalModule && line.includes(`LS-SP02 PHYSICAL OWNER RESTORE: ${physicalModule}`)) {
          physicalModuleBoundaries.restoreInstruction ??= events.length;
          process.stdout.write(`ACCIÓN DEL OWNER (${physicalModule}): desactiva Modo avión, activa Wi-Fi y cierra Control Center. Deja Lumino Study en la misma vista.\n`);
        } else if (physicalModule && line.includes(`LS-SP02 PHYSICAL UI RECOVERED: ${physicalModule}`)) {
          physicalModuleBoundaries.uiRecovered ??= events.length;
        } else if (physicalOfflineConnectivityScenario && line.includes('LS-SP02-05 OWNER ACTION: enable Airplane Mode and confirm Wi-Fi is off; keep it enabled until populated offline Subjects and Schedule are visible.')) {
          process.stdout.write('ACCIÓN DEL OWNER: activa Modo avión y confirma que Wi-Fi esté apagado; mantenlo así hasta ver Asignaturas y Horario offline poblados.\n');
        } else if (physicalOfflineConnectivityScenario && line.includes('LS-SP02-05 OWNER ACTION: allow Lumino Study to access the local network in the iOS prompt.')) {
          process.stdout.write('ACCIÓN DEL OWNER: en el aviso de iOS, permite a Lumino Study acceder a la red local.\n');
        } else if (physicalOfflineConnectivityScenario && line.includes('LS-SP02-05 OWNER ACTION: disable Airplane Mode and restore Wi-Fi; wait for the online context to return.')) {
          process.stdout.write('ACCIÓN DEL OWNER: desactiva Modo avión y vuelve a activar Wi-Fi; espera que regrese el contexto online.\n');
        }
      }
    };
    child.stdout.setEncoding('utf8').on('data', (chunk) => append('stdout', chunk));
    child.stderr.setEncoding('utf8').on('data', (chunk) => append('stderr', chunk));
    const timer = setTimeout(() => { timedOut = true; child.kill('SIGTERM'); }, 30 * 60_000);
    child.once('error', (failure) => { clearTimeout(timer); fail(new Error(`xcodebuild launch failed (${failure.code ?? 'unknown'}).`)); });
    child.once('close', (code, signal) => {
      clearTimeout(timer);
      for (const stream of ['stdout', 'stderr']) if (buffers[stream]) writeFileSync(logPath, `[${stream}] ${redact(buffers[stream])}\n`, { encoding: 'utf8', flag: 'a', mode: 0o600 });
      chmodSync(logPath, 0o600);
      if (physicalModule && physicalModuleBoundaries.offlineInstruction !== null && physicalModuleBoundaries.uiRecovered === null) {
        process.stdout.write(`ACCIÓN DEL OWNER (${physicalModule}): prueba interrumpida. Restaura Wi-Fi y cierra Control Center.\n`);
      }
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
    'keys = tuple(os.environ.get("LUMINO_UI_TEST_INJECTED_KEYS", "").split(","))',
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
    injectedVariableNames: Object.keys(environment),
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
  const inspected = command('docker', ['inspect', containerId, '--format', '{{.Id}}|{{.Name}}|{{index .Config.Labels "com.lumino.ls07.run"}}|{{index .Config.Labels "com.lumino.ls07.database"}}'], { check: false });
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
    [dbPort, apiPort] = await Promise.all([freePort(), freePort()]);
    proxyPort = physicalOfflineConnectivityScenario ? 0 : await freePort();
    if (dbPort === apiPort || [dbPort, apiPort].some((port) => excludedPorts.has(port))
      || (!physicalOfflineConnectivityScenario && (new Set([dbPort, apiPort, proxyPort]).size !== 3 || excludedPorts.has(proxyPort)))) {
      throw new Error('Run-owned ports are duplicated or protected.');
    }
    const env = safeEnv({ POSTGRES_DB: database, POSTGRES_USER: database, POSTGRES_PASSWORD: dbPassword });
    stage = 'POSTGRES_START';
    containerId = command('docker', [
      'run', '--detach', '--pull=never', '--name', containerName,
      '--label', `${Object.keys(labels)[0]}=${runId}`, '--label', `${Object.keys(labels)[1]}=${database}`,
      '--publish', `127.0.0.1:${dbPort}:5432`, '--tmpfs', '/var/lib/postgresql/data:rw,size=1073741824',
      '-e', 'POSTGRES_DB', '-e', 'POSTGRES_USER', '-e', 'POSTGRES_PASSWORD', image,
    ], { env, timeout: 120_000 }).stdout.trim();
    if (!/^[0-9a-f]{64}$/i.test(containerId) || !inspectContainer()) throw new Error('New PostgreSQL container identity/running state failed verification.');
    json('resources.json', { runId, containerName, containerId, labels, database, image, dbPort, apiPort, proxyPort: physicalOfflineConnectivityScenario ? null : proxyPort, proxyBindScope: physicalOfflineConnectivityScenario ? 'private Wi-Fi interface only; address omitted' : '127.0.0.1' });
    stage = 'POSTGRES_READINESS';
    await waitForPostgres();
    const url = dbUrl();
    stage = 'MIGRATIONS';
    const migration = command(join(backendRoot, 'node_modules/.bin/prisma'), ['migrate', 'deploy', '--schema', '../prisma/schema.prisma'], { cwd: backendRoot, env: safeEnv({ DATABASE_URL: url, NODE_ENV: 'test' }), timeout: 300_000 });
    json('migration-result.json', { runId, exitCode: migration.status, outputSha256: sha(redact(migration.stdout + migration.stderr)) });
    stage = 'FIXTURE_SETUP';
    fixture = JSON.parse(command(process.execPath, [fixtureScript], { cwd: candidateRoot, env: safeEnv({ DATABASE_URL: url, LUMINO_BACKEND_ROOT: backendRoot, LUMINO_EXPECTED_DATABASE: database, LUMINO_EXPECTED_DATABASE_USER: database, LUMINO_LS07_SCHEDULE_SCENARIO: retryEmptyScenario ? 'empty-after-retry' : 'populated' }), timeout: 180_000 }).stdout);
    if ((physicalModule === 'grades' || physicalModule === 'attendance') && !fixture.academicPeriodId) {
      throw new Error('The selected synthetic fixture did not provide its academic period.');
    }
    json('fixture-summary.json', fixture.schoolTimezone ? {
      runId, account: 'unique synthetic credentials held in memory only', student: fixture.studentLabel,
      subject: fixture.subjectLabel, room: fixture.roomLabel, timezone: fixture.schoolTimezone,
      weekDayISO: fixture.dayOfWeek, startsAtCivil: fixture.startsAtCivil, endsAtCivil: fixture.endsAtCivil,
      civilDateAtRun: civilDate(new Date(), fixture.schoolTimezone), weeklyDayAndCivilTimesOnly: true, scheduleScenario: fixture.scheduleScenario,
      physicalModule,
    } : {
      runId, account: 'unique synthetic credentials held in memory only', physicalModule,
      fixture: basename(fixtureScript), fixtureSha256: fileSha(fixtureScript),
      school: fixture.schoolLabel, academicPeriod: fixture.academicPeriodLabel,
    });

    stage = 'BACKEND_STARTUP';
    backendOutput = { stdout: { tail: '', bytes: 0 }, stderr: { tail: '', bytes: 0 } };
    isolatedDependency = verifyIsolatedNodemailer();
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
      if (wireFormatOnly) await captureScheduleWireFormat();
      stage = 'BACKEND_READY_DIAGNOSTIC_ONLY';
      json('terminal-state.json', { runId, state: wireFormatOnly ? 'DIAGNOSTIC_ONLY_NOT_ACCEPTANCE_PASS' : 'DIAGNOSTIC_READY', stage, backendReadyProofSha256: fileSha(backendReadyFile), testStarted: false });
      terminalStatePersisted = true;
      return;
    }
    stage = 'PROXY_STARTUP';
    if (physicalOfflineConnectivityScenario) {
      stage = 'TLS_CERTIFICATE_SETUP';
      createPhysicalBridgeTLS();
      stage = 'PROXY_STARTUP';
    }
    await startProxy();
    json('bridge-pre-live-ready.json', physicalOfflineConnectivityScenario ? {
      runId, status: 'READY', transport: 'HTTPS over private Wi-Fi interface', interface: physicalBridgeInterface,
      peerAllowlist: 'private subnet, then first valid-token peer pinned in memory; addresses omitted', ephemeralPort: proxyPort,
      hostAddressPersisted: false, peerAddressPersisted: false, bridgeTokenPersisted: false,
      caPrivateKeyPersisted: false, certificatePrivateKeyPersisted: false,
      caCertificateSha256: sha(readFileSync(bridgeCaPath)), serverCertificateSha256: sha(readFileSync(bridgeCertificatePath)),
      proxyListening: proxy.listening, upstream: '127.0.0.1 synthetic Backend',
    } : null);
    json('pre-live-ready.json', { runId, status: 'READY', backendSource: true, backendBoundAddress: '127.0.0.1', backendLoopbackProofSha256: fileSha(backendReadyFile), postgresOwned: inspectContainer(), backendHealth: 200, proxyListening: proxy.listening, proxyTransport: physicalOfflineConnectivityScenario ? 'HTTPS private Wi-Fi interface; address omitted' : 'HTTP loopback', selector, deviceId: physicalOfflineConnectivityScenario ? 'authorized physical test device (identifier omitted)' : deviceId });

    stage = 'XCODE_BUILD_FOR_TESTING';
    const logPath = join(evidence, 'xcodebuild.log');
    writeFileSync(logPath, '', { flag: 'wx', mode: 0o600 });
    const buildArgs = [
      'build-for-testing', '-project', xcodeProject, '-scheme', 'LuminoStudy', '-configuration', 'Debug',
      '-destination', `id=${deviceId}`, '-derivedDataPath', derivedData,
    ];
    if (physicalOfflineConnectivityScenario) {
      buildArgs.push('SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) LUMINO_UI_TEST_TLS_TRUST');
      buildArgs.push('INFOPLIST_KEY_NSLocalNetworkUsageDescription=Lumino Study uses a temporary private local network connection for synthetic acceptance tests.');
    }
    const buildOutcome = await runXcodebuild(buildArgs, logPath);
    json('xcodebuild-build-exit.json', { runId, exitCode: buildOutcome.code, signal: buildOutcome.signal, timedOut, result: buildOutcome.code === 0 ? 'EXITED_ZERO' : 'EXITED_NONZERO' });
    if (buildOutcome.code !== 0 || timedOut) throw new Error(`Focal xcodebuild build-for-testing exited ${buildOutcome.code ?? 'unknown'}.`);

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
      LUMINO_MOBILE_TEST_BASE_URL: physicalOfflineConnectivityScenario
        ? `https://${physicalBridgeAddress}:${proxyPort}/api/v1`
        : `http://127.0.0.1:${proxyPort}/api/v1`,
      LUMINO_MOBILE_TEST_EMAIL: fixture.email,
      LUMINO_MOBILE_TEST_PASSWORD: fixture.password,
      ...(offlineColdStartScenario ? {
        LUMINO_UI_TEST_RUN_ID: runId,
        LUMINO_UI_TEST_OFFLINE_DIAGNOSTIC_URL: `http://127.0.0.1:${proxyPort}/__test-controls__/offline-diagnostic/${runId}`,
      } : {}),
      ...(physicalOfflineConnectivityScenario ? {
        LUMINO_UI_TEST_TLS_HOST: physicalBridgeAddress,
        LUMINO_UI_TEST_TLS_PORT: String(proxyPort),
        LUMINO_UI_TEST_TLS_CA_PEM_BASE64: bridgeCaBase64,
        LUMINO_UI_TEST_BRIDGE_TOKEN: bridgeSecret,
      } : {}),
      ...(physicalModule ? { LUMINO_UI_TEST_PHYSICAL_MODULE: physicalModule } : {}),
    };
    testEnvironment.LUMINO_UI_TEST_INJECTED_KEYS = Object.keys(testEnvironment).join(',');
    const xctestrunProof = createSecretXctestrunCopy(sourceXctestrun, productsPath, testEnvironment);
    json('xctestrun-injection.json', { runId, ...xctestrunProof });

    if (physicalOfflineConnectivityScenario) {
      stage = 'DEVICE_READINESS_BEFORE_XCTEST';
      verifyPhysicalDeviceReadiness('immediately_before_xctest_install_and_launch');
    }
    stage = 'XCODE_TEST_WITHOUT_BUILDING';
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
    const appExecutable = join(derivedData, `Build/Products/Debug-${physicalOfflineConnectivityScenario ? 'iphoneos' : 'iphonesimulator'}/LuminoStudy.app/LuminoStudy`);
    if (!existsSync(appExecutable)) throw new Error('Built app executable was not found before cleanup.');
    const executableDigest = fileSha(appExecutable);
    json('executable-provenance.json', { runId, path: relative(evidence, appExecutable), sha256: executableDigest, deviceId: physicalOfflineConnectivityScenario ? 'authorized physical test device (identifier omitted)' : deviceId });
    const persistedExecutable = JSON.parse(readFileSync(join(evidence, 'executable-provenance.json'), 'utf8'));
    if (persistedExecutable.runId !== runId || persistedExecutable.sha256 !== executableDigest) throw new Error('Executable hash did not persist exactly before cleanup.');
    executableSha256 = executableDigest;
    command('xcrun', ['xcresulttool', 'export', 'attachments', '--path', xcresult, '--output-path', attachments], { timeout: 120_000 });
    const pngs = [];
    const walk = (dir) => readdirSync(dir, { withFileTypes: true }).forEach((entry) => { const path = join(dir, entry.name); if (entry.isDirectory()) walk(path); else if (entry.isFile() && entry.name.endsWith('.png')) pngs.push(path); });
    walk(attachments);
    const attachmentManifest = join(attachments, 'manifest.json');
    if (!existsSync(attachmentManifest)) throw new Error('Schedule screenshot manifest is missing.');
    const attachmentsManifest = JSON.parse(readFileSync(attachmentManifest, 'utf8'));
    const attachmentRecords = Array.isArray(attachmentsManifest) ? attachmentsManifest.flatMap((entry) => entry.attachments ?? []) : [];
    const expectedScreenshots = physicalModule
      ? ['online', 'offline', 'reconnected'].map((phase) => `LS-SP02-ios-physical-${physicalModule}-${phase}`)
      : onlineFirstStartupScenario
      ? [
          'LS-SP02-ios-expired-lease-hidden-before-foreground-maintenance',
          'LS-SP02-ios-online-first-cold-start-gated',
          'LS-SP02-ios-online-first-cold-start-revalidated',
        ]
      : physicalOfflineConnectivityScenario
      ? [
          'LS-SP02-06-ios-dashboard-online-stored',
          'LS-SP02-05-ios-schedule-online', 'LS-SP02-05-ios-subjects-online',
          'LS-SP02-06-ios-dashboard-offline-active-session',
          'LS-SP02-05-ios-subjects-offline-active-session', 'LS-SP02-05-ios-schedule-offline-active-session',
          'LS-SP02-06-ios-dashboard-offline-active-session',
          'LS-SP02-06-ios-dashboard-reconnected',
        ]
      : offlineConnectivityRecoveryScenario
      ? [
          'LS-SP02-05-ios-nwpath-schedule-online', 'LS-SP02-05-ios-nwpath-subjects-online',
          'LS-SP02-05-ios-nwpath-subjects-offline', 'LS-SP02-05-ios-nwpath-subjects-reconnected',
        ]
      : offlineColdStartScenario
      ? [
          'LS-SP02-05-ios-schedule-online', 'LS-SP02-05-ios-subjects-online',
          'LS-SP02-05-ios-subjects-offline-active-session', 'LS-SP02-05-ios-schedule-offline-active-session',
          'LS-SP02-05-ios-subjects-reconnected',
        ]
      : retryEmptyScenario
      ? [
          'LS-SP01-UI-ios-schedule-es-light', 'LS-SP01-UI-ios-schedule-es-dark',
          'LS-SP01-UI-ios-schedule-en-light', 'LS-SP01-UI-ios-schedule-en-dark',
          'LS-SP01-UI-ios-schedule-loading', 'LS-SP01-UI-ios-schedule-http-503',
          'LS-SP01-UI-ios-schedule-empty-after-retry',
        ]
      : ['LS-SP01-UI-ios-schedule'];
    const pngAttachmentNames = attachmentRecords
      .map((entry) => String(entry.suggestedHumanReadableName ?? ''))
      .filter((name) => /\.png$/i.test(name))
      .map((name) => name.replace(/_\d+_[0-9A-F-]+\.png$/i, ''));
    const countNames = (names) => names.reduce((counts, name) => counts.set(name, (counts.get(name) ?? 0) + 1), new Map());
    const expectedScreenshotCounts = countNames(expectedScreenshots);
    const actualScreenshotCounts = countNames(pngAttachmentNames);
    const screenshotNamesMatch = pngs.length === expectedScreenshots.length
      && pngAttachmentNames.length === expectedScreenshots.length
      && actualScreenshotCounts.size === expectedScreenshotCounts.size
      && [...expectedScreenshotCounts].every(([name, count]) => actualScreenshotCounts.get(name) === count);
    if (!screenshotNamesMatch) {
      throw new Error('Schedule visual evidence is missing or ambiguous.');
    }
    const screenshotEvidence = pngs.map((path) => ({ path: relative(evidence, path), sha256: fileSha(path) }));
    json('screenshot-evidence.json', onlineFirstStartupScenario || offlineColdStartScenario || offlineConnectivityRecoveryScenario || physicalOfflineConnectivityScenario
      ? { runId, screenshots: screenshotEvidence, attachmentManifestSha256: fileSha(attachmentManifest) }
      : retryEmptyScenario
      ? { runId, screenshots: screenshotEvidence, attachmentManifestSha256: fileSha(attachmentManifest) }
      : { runId, ...screenshotEvidence[0], attachmentManifestSha256: fileSha(attachmentManifest) });
    json('xcresult-integrity.json', { runId, ...treeHash(xcresult) });
    persistEvents();
    const login = events.some((item) => item.normalizedRoute === 'POST /auth/mobile/login' && item.status === 200);
    const dashboard = events.some((item) => item.normalizedRoute === 'GET /student-portal/dashboard' && item.status === 200);
    const schedules = events.filter((item) => item.normalizedRoute === 'GET /student-portal/schedule');
    const dashboards = events.filter((item) => item.normalizedRoute === 'GET /student-portal/dashboard' && item.status === 200);
    const retryStatuses = schedules.map((item) => item.status);
    const injectedSchedule503 = retryEmptyScenario && schedules[0]?.source === 'run-owned-proxy-control';
    const retryHttpSequence = retryEmptyScenario && retryStatuses.length === 2 && retryStatuses[0] === 503 && retryStatuses[1] === 200
      && injectedSchedule503
      && schedules[1]?.source === 'synthetic-backend';
    const subjects = events.filter((item) => item.normalizedRoute === 'GET /student-portal/subjects');
    const authMeEvents = events.filter((item) => item.normalizedRoute === 'GET /auth/me' && item.status === 200);
    const initialOnlineBoundary = Math.max(
      authMeEvents[0]?.sequence ?? 0,
      events.find((item) => item.normalizedRoute === 'GET /student-portal/dashboard' && item.status === 200)?.sequence ?? 0,
      schedules[0]?.sequence ?? 0,
      subjects[0]?.sequence ?? 0,
    );
    const physicalRevalidationCandidates = physicalOfflineConnectivityScenario
      ? authMeEvents.filter((item) => item.sequence > initialOnlineBoundary)
      : [];
    const physicalRevalidation = physicalRevalidationCandidates.find((item, index) => {
      const nextRevalidationSequence = physicalRevalidationCandidates[index + 1]?.sequence ?? Number.MAX_SAFE_INTEGER;
      return dashboards.some((requestEvent) => requestEvent.sequence > item.sequence
        && requestEvent.sequence < nextRevalidationSequence);
    }) ?? null;
    const nextPhysicalRevalidationSequence = physicalRevalidation
      ? physicalRevalidationCandidates.find((item) => item.sequence > physicalRevalidation.sequence)?.sequence ?? Number.MAX_SAFE_INTEGER
      : Number.MAX_SAFE_INTEGER;
    const subjectsBeforePhysicalRevalidation = physicalRevalidation
      ? subjects.some((item) => item.sequence < physicalRevalidation.sequence && item.status === 200)
      : false;
    const schedulesBeforePhysicalRevalidation = physicalRevalidation
      ? schedules.some((item) => item.sequence < physicalRevalidation.sequence && item.status === 200)
      : false;
    const dashboardsAfterPhysicalRevalidation = physicalRevalidation
      ? dashboards.filter((item) => item.sequence > physicalRevalidation.sequence
        && item.sequence < nextPhysicalRevalidationSequence)
      : [];
    const physicalConnectivityRecoveryVerified = physicalOfflineConnectivityScenario
      && testSummary.total === 1 && testSummary.passed === 1 && testSummary.failed === 0
      && login && dashboard && authMeEvents.length >= 2
      && subjectsBeforePhysicalRevalidation
      && schedulesBeforePhysicalRevalidation
      && dashboardsAfterPhysicalRevalidation.length >= 1;
    const connectivityRevalidation = offlineConnectivityRecoveryScenario
      ? authMeEvents.length >= 2
        ? subjects.filter((item) => item.sequence > authMeEvents.at(-1).sequence && item.status === 200)
        : []
      : [];
    const connectivityRecoveryVerified = offlineConnectivityRecoveryScenario
      && testSummary.total === 1 && testSummary.passed === 1 && testSummary.failed === 0
      && authMeEvents.length >= 2 && connectivityRevalidation.length >= 1;
    const offlineTransportEvent = events.find((item) => item.source === 'run-owned-proxy-offline');
    const reconnectAuthMe = events.find((item) => item.normalizedRoute === 'GET /auth/me'
      && item.status === 200 && item.sequence > (offlineTransportEvent?.sequence ?? Number.MAX_SAFE_INTEGER));
    const subjectsAfterRecovery = reconnectAuthMe
      ? subjects.filter((item) => item.sequence > reconnectAuthMe.sequence && item.status === 200)
      : [];
    const subjectsAfterOfflineTransport = offlineTransportEvent
      ? subjects.filter((item) => item.sequence > offlineTransportEvent.sequence && item.status === 200)
      : [];
    const subjectsHttp200BeforeOffline = offlineTransportEvent
      ? subjects.some((item) => item.sequence < offlineTransportEvent.sequence && item.status === 200)
      : false;
    const reconnectRefreshVerified = offlineColdStartScenario
      && testSummary.total === 1 && testSummary.passed === 1 && testSummary.failed === 0
      && subjectsHttp200BeforeOffline
      && Boolean(offlineTransportEvent)
      && subjectsAfterOfflineTransport.length >= 1;
    const startupAuthorizationRevalidation = events.find((item) => item.sequence > (offlineTransportEvent?.sequence ?? Number.MAX_SAFE_INTEGER)
      && item.status === 200 && item.normalizedRoute.startsWith('GET /auth/')) ?? null;
    const startupOnlineRevalidation = onlineFirstStartupScenario
      && testSummary.total === 1 && testSummary.passed === 1 && testSummary.failed === 0
      && Boolean(offlineTransportEvent) && Boolean(startupAuthorizationRevalidation)
      && dashboards.some((item) => item.sequence > startupAuthorizationRevalidation.sequence);
    const moduleRecovery = physicalModule
      ? verifyPhysicalModuleAudit(physicalModule, fixture.academicPeriodId, physicalModuleBoundaries, events)
      : null;
    result = {
      runId, scenario: physicalOfflineConnectivityScenario ? physicalScenario : onlineFirstStartupScenario ? 'online-first-startup-requires-validation' : offlineColdStartScenario ? 'subjects-schedule-authorized-offline-active-session' : retryEmptyScenario ? 'schedule-503-retry-empty' : 'schedule-populated', loginHttp200: login, dashboardHttp200: dashboard,
      physicalModuleRecovery: moduleRecovery,
      onlineFirstStartup: onlineFirstStartupScenario ? { offlineTransportFailureObserved: Boolean(offlineTransportEvent), authorizationHttp200AfterRestore: startupAuthorizationRevalidation?.normalizedRoute ?? null, dashboardHttp200AfterRevalidation: dashboards.some((item) => item.sequence > (startupAuthorizationRevalidation?.sequence ?? Number.MAX_SAFE_INTEGER)), verified: startupOnlineRevalidation } : null,
      subjectsRequestCount: subjects.length, subjectsHttpStatuses: offlineColdStartScenario ? subjects.map((item) => item.status) : null,
      subjectsHttp200: offlineColdStartScenario ? subjectsHttp200BeforeOffline && subjectsAfterOfflineTransport.length >= 1 : null,
      physicalConnectivityRecovery: physicalOfflineConnectivityScenario && !physicalModule ? {
        transport: 'HTTPS over private Wi-Fi interface',
        privateSubnetAndFirstValidTokenPeerPinned: true,
        bearerOrGrantNotAcceptedByBridgeAsAuthentication: true,
        realNWPathMonitorTransitionAssertedByXCTest: true,
        backendRevalidationCount: authMeEvents.length,
        preRevalidationSubjectsHttp200: subjectsBeforePhysicalRevalidation,
        preRevalidationScheduleHttp200: schedulesBeforePhysicalRevalidation,
        postRevalidationDashboardHttp200: dashboardsAfterPhysicalRevalidation.length,
        verified: physicalConnectivityRecoveryVerified,
      } : null,
      connectivityRecovery: offlineConnectivityRecoveryScenario ? {
        transition: 'real Simulator Settings Wi-Fi ON->OFF->ON; host network untouched',
        actualSystemPathCallbackRequiredByTest: true,
        successfulAuthMeCount: authMeEvents.length,
        subjectsHttp200AfterLatestRevalidation: connectivityRevalidation.length,
        verified: connectivityRecoveryVerified,
      } : null,
      reconnect: offlineColdStartScenario ? {
        simulatedBy: 'loopback-proxy transport control and test notification; not an OS Wi-Fi transition',
        offlineTransportFailureObserved: Boolean(offlineTransportEvent),
        authMeHttp200AfterOfflineSequence: reconnectAuthMe?.sequence ?? null,
        subjectsHttp200AfterRevalidation: subjectsAfterRecovery.length,
        subjectsHttp200AfterOfflineTransport: subjectsAfterOfflineTransport.length,
        verified: reconnectRefreshVerified,
      } : null,
      scheduleRequestCount: schedules.length, scheduleHttpStatuses: retryStatuses, scheduleHttp200: schedules.some((item) => item.status === 200),
      injectedSchedule503, retryHttpSequence: retryEmptyScenario ? retryHttpSequence : null, scheduleSequences: schedules.map((item) => item.sequence),
      xctestTotal: testSummary.total, xctestPassed: testSummary.passed, xctestFailed: testSummary.failed, xcodeExitCode: xcodeExit,
    };
    json('focal-assertions.json', result);
    const validScheduleEvents = physicalModule
      ? moduleRecovery.verified
      : onlineFirstStartupScenario
      ? startupOnlineRevalidation
      : physicalOfflineConnectivityScenario
      ? schedules.some((item) => item.status === 200) && subjects.some((item) => item.status === 200) && physicalConnectivityRecoveryVerified
      : offlineConnectivityRecoveryScenario
      ? schedules.some((item) => item.status === 200) && subjects.some((item) => item.status === 200) && connectivityRecoveryVerified
      : offlineColdStartScenario
      ? schedules.some((item) => item.status === 200) && subjectsHttp200BeforeOffline && reconnectRefreshVerified
      : retryEmptyScenario
      ? schedules.length === 2 && retryHttpSequence
      : schedules.length === 1 && result.scheduleHttp200;
    if (!login || !dashboard || !validScheduleEvents) throw new Error('Observed live events do not match the selected scenario.');
    stage = 'RESULTS_PERSISTED';
    json('terminal-state.json', { runId, state: 'RESULTS_PERSISTED_CLEANUP_PENDING', stage, xcodeExitCode: xcodeExit, assertions: result });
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
    if (existsSync(evidence) && physicalOfflineConnectivityScenario) {
      try {
        persistEvents();
        persistBridgeTransportEvents();
      } catch {
        // Preserve the run result; resource cleanup remains the priority.
      }
    }
    let backendStopped = true;
    let proxyClosed = !proxy?.listening;
    if (proxy?.listening) {
      proxyClosed = await new Promise((done) => {
        proxy.close((failure) => done(!failure));
        proxy.closeAllConnections?.();
      });
    }
    if (backend && backend.exitCode === null) {
      backend.kill('SIGTERM');
      backendStopped = await new Promise((done) => { const timer = setTimeout(() => done(false), 6_000); backend.once('close', () => { clearTimeout(timer); done(true); }); });
    }
    bridgeCleanup = cleanupPhysicalBridgeTLS();
    const xctestrunTempCleanup = cleanupSecretXctestrunCopy();
    const xctestrunCleanupVerified = ['NOT_CREATED', 'REMOVED_VERIFIED'].includes(xctestrunTempCleanup);
    if (!xctestrunCleanupVerified && !error) {
      error = 'Credential-bearing xctestrun cleanup could not be verified.';
      stage = 'XCTESTRUN_TEMP_CLEANUP';
      json('terminal-state.json', { runId, state: 'CLEANUP_FAILED', stage, error });
    }
    let derivedDataState = 'NOT_CREATED';
    if (existsSync(derivedData)) {
      verifyOwnedDirectory(evidence);
      verifyOwnedDirectory(derivedData);
      contained(derivedData, evidence);
      if (!xctestrunCleanupVerified) {
        derivedDataState = 'PRESERVED_XCTESTRUN_CLEANUP_UNVERIFIED';
      } else if (executableSha256) {
        rmSync(derivedData, { recursive: true });
        derivedDataState = !existsSync(derivedData) ? 'REMOVED_AFTER_HASH_VERIFIED' : 'REMOVE_NOT_VERIFIED';
      } else {
        derivedDataState = 'PRESERVED_HASH_PENDING';
      }
    }
    let postgresCleanup;
    try {
      postgresCleanup = exactCleanup();
    } catch {
      postgresCleanup = { postgres: 'CLEANUP_FAILED', postgresVerified: false };
    }
    const tlsCleanupVerified = !physicalOfflineConnectivityScenario || ['NOT_CREATED', 'REMOVED_VERIFIED'].includes(bridgeCleanup);
    const postgresCleanupVerified = postgresCleanup.postgresVerified === true
      && ['NOT_CREATED', 'ALREADY_ABSENT', 'REMOVED_VERIFIED'].includes(postgresCleanup.postgres);
    const successfulTerminalRequiresDerivedDataRemoval = xcodeExit === 0 && executableSha256 !== null;
    const derivedDataCleanupVerified = !successfulTerminalRequiresDerivedDataRemoval || derivedDataState === 'REMOVED_AFTER_HASH_VERIFIED';
    const cleanupVerified = backendStopped && proxyClosed && xctestrunCleanupVerified && tlsCleanupVerified
      && postgresCleanupVerified && derivedDataCleanupVerified;
    const cleanup = { runId, backendStopped, backendExitCode: backendProcessResult?.exitCode ?? null, backendSignal: backendProcessResult?.signal ?? null, proxyClosed, xctestrunTemporaryCopy: xctestrunTempCleanup, tlsPrivateTemporaryMaterial: physicalOfflineConnectivityScenario ? bridgeCleanup : null, tlsCleanupVerified, derivedData: derivedDataState, derivedDataCleanupVerified, executableSha256Persisted: Boolean(executableSha256 && existsSync(join(evidence, 'executable-provenance.json'))), postgres: postgresCleanup, postgresCleanupVerified, cleanupVerified, finishedAt: new Date().toISOString() };
    if (!cleanupVerified) {
      error = 'A run-owned resource cleanup could not be verified.';
      stage = 'CLEANUP_VERIFICATION';
      process.exitCode = 1;
      json('terminal-state.json', { runId, state: 'CLEANUP_FAILED', stage, error });
      terminalStatePersisted = true;
    } else if (testStarted && xcodeExit === 0 && !error) {
      stage = 'COMPLETED_AFTER_VERIFIED_CLEANUP';
      json('terminal-state.json', { runId, state: 'COMPLETED', stage, xcodeExitCode: xcodeExit, assertions: result, cleanupVerified: true });
      terminalStatePersisted = true;
    }
    if (existsSync(evidence)) {
      json('cleanup.json', cleanup);
      const manifest = {
        runId,
        task: wireFormatOnly ? 'LS-SP02-05 Schedule wire format diagnostic only' : offlineColdStartScenario || offlineConnectivityRecoveryScenario || physicalOfflineConnectivityScenario ? physicalTask : 'LS-SP01-07 iOS Horarios only',
        scenario: physicalOfflineConnectivityScenario ? physicalScenario : offlineConnectivityRecoveryScenario ? 'subjects-schedule-real-simulator-wifi-recovery' : onlineFirstStartupScenario ? 'online-first-startup-requires-validation' : offlineColdStartScenario ? 'subjects-schedule-authorized-offline-active-session' : retryEmptyScenario ? 'schedule-503-retry-empty' : 'schedule-populated',
        state: stage === 'CLEANUP_VERIFICATION' ? 'CLEANUP_FAILED' : wireFormatOnly && !error ? 'DIAGNOSTIC_ONLY_NOT_ACCEPTANCE_PASS' : preflightOnly ? 'PREFLIGHT_ONLY' : diagnoseBackendOnly && !error ? 'DIAGNOSTIC_READY' : error ? (testStarted ? 'TEST_FAILED_OR_INCOMPLETE' : 'BLOCKED_BEFORE_TEST') : 'COMPLETED',
        error, stage, backendProcess: backendProcessResult, backendSpawnErrorCode, isolatedDependency: isolatedDependency?.metadata ?? null, candidate: (() => { try { return candidateState(); } catch { return { status: 'UNAVAILABLE_AFTER_RUNNER_ERROR' }; } })(), deviceId: physicalOfflineConnectivityScenario ? 'authorized physical test device (identifier omitted)' : deviceId, selector, testStarted, xcodeExitCode: xcodeExit, executableSha256,
        httpEventsSha256: existsSync(join(evidence, 'http-events.json')) ? fileSha(join(evidence, 'http-events.json')) : null,
        bridgeTransportEventsSha256: existsSync(join(evidence, 'bridge-transport-events.json')) ? fileSha(join(evidence, 'bridge-transport-events.json')) : null,
        xctestrunInjectionSha256: existsSync(join(evidence, 'xctestrun-injection.json')) ? fileSha(join(evidence, 'xctestrun-injection.json')) : null,
        cleanup, physicalDeviceChecks, prohibitedResources: [],
      };
      json('run-manifest.json', manifest);
      protectTree(evidence);
      if (preflightOnly && !error) process.stdout.write(`LS-SP01-07 iOS preflight complete; runId=${runId}; no services or tests started.\n`);
      if (diagnoseBackendOnly && !error) process.stdout.write(`${wireFormatOnly ? 'LS-SP02-05 Schedule wire-format diagnostic' : 'LS-SP01-07 iOS Backend diagnostic'} complete; runId=${runId}; testStarted=false.\n`);
    }
  }
  if (error) {
    process.stderr.write(`LS-SP01-07 iOS blocked/failed; runId=${runId}; ${error}\n`);
    process.exitCode = 1;
  } else if (preflightOnly) {
    process.stdout.write(`LS-SP01-07 iOS preflight complete; runId=${runId}; no services or tests started.\n`);
  } else if (diagnoseBackendOnly) {
    process.stdout.write(`LS-SP01-07 iOS Backend diagnostic complete; runId=${runId}; testStarted=false.\n`);
  } else {
    process.stdout.write(`${physicalModule ? `LS-SP02 iOS physical recovery (${physicalModule})` : physicalOfflineConnectivityScenario ? 'LS-SP02-05 iOS physical offline connectivity focal' : 'LS-SP01-07 iOS schedule focal'} complete; runId=${runId}; cleanup verified.\n`);
  }
}

if (process.argv.includes('--offline-diagnostic-parser-self-test')) {
  const valid = Buffer.from('{"event":"snapshot_read_result","fields":{"scopeMatched":true,"authorized":true,"decryptionSucceeded":false}}', 'utf8');
  const invalid = [
    Buffer.from('{not-json', 'utf8'),
    Buffer.from('{"event":"unknown","fields":{}}', 'utf8'),
    Buffer.from('{"event":"snapshot_read_result","fields":{"scopeMatched":true,"authorized":true,"decryptionSucceeded":"yes"}}', 'utf8'),
    Buffer.from('{"event":"snapshot_read_result","fields":{"scopeMatched":true,"authorized":true,"decryptionSucceeded":false,"payload":"x"}}', 'utf8'),
    Buffer.from('{"event":"snapshot_read_result","fields":{"scopeMatched":true,"authorized":true,"decryptionSucceeded":false},"extra":true}', 'utf8'),
    Buffer.alloc(1025, 0x61),
  ];
  const pass = parseOfflineDiagnosticBody(valid)?.event === 'snapshot_read_result'
    && invalid.every((body) => parseOfflineDiagnosticBody(body) === null);
  process.stdout.write(`offline diagnostic parser ${pass ? 'PASS' : 'FAIL'}; valid=1 rejected=${invalid.length}\n`);
  process.exitCode = pass ? 0 : 1;
} else {
  await main();
}

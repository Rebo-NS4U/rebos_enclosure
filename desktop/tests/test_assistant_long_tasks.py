"""Silence must not cancel ACP work or suppress its eventual updates."""
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]
SCENARIO = r'''
const assert = require('node:assert/strict');
const vm = require('node:vm');
const source = require('node:fs').readFileSync(process.argv[1], 'utf8');
function extract(name) {
    const start = source.indexOf('    function ' + name + '(');
    const end = source.indexOf('\n    }', start) + 6;
    assert(start >= 0 && end > start);
    return source.slice(start, end);
}
const context = {
    agentTurnActive: true, turnFailureHandled: false, questionRequests: [],
    pendingPermissions: {}, statusText: 'Running', currentSessionId: 'session',
    suppressReplay: false, restarts: 0, received: [],
    failActiveTurn() { throw Error('inactivity cancelled live work'); },
    queueAssistantText(update) { context.received.push(update.content); },
    flushAssistantText() {},
    handleCodexResumeWarning() { return false; },
};
context.turnWatchdog = {restart() { context.restarts++; }};
vm.createContext(context);
vm.runInContext(extract('checkTurnInactivity') + extract('handleSessionUpdate'), context);
// Repeated silent intervals, including a detached relay, preserve the live turn.
for (let i = 0; i < 10; i++) {
    context.bridgeAttached = i % 2 === 0;
    vm.runInContext('checkTurnInactivity()', context);
    assert.match(context.statusText, /Waiting for task progress/);
    assert.equal(context.agentTurnActive, true);
    assert.equal(context.turnFailureHandled, false);
}
vm.runInContext(`handleSessionUpdate({sessionId:'session', update: {
    sessionUpdate:'agent_message_chunk', content:'late result'
}})`, context);
assert.deepEqual(context.received, ['late result']);
assert.equal(context.restarts, 1);
assert.equal(context.statusText, 'Responding…');
for (const overrides of [
    {agentTurnActive:false}, {turnFailureHandled:true},
    {questionRequests:[{}]}, {pendingPermissions:{1:{}}}
]) {
    Object.assign(context, {agentTurnActive:true, turnFailureHandled:false,
        questionRequests:[], pendingPermissions:{}, statusText:'unchanged'}, overrides);
    vm.runInContext('checkTurnInactivity()', context);
    assert.equal(context.statusText, 'unchanged');
}
'''

RELOAD = r'''
const assert = require('node:assert/strict');
const vm = require('node:vm');
const source = require('node:fs').readFileSync(process.argv[1], 'utf8');
const start = source.indexOf('    function applyOpenCodeProcesses(');
const fn = source.slice(start, source.indexOf('\n    }', start) + 6);
assert(start >= 0);
// The attach handler must probe for surviving runs after a shell reload.
assert.match(source, /bridgeAttached = true;\s*\/\/[^\n]*\n[^\n]*\n\s*if \(usesOpenCodeModes && !openCodeProcesses\.running\)\s*openCodeProcesses\.running = true;/);
const context = {openCodeActiveMode: '', openCodeActiveSince: 0, openCodeLastMode: '',
    openCodeActiveToolId: '', openCodeResumePending: false, isBusy: false,
    sessionReady: false, openCodeNow: 0, refreshPlanUsage() {}};
vm.createContext(context);
vm.runInContext(fn, context);
vm.runInContext(`applyOpenCodeProcesses("42 opencode run --standalone --agent quick x")`, context);
assert.equal(context.openCodeActiveMode, 'quick');
assert.equal(context.openCodeResumePending, true);
// A run seen during a live turn does not arm the resume prompt itself.
Object.assign(context, {openCodeActiveMode: '', openCodeResumePending: false, isBusy: true});
vm.runInContext(`applyOpenCodeProcesses("42 opencode run --agent ui x")`, context);
assert.equal(context.openCodeResumePending, false);
'''


@unittest.skipUnless(shutil.which('node'), 'Node.js required')
class AssistantLongTasksTest(unittest.TestCase):
    def test_silence_preserves_turn_and_late_updates(self):
        for app in ('assistant', 'shell'):
            with self.subTest(app=app):
                result = subprocess.run(['node', '-e', SCENARIO, str(
                    ROOT / 'system/apps' / app / 'modules/services/AiSession.qml'
                )], check=False, capture_output=True, text=True)
                self.assertEqual(result.returncode, 0, result.stderr)

    def test_reload_restores_surviving_opencode_run(self):
        result = subprocess.run(['node', '-e', RELOAD, str(
            ROOT / 'system/apps/assistant/modules/services/AiSession.qml'
        )], check=False, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)

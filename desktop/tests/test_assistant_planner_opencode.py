"""Check the combined Planner + OpenCode backend: agent ids, workflow variant and UI surfaces."""
from pathlib import Path
import shutil
import subprocess
import unittest

ROOT = Path(__file__).resolve().parents[2]
ASSISTANT = ROOT / 'system/apps/assistant'


def qml_property_block_to_js(source: str, first: str, last: str) -> str:
    """Extract the QML property declarations between two markers as plain JavaScript."""
    start = source.index(first)
    end = source.index(last, start)
    out = []
    for line in source[start:end].splitlines():
        stripped = line.strip()
        if stripped.startswith('readonly property string '):
            name, _, value = stripped[len('readonly property string '):].partition(': ')
            out.append(f'const {name} = {value}')
        else:
            out.append(line)
    return '\n'.join(out)


class PlannerOpenCodeTests(unittest.TestCase):
    def test_service_defines_both_planner_backends(self):
        source = (ASSISTANT / 'modules/services/AiSession.qml').read_text()
        self.assertIn('id: "claude-opencode"', source)
        self.assertIn('id: "codex-opencode"', source)
        self.assertIn('readonly property bool isPlannerOpenCode', source)
        self.assertIn('function setPlanner(', source)
        self.assertIn('readonly property string plannerName', source)
        # codex-opencode must never count as a Claude backend (no system-prompt append).
        self.assertNotIn('isClaude: currentAgentId === "codex-opencode"', source)

    @unittest.skipUnless(shutil.which('node'), 'Node.js needed to exercise QML JavaScript')
    def test_codex_workflow_drops_claude_only_opus_escalation(self):
        source = (ASSISTANT / 'modules/services/AiSession.qml').read_text()
        script = qml_property_block_to_js(
            source,
            '    readonly property string claudeOpenCodeWorkflow: ',
            '\n    readonly property string promptWriterWorkflow') + """
if (!claudeOpenCodeWorkflow.startsWith('Claude + OpenCode workflow:')) throw Error('claude workflow header changed');
if (!claudeOpenCodeWorkflow.includes('model "opus"')) throw Error('claude workflow lost its opus escalation');
if (!codexOpenCodeWorkflow.startsWith('Codex + OpenCode workflow:')) throw Error('codex workflow header not renamed');
if (!codexOpenCodeWorkflow.includes('Codex usage is the scarce budget')) throw Error('scarce budget line not renamed');
if (codexOpenCodeWorkflow.includes('model "opus"') || codexOpenCodeWorkflow.includes('Escalate to Opus'))
    throw Error('codex workflow kept the Claude-only opus escalation');
if (codexOpenCodeWorkflow.includes('Claude usage is the scarce budget')) throw Error('claude budget line survived');
"""
        subprocess.run(['node', '-e', script], check=True, capture_output=True)

    def test_backend_menu_has_single_combined_entry(self):
        source = (ASSISTANT / 'modules/sidebar/AssistantSidebar.qml').read_text()
        self.assertEqual(source.count('text: "Planner + OpenCode"'), 1)
        self.assertNotIn('text: "Codex + OpenCode"', source)
        self.assertNotIn('text: "Claude + OpenCode"', source)
        # The combined entry stays selected for both planner agent ids.
        self.assertIn('=== "claude-opencode" || Ai.activeSession.currentAgentId === "codex-opencode"', source)
        # The planner tab shows whichever planner is active.
        self.assertIn('session.isPlannerOpenCode', source)
        self.assertIn('session.plannerName', source)

    def test_planner_tab_tooltip_uses_its_session_binding(self):
        source = (ASSISTANT / 'modules/sidebar/AssistantSidebar.qml').read_text()
        self.assertIn('tooltipText: claudeTab.session.plannerName + ": planner and reviewer"', source)
        self.assertIn('description: "Shows the chat. " + claudeTab.session.plannerName', source)

    def test_planner_switch_group_exists(self):
        source = (ASSISTANT / 'modules/sidebar/AssistantSessionOptions.qml').read_text()
        self.assertIn('assistantPlannerSwitch', source)
        self.assertIn('setPlanner(', source)
        self.assertIn('name === "Codex" ? "codex-opencode" : "claude-opencode"', source)
        self.assertIn('setPlanner(plannerId)', source)
        self.assertIn('Planner · ', source)

    def test_planner_switch_accepts_names_and_backend_ids(self):
        source = (ASSISTANT / 'modules/services/AiSession.qml').read_text()
        self.assertIn('choice === "codex" || choice === "codex-opencode"', source)
        self.assertIn('choice === "claude" || choice === "claude-opencode"', source)
        self.assertIn('if (!id) return;', source)


if __name__ == '__main__':
    unittest.main()

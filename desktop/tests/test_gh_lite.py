import importlib.util
import io
import json
from contextlib import redirect_stdout
from pathlib import Path
import unittest
from unittest import mock

SCRIPT = Path(__file__).resolve().parents[2] / 'system/apps/assistant/scripts/gh_lite.py'
spec = importlib.util.spec_from_file_location('gh_lite', SCRIPT)
gh = importlib.util.module_from_spec(spec)
spec.loader.exec_module(gh)


def call(argv, outputs):
    seen = []

    def fake(args, check=True):
        seen.append(args)
        return outputs(args)

    buffer = io.StringIO()
    with mock.patch.object(gh, 'run', fake), redirect_stdout(buffer):
        code = gh.main(argv)
    return code, buffer.getvalue(), seen


class GhLiteTest(unittest.TestCase):
    def test_issues_are_one_line_each(self):
        rows = [{'number': 3, 'title': 'Fix it', 'labels': [{'name': 'bug'}]},
                {'number': 4, 'title': 'Add it', 'labels': []}]
        _, out, seen = call(['issues', '--limit', '2', '--repo', 'a/b'], lambda a: json.dumps(rows))
        self.assertEqual(out, '#3 Fix it [bug]\n#4 Add it\n')
        self.assertIn('2', seen[0])
        self.assertEqual(seen[0][-2:], ['--json', 'number,title,labels'][-2:])

    def test_issue_body_is_trimmed_and_comments_stripped(self):
        item = {'number': 1, 'title': 'T', 'state': 'OPEN', 'labels': [],
                'body': '<!-- template -->' + 'x' * 5000}
        _, out, _ = call(['issue', '1', '--chars', '100'], lambda a: json.dumps(item))
        self.assertLess(len(out), 220)
        self.assertNotIn('template', out)
        self.assertIn('+4900 chars', out)

    def test_checks_show_only_unhealthy(self):
        rows = [{'name': 'lint', 'bucket': 'pass', 'link': ''},
                {'name': 'unit', 'bucket': 'fail', 'link': 'https://x/actions/runs/99/job/1'}]
        _, out, _ = call(['checks'], lambda a: json.dumps(rows))
        self.assertIn('fail unit run=99', out)
        self.assertNotIn('lint', out.split('summary')[0])
        self.assertIn('summary: 1 fail, 1 pass', out)

    def test_bad_input_exits_without_running_gh(self):
        with self.assertRaises(SystemExit):
            call(['comment', '5'], lambda a: '')
        with self.assertRaises(SystemExit):
            call(['issues', '--limit', 'x'], lambda a: '')
        code, _, seen = call(['nope'], lambda a: '')
        self.assertEqual((code, seen), (2, []))


if __name__ == '__main__':
    unittest.main()

#!/usr/bin/env python3
"""Run a release command with the GitHub credential already used by git."""
import os
import subprocess
import sys

if len(sys.argv) < 2:
    raise SystemExit('Usage: scripts/github-auth.py COMMAND [ARGUMENTS]')
environment = dict(os.environ, GIT_TERMINAL_PROMPT='0', GH_PROMPT_DISABLED='1')
if not environment.get('GH_TOKEN'):
    status = subprocess.run(['gh', 'auth', 'status', '--hostname', 'github.com'],
                            env=environment, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    if status.returncode:
        result = subprocess.run(['git', 'credential', 'fill'],
                                input=b'protocol=https\nhost=github.com\npath=matthewjrallen/unmoor.git\n\n',
                                env=environment, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL)
        for line in result.stdout.splitlines():
            if line.startswith(b'password='):
                environment['GH_TOKEN'] = line.partition(b'=')[2].decode()
                break
os.execvpe(sys.argv[1], sys.argv[1:], environment)

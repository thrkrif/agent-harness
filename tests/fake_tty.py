"""가짜 터미널(pty)에서 명령을 실행하고, 답 한 줄을 입력한다. upgrade.sh 의 확인 질문을 테스트하는 데 쓴다.

    python3 -I tests/fake_tty.py <답> <명령> [인자...]
"""
import os
import pty
import sys

answer = sys.argv[1].encode() + b"\n"
pid, fd = pty.fork()
if pid == 0:
    os.execvp(sys.argv[2], sys.argv[2:])
os.write(fd, answer)
out = b""
while True:
    try:
        data = os.read(fd, 4096)
    except OSError:
        break
    if not data:
        break
    out += data
_, status = os.waitpid(pid, 0)
sys.stdout.buffer.write(out)
sys.exit(os.WEXITSTATUS(status) if os.WIFEXITED(status) else 1)

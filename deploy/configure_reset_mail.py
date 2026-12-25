"""Install a verified Gmail app password on a DentStudy host via SSH stdin.

Run locally from a trusted terminal. Never put a password on a command line.
Usage: python3 deploy/configure_reset_mail.py sender@gmail.com ssh user@host
"""
import getpass
import json
import inspect
import re
import shlex
import subprocess
import sys


def main():
    if len(sys.argv) < 4 or sys.argv[2] != 'ssh' or not re.fullmatch(
            r'[a-z0-9.]+@gmail\.com', sys.argv[1]):
        raise SystemExit(__doc__)
    if not sys.stdin.isatty() or not sys.stdout.isatty():
        raise SystemExit('请在本机终端中运行。')
    address = sys.argv[1]
    print(f'为 DENTSTUDY 配置自动发信，发件邮箱为 {address}。')
    print('请使用 Google 生成的 16 位应用专用密码。请勿输入 Google 登录密码。')
    print('输入时不会回显。按回车后将通过 SSH 提交给主站，验证成功后保存在服务器受限文件中。')
    password = ''.join(getpass.getpass('应用专用密码 > ').split())
    if not re.fullmatch(r'[a-zA-Z0-9]{16}', password):
        raise SystemExit('格式不匹配，未保存。')
    script = inspect.getsource(install) + '\ninstall()\n'
    result = subprocess.run([*sys.argv[2:], 'python3.11 -B -c ' + shlex.quote(script)],
                            input=json.dumps([address, password]).encode())
    if result.returncode:
        raise SystemExit('未确认配置成功，请检查网络和授权。不要将应用专用密码发给任何人。')


def install():
    import os
    import json
    import smtplib
    import ssl
    import tempfile
    import time
    import secrets
    import sys
    from pathlib import Path

    address, password = json.load(sys.stdin)
    for i in range(3):
        try:
            client = smtplib.SMTP('smtp.gmail.com', 587, timeout=10)
            try:
                client.starttls(context=ssl.create_default_context())
                client.login(address, password)
            finally:
                client.close()
            break
        except smtplib.SMTPAuthenticationError:
            sys.exit('Google 未接受应用专用密码，原有配置未变。')
        except (OSError, smtplib.SMTPException):
            if i == 2:
                sys.exit('暂时无法连接 Google，原有配置未变。')
            time.sleep(2)

    os.umask(0o077)
    dest = Path('/etc/dentstudy/reset-mail.json')
    dest.parent.mkdir(exist_ok=True, mode=0o700)
    if dest.parent.is_symlink() or dest.parent.stat().st_mode & 0o022 or dest.parent.stat().st_uid != os.geteuid():
        sys.exit('配置目录的所有权或权限不符合要求。')
    with tempfile.NamedTemporaryFile(dir=dest.parent, mode='w', delete=False) as f:
        json.dump(dict(sender=address, app_password=password, rate_key=secrets.token_hex(32)), f)
        f.flush()
        os.fsync(f.fileno())
    os.replace(f.name, dest)
    print('Google 已验证发信账号。DENTSTUDY 发信配置已保存，主站会自动读取。')


if __name__ == "__main__":
    main()

"""Confirm the bundled login helper can begin OAuth without an installed CLI. No browser or real account is used."""
import subprocess, tempfile, pathlib, os, re
from urllib.parse import urlparse
from pathlib import Path
helper=Path(".build/CodexDeck.app/Contents/Helpers/cli-proxy-api").resolve()
with tempfile.TemporaryDirectory() as temp:
    p=Path(temp)
    auth=p/"credentials"
    auth.mkdir()
    config=p/"config.yaml"
    config.write_text(f'''config-version: 8
server:
  host: "127.0.0.1"
  port: 18317
management:
  disable-control-panel: true
  disable-auto-update-panel: true
oauth:
  auth-dir: "{auth}"
''')
    proc=subprocess.Popen([helper,"-config",config,"-local-model","-codex-login","-no-browser"],cwd=temp,
      env={"HOME":temp,"PATH":"/usr/bin:/bin:/usr/sbin:/sbin","TMPDIR":temp,"LANG":"en_US.UTF-8"},
      stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.STDOUT)
    try: out=proc.communicate(timeout=3)[0]
    except subprocess.TimeoutExpired:
        proc.terminate()
        out=proc.communicate(timeout=6)[0]
    hosts={urlparse(url.decode()).hostname for url in re.findall(rb'https://[^\s]+',out)}
    assert 'auth.openai.com' in hosts,'No login URL generated. Verify that the OAuth callback port is available.'
    print("PASS bundled browser sign-in reaches the authorization URL with no CLI installed")

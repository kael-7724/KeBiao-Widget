# 在本机开几种协议的代理节点，并把它们做成一份订阅，给模拟器里的 App 测
set -e
cd "$(dirname "$0")"
gh release download v1.19.36 -R MetaCubeX/mihomo -p 'mihomo-darwin-arm64-v1.19.36.gz' -O m.gz && gunzip -f m.gz && chmod +x m
openssl req -x509 -newkey rsa:2048 -nodes -keyout k.pem -out c.pem -days 30 -subj /CN=test.local 2>/dev/null
nohup ./m -d . -f srv.yaml > srv.log 2>&1 &
cat > serve.py <<'P'
from http.server import *
class H(SimpleHTTPRequestHandler):
    def end_headers(self):
        self.send_header('subscription-userinfo','upload=0; download=10737418240; total=107374182400; expire=1798761600'); super().end_headers()
HTTPServer(('127.0.0.1',8099),H).serve_forever()
P
nohup python3 serve.py > /dev/null 2>&1 &
sleep 4; curl -sf http://localhost:8099/sub.yaml | head -3; tail -3 srv.log

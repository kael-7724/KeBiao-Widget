package core

import (
	"encoding/base64"
	"encoding/json"
	"fmt"
	"net/http"
	"net/http/httptest"
	"os"
	"strings"
	"testing"
)

const uuid = "9d0cb9d0-964f-4ef6-897d-6c6b3ccf9e68"

func vm(ps, port, net, path string) string {
	b, _ := json.Marshal(map[string]string{"v": "2", "ps": ps, "add": "127.0.0.2", "port": port, "id": uuid, "aid": "0", "net": net, "path": path, "type": "none", "host": "", "tls": ""})
	return "vmess://" + base64.StdEncoding.EncodeToString(b)
}

func parse(t *testing.T, s string) []node {
	j, err := Parse(s)
	if err != nil {
		t.Fatal(err)
	}
	var n []node
	json.Unmarshal([]byte(j), &n)
	return n
}

func TestParse(t *testing.T) {
	links := strings.Join([]string{
		"ss://" + base64.StdEncoding.EncodeToString([]byte("aes-128-gcm:pw")) + "@1.2.3.4:21001#%F0%9F%87%AD%F0%9F%87%B0%20HK%2001",
		"trojan://pw@1.2.3.4:443?sni=a.com#剩余流量：12GB", vm("JP", "443", "ws", "/ws"), "garbage", "hysteria2://pw@h.com:443?insecure=1#HY",
	}, "\n")
	for _, s := range []string{links, base64.StdEncoding.EncodeToString([]byte(links)), "\ufeff" + links} {
		n := parse(t, s)
		if len(n) != 3 || n[0].Name != "🇭🇰 HK 01" || n[1].Type != "vmess" || n[2].Server != "h.com" {
			t.Fatalf("%+v", n)
		}
	}
	y := parse(t, "port: 7890\nproxies:\n  - {name: A, type: ss, server: 1.1.1.1, port: 1, cipher: aes-128-gcm, password: p}\n  - name: 套餐到期：2027\n    type: ss\n    server: 1.1.1.1\n    port: 1\n  - {name: A, type: ss, server: 1.1.1.1, port: 1, cipher: aes-128-gcm, password: p}\n")
	if len(y) != 1 {
		t.Fatalf("%+v", y)
	}
	for _, s := range []string{"", "<html>403</html>", "proxies:\n\t- bad", "proxies: []"} {
		if _, err := Parse(s); err == nil {
			t.Fatal("应该报错", s)
		}
	}
}

func TestProbe(t *testing.T) {
	if os.Getenv("NODES") == "" {
		t.Skip()
	}
	echo := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { fmt.Fprint(w, "fl=1\nip=203.0.113.9\nloc=HK\n") }))
	bad := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { fmt.Fprint(w, "<html>") }))
	y := `proxies:
- {name: ss, type: ss, server: 127.0.0.2, port: 21001, cipher: aes-128-gcm, password: pw}
- {name: ss22, type: ss, server: 127.0.0.2, port: 21002, cipher: 2022-blake3-aes-128-gcm, password: "AAECAwQFBgcICQoLDA0ODw=="}
- {name: vmess, type: vmess, server: 127.0.0.2, port: 21003, uuid: UU, alterId: 0, cipher: auto}
- {name: vmessws, type: vmess, server: 127.0.0.2, port: 21004, uuid: UU, alterId: 0, cipher: auto, network: ws, ws-opts: {path: /ws}}
- {name: trojan, type: trojan, server: 127.0.0.2, port: 21005, password: pw, skip-cert-verify: true}
- {name: vless, type: vless, server: 127.0.0.2, port: 21006, uuid: UU, tls: true, servername: test.local, skip-cert-verify: true, client-fingerprint: chrome}
- {name: hy2, type: hysteria2, server: 127.0.0.2, port: 21007, password: pw, skip-cert-verify: true}
- {name: tuic, type: tuic, server: 127.0.0.2, port: 21008, uuid: UU, password: pw, skip-cert-verify: true, alpn: [h3]}
- {name: anytls, type: anytls, server: 127.0.0.2, port: 21009, password: pw, skip-cert-verify: true}
`
	for _, n := range append(parse(t, strings.ReplaceAll(y, "UU", uuid)), parse(t, vm("linkvmess", "21004", "ws", "/ws")+"\nss://"+base64.StdEncoding.EncodeToString([]byte("aes-128-gcm:pw"))+"@127.0.0.2:21001#linkss\nss://"+base64.StdEncoding.EncodeToString([]byte("aes-128-gcm:pw"))+"@node.test.local:21001#域名节点\nhysteria2://pw@node.test.local:21007?insecure=1#域名HY2")...) {
		got := Probe(n.Raw, bad.URL+" "+echo.URL, 5000)
		t.Log(n.Name, got)
		if !strings.Contains(got, `"ip":"203.0.113.9","loc":"HK"`) {
			t.Error(n.Name, "失败")
		}
	}
	for _, c := range [][2]string{
		{`{"name":"x","type":"ss","server":"127.0.0.2","port":1,"cipher":"aes-128-gcm","password":"p"}`, "服务器拒绝连接"},
		{`{"name":"x","type":"nope","server":"127.0.0.2","port":1}`, "不支持这种节点"},
		{`{"name":"x","type":"trojan","server":"127.0.0.2","port":21005,"password":"pw"}`, "证书不对"},
		{`{"name":"x","type":"ss","server":"no-such.invalid","port":1,"cipher":"aes-128-gcm","password":"p"}`, "域名解析失败"},
		{`{"name":"x","type":"ss","server":"127.0.0.2","port":21001,"cipher":"aes-128-gcm","password":"wrong"}`, ""},
		{`not json`, "连不上"},
	} {
		if got := Probe(c[0], echo.URL, 2500); !strings.Contains(got, `"err":"`+c[1]) {
			t.Error(got, "应为", c[1])
		} else {
			t.Log(got)
		}
	}
}

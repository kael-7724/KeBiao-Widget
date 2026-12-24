// Package core 解析订阅、逐个连上节点看出口 IP。协议实现来自 mihomo（GPL-3.0）。
package core

import (
	"context"
	"crypto/sha256"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net"
	"net/http"
	"regexp"
	"runtime/debug"
	"strings"
	"syscall"
	"time"

	"github.com/metacubex/mihomo/adapter"
	"github.com/metacubex/mihomo/common/convert"
	C "github.com/metacubex/mihomo/constant"
	"github.com/metacubex/mihomo/log"
	"gopkg.in/yaml.v3"
)

func init() { log.SetLevel(log.SILENT) }

type node struct {
	Key    string `json:"key"`
	Name   string `json:"name"`
	Type   string `json:"type"`
	Server string `json:"server"`
	Raw    string `json:"raw"`
}

// 机场常把流量、到期、公告写成假节点
var notNode = regexp.MustCompile(`剩余|流量[:：]|到期|过期|套餐|官网|网址|重置|订阅|公告|客服|群组|频道|(?i:expire|traffic|remaining|website|telegram)`)

// Parse 认得 Clash 配置（YAML）和各种分享链接（可以是 Base64），返回节点的 JSON 数组
func Parse(text string) (out string, err error) {
	defer rescue(&err)
	text = strings.TrimSpace(strings.TrimPrefix(text, "\ufeff"))
	var list []map[string]any
	var y struct {
		Proxies []map[string]any `yaml:"proxies"`
	}
	if strings.Contains(text, "proxies:") {
		if e := yaml.Unmarshal([]byte(text), &y); e != nil {
			return "", errors.New("配置文件的格式有问题")
		}
		list = y.Proxies
	}
	if len(list) == 0 {
		list, _ = convert.ConvertsV2Ray([]byte(text))
	}
	nodes, seen := []node{}, map[string]bool{}
	for _, m := range list {
		name, kind, server := str(m["name"]), str(m["type"]), str(m["server"])
		if server == "" || kind == "" || notNode.MatchString(name) || server == "127.0.0.1" || server == "0.0.0.0" {
			continue
		}
		raw, e := json.Marshal(m)
		if e != nil {
			continue
		}
		h := sha256.Sum256([]byte(kind + "|" + server + "|" + str(m["port"]) + "|" + name))
		n := node{hex.EncodeToString(h[:6]), name, kind, server, string(raw)}
		if !seen[n.Key] {
			seen[n.Key] = true
			nodes = append(nodes, n)
		}
	}
	if len(nodes) == 0 {
		return "", errors.New("里面没有找到节点")
	}
	b, err := json.Marshal(nodes)
	return string(b), err
}

type result struct {
	IP  string `json:"ip,omitempty"`
	Loc string `json:"loc,omitempty"`
	MS  int64  `json:"ms,omitempty"`
	Err string `json:"err,omitempty"`
	Why string `json:"why,omitempty"` // 原始报错，排查问题时看
}

// Probe 通过一个节点访问 urls（空格分隔，依次尝试），返回出口 IP。urls 里的页面要返回 cdn-cgi/trace 那种 ip=… 或一行 IP
func Probe(raw string, urls string, timeoutMS int) string {
	r := probe(raw, strings.Fields(urls), time.Duration(timeoutMS)*time.Millisecond)
	b, _ := json.Marshal(r)
	return string(b)
}

func probe(raw string, urls []string, limit time.Duration) (r result) {
	var err error
	defer func() {
		if err != nil {
			r = result{Err: human(err), Why: short(err.Error())}
		}
	}()
	defer rescue(&err)
	m := map[string]any{}
	d := json.NewDecoder(strings.NewReader(raw))
	d.UseNumber()
	if err = d.Decode(&m); err != nil {
		return
	}
	p, e := adapter.ParseProxy(plain(m).(map[string]any))
	if e != nil {
		err = errUnsupported
		return
	}
	defer p.Close()
	client := &http.Client{Transport: &http.Transport{
		DisableKeepAlives: true,
		DialContext: func(ctx context.Context, _, addr string) (net.Conn, error) {
			meta := &C.Metadata{NetWork: C.TCP, Type: C.INNER}
			if e := meta.SetRemoteAddress(addr); e != nil {
				return nil, e
			}
			return p.DialContext(ctx, meta)
		},
	}, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	for _, u := range urls {
		if r, err = ask(client, u, limit); err == nil {
			return
		}
	}
	return
}

func ask(c *http.Client, url string, limit time.Duration) (result, error) {
	ctx, cancel := context.WithTimeout(context.Background(), limit)
	defer cancel()
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return result{}, err
	}
	t := time.Now()
	res, err := c.Do(req)
	if err != nil {
		return result{}, err
	}
	defer res.Body.Close()
	ms := time.Since(t).Milliseconds()
	b, err := io.ReadAll(io.LimitReader(res.Body, 4096))
	if err != nil {
		return result{}, err
	}
	r := result{MS: ms, IP: strings.TrimSpace(string(b))}
	for _, l := range strings.Split(string(b), "\n") {
		if v, ok := strings.CutPrefix(l, "ip="); ok {
			r.IP = strings.TrimSpace(v)
		}
		if v, ok := strings.CutPrefix(l, "loc="); ok {
			r.Loc = strings.TrimSpace(v)
		}
	}
	if net.ParseIP(r.IP) == nil {
		return result{}, errors.New("no ip")
	}
	return r, nil
}

// Free 一轮测完后把内存还给系统
func Free() { debug.FreeOSMemory() }

var errUnsupported = errors.New("unsupported")

func human(err error) string {
	var dns *net.DNSError
	switch s := strings.ToLower(err.Error()); {
	case errors.Is(err, errUnsupported):
		return "不支持这种节点"
	case errors.As(err, &dns), strings.Contains(s, "no such host"), strings.Contains(s, "couldn't find ip"):
		return "域名解析失败"
	case errors.Is(err, syscall.ECONNREFUSED):
		return "服务器拒绝连接"
	case errors.Is(err, context.DeadlineExceeded), strings.Contains(s, "timeout"), strings.Contains(s, "deadline"):
		return "超时"
	case strings.Contains(s, "certificate"), strings.Contains(s, "x509"):
		return "证书不对"
	default:
		return "连不上"
	}
}

func short(s string) string {
	if r := []rune(s); len(r) > 160 {
		return string(r[len(r)-160:])
	}
	return s
}

func rescue(err *error) {
	if p := recover(); p != nil {
		*err = fmt.Errorf("panic: %v", p)
	}
}

func str(v any) string {
	if v == nil {
		return ""
	}
	return fmt.Sprint(v)
}

// JSON 数字还原成整数，mihomo 的配置解析要求类型对得上
func plain(v any) any {
	switch t := v.(type) {
	case json.Number:
		if i, e := t.Int64(); e == nil {
			return int(i)
		}
		f, _ := t.Float64()
		return f
	case map[string]any:
		for k, x := range t {
			t[k] = plain(x)
		}
	case []any:
		for i, x := range t {
			t[i] = plain(x)
		}
	}
	return v
}

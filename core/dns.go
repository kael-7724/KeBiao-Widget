package core

import (
	"context"
	"errors"
	"net"
	"net/netip"

	"github.com/metacubex/mihomo/component/resolver"
	D "github.com/miekg/dns"
)

// iPhone 上没有 /etc/resolv.conf，mihomo 自带的系统解析用不了。这里改用 Go 的解析，在 iOS 上它会走系统 DNS
type systemDNS struct{}

func init() {
	resolver.DisableIPv6 = false
	r := systemDNS{}
	resolver.DefaultResolver, resolver.ProxyServerHostResolver, resolver.DirectHostResolver, resolver.SystemResolver = r, r, r, r
}

func (systemDNS) lookup(ctx context.Context, network, host string) ([]netip.Addr, error) {
	if a, err := netip.ParseAddr(host); err == nil {
		return []netip.Addr{a.Unmap()}, nil
	}
	ips, err := net.DefaultResolver.LookupNetIP(ctx, network, host)
	for i := range ips {
		ips[i] = ips[i].Unmap()
	}
	return ips, err
}
func (r systemDNS) LookupIP(ctx context.Context, h string) ([]netip.Addr, error) {
	return r.lookup(ctx, "ip", h)
}
func (r systemDNS) LookupIPv4(ctx context.Context, h string) ([]netip.Addr, error) {
	return r.lookup(ctx, "ip4", h)
}
func (r systemDNS) LookupIPv6(ctx context.Context, h string) ([]netip.Addr, error) {
	return r.lookup(ctx, "ip6", h)
}
func (systemDNS) ResolveECH(context.Context, string) ([]byte, error) { return nil, errNoDNS }
func (systemDNS) ExchangeContext(context.Context, *D.Msg) (*D.Msg, error) {
	return nil, errNoDNS
}

// Invalid 在 mihomo 里的意思其实是「可用」
func (systemDNS) Invalid() bool    { return true }
func (systemDNS) ClearCache()      {}
func (systemDNS) ResetConnection() {}

var errNoDNS = errors.New("not supported")

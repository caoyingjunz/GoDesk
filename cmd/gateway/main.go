// Command gateway 把信令与 Web 控制台汇聚到单一公网端口，
// 适配只允许少数端口的云安全组环境。
//   - /signal、/healthz  -> 本机 signald (127.0.0.1:9001)
//   - 其它路径            -> 本机 web 控制台 (127.0.0.1:8080)
// WebSocket 升级由 httputil.ReverseProxy 原生支持。
package main

import (
	"flag"
	"log"
	"net/http"
	"net/http/httputil"
	"net/url"
	"strings"
)

func newProxy(target string) *httputil.ReverseProxy {
	u, err := url.Parse(target)
	if err != nil {
		log.Fatalf("bad target %q: %v", target, err)
	}
	return httputil.NewSingleHostReverseProxy(u)
}

func main() {
	addr := flag.String("addr", "0.0.0.0:9000", "网关监听地址")
	signalTarget := flag.String("signal", "http://127.0.0.1:9001", "signald 上游")
	webTarget := flag.String("web", "http://127.0.0.1:8080", "web 控制台上游")
	flag.Parse()

	sig := newProxy(*signalTarget)
	web := newProxy(*webTarget)

	mux := http.NewServeMux()
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		if r.URL.Path == "/signal" || strings.HasPrefix(r.URL.Path, "/signal/") || r.URL.Path == "/healthz" {
			sig.ServeHTTP(w, r)
			return
		}
		web.ServeHTTP(w, r)
	})

	log.Printf("gateway listening on %s (signal -> %s, web -> %s)", *addr, *signalTarget, *webTarget)
	srv := &http.Server{Addr: *addr, Handler: mux}
	log.Fatal(srv.ListenAndServe())
}

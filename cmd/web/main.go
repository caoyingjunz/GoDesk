// Command web 启动 Web 控制端：内置 HTTP 服务托管浏览器控制台。
// 浏览器用原生 WebRTC + WebSocket 直接对接信令，作为图形化控制端（等价于 Go controller）。
package main

import (
	"embed"
	"flag"
	"fmt"
	"io/fs"
	"log"
	"net/http"
	"os"
	ossignal "os/signal"
	"syscall"
)

//go:embed static
var staticFS embed.FS

func main() {
	addr := flag.String("addr", ":8080", "Web 控制台监听地址")
	signalURL := flag.String("signal", "ws://"+localHost()+":9000/signal", "信令服务地址（注入页面）")
	ctrlID := flag.String("ctrl-id", "", "控制端固定 ID（启用鉴权时设为 token 中 sub 对应的 ID）")
	flag.Parse()

	sub, err := fs.Sub(staticFS, "static")
	if err != nil {
		log.Fatal(err)
	}
	mux := http.NewServeMux()
	mux.Handle("/", http.FileServer(http.FS(sub)))
	// 把信令地址注入前端配置（避免硬编码）。
	mux.HandleFunc("/config.js", func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "application/javascript; charset=utf-8")
		fmt.Fprintf(w, "window.GODESK_SIGNAL_URL = %q;\nwindow.GODESK_CTRL_ID = %q;\n", *signalURL, *ctrlID)
	})

	srv := &http.Server{Addr: *addr, Handler: mux}
	stop := make(chan os.Signal, 1)
	ossignal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)
	go func() {
		log.Printf("Web 控制台已启动: http://%s (信令: %s)", *addr, *signalURL)
		if err := srv.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Fatal(err)
		}
	}()
	<-stop
	log.Println("Web 控制台退出")
}

func localHost() string {
	return "127.0.0.1"
}

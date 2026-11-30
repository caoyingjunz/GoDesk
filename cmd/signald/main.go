// Command signald 启动 GoDesk 信令服务。
package main

import (
	"context"
	"errors"
	"flag"
	"log"
	"net/http"
	"os"
	ossignal "os/signal"
	"syscall"
	"time"

	"github.com/caoyingjunz/GoDesk/internal/config"
	"github.com/caoyingjunz/GoDesk/internal/signal"
)

func main() {
	cfg := config.DefaultSignal()
	flag.StringVar(&cfg.Addr, "addr", cfg.Addr, "信令服务监听地址")
	flag.Parse()

	logger := log.New(os.Stdout, "[signald] ", log.LstdFlags|log.Lshortfile)
	srv := signal.NewServer(logger)
	httpSrv := &http.Server{
		Addr:              cfg.Addr,
		Handler:           srv.NewMux(),
		ReadHeaderTimeout: cfg.ReadTimeout,
	}

	go func() {
		logger.Printf("signaling server listening on %s", cfg.Addr)
		if err := httpSrv.ListenAndServe(); err != nil && !errors.Is(err, http.ErrServerClosed) {
			logger.Fatalf("listen: %v", err)
		}
	}()

	// 优雅关闭：等连接在 ShutdownDeadline 内自行收尾。
	stop := make(chan os.Signal, 1)
	ossignal.Notify(stop, syscall.SIGINT, syscall.SIGTERM)
	<-stop
	logger.Println("shutting down...")
	ctx, cancel := context.WithTimeout(context.Background(), cfg.ShutdownTimeout)
	defer cancel()
	if err := httpSrv.Shutdown(ctx); err != nil {
		logger.Printf("shutdown: %v", err)
	}
	time.Sleep(100 * time.Millisecond)
	logger.Println("stopped")
}

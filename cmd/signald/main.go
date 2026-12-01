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

	"github.com/caoyingjunz/GoDesk/internal/auth"
	"github.com/caoyingjunz/GoDesk/internal/config"
	"github.com/caoyingjunz/GoDesk/internal/signal"
	"github.com/caoyingjunz/GoDesk/internal/turn"
)

func main() {
	cfg := config.DefaultSignal()
	flag.StringVar(&cfg.Addr, "addr", cfg.Addr, "信令服务监听地址")
	flag.StringVar(&cfg.AuthSecret, "auth-secret", cfg.AuthSecret, "设备令牌鉴权密钥（非空启用鉴权，至少16字节）")
	flag.StringVar(&cfg.AuditFile, "audit-file", cfg.AuditFile, "会话审计日志文件（非空启用）")
	flag.StringVar(&cfg.TurnAddr, "turn-addr", cfg.TurnAddr, "内嵌 TURN 服务监听地址（如 0.0.0.0:3478，非空启用）")
	flag.StringVar(&cfg.TurnSecret, "turn-secret", cfg.TurnSecret, "TURN 动态凭证密钥")
	flag.StringVar(&cfg.TurnPublicIP, "turn-public-ip", cfg.TurnPublicIP, "TURN 对外公布的 IP")
	flag.Parse()

	logger := log.New(os.Stdout, "[signald] ", log.LstdFlags|log.Lshortfile)
	srv := signal.NewServer(logger)

	opts := signal.Options{}

	// 鉴权
	if cfg.AuthSecret != "" {
		signer, err := auth.NewSigner(cfg.AuthSecret)
		if err != nil {
			logger.Fatalf("auth: %v", err)
		}
		opts.Signer = signer
		logger.Printf("设备令牌鉴权已启用")
	}

	// 审计
	if cfg.AuditFile != "" {
		secret := []byte(cfg.AuthSecret)
		if len(secret) < 16 {
			secret = []byte("godesk-audit-default-key")
		}
		audit, err := auth.NewAuditLogger(cfg.AuditFile, secret)
		if err != nil {
			logger.Fatalf("audit: %v", err)
		}
		defer audit.Close()
		opts.Audit = audit
		logger.Printf("会话审计已启用: %s", cfg.AuditFile)
	}

	// TURN 中继
	if cfg.TurnAddr != "" {
		secret := cfg.TurnSecret
		if secret == "" {
			secret = "godesk-turn-default-secret-key"
		}
		turnCfg := turn.DefaultConfig()
		turnCfg.Addr = cfg.TurnAddr
		turnCfg.Secret = []byte(secret)
		turnCfg.PublicIP = cfg.TurnPublicIP
		turnSrv, err := turn.New(turnCfg)
		if err != nil {
			logger.Fatalf("turn: %v", err)
		}
		defer turnSrv.Close()
		opts.ICEProvider = turnSrv.ICEConfig
		logger.Printf("内嵌 TURN 服务已启动: %s", cfg.TurnAddr)
	}

	srv.WithOptions(opts)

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

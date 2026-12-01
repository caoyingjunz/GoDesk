// Command token 签发 GoDesk 设备令牌（配合 signald -auth-secret 使用）。
package main

import (
	"flag"
	"fmt"
	"os"
	"time"

	"github.com/caoyingjunz/GoDesk/internal/auth"
	"github.com/caoyingjunz/GoDesk/internal/protocol"
)

func main() {
	secret := flag.String("secret", "", "鉴权密钥（与 signald -auth-secret 一致）")
	id := flag.String("id", "", "设备 ID")
	role := flag.String("role", "agent", "角色：agent / controller")
	ttl := flag.Duration("ttl", 24*time.Hour, "有效期")
	flag.Parse()

	if *secret == "" || *id == "" {
		fmt.Fprintln(os.Stderr, "用法: token -secret <密钥> -id <设备ID> [-role agent|controller] [-ttl 24h]")
		os.Exit(2)
	}
	signer, err := auth.NewSigner(*secret)
	if err != nil {
		fmt.Fprintln(os.Stderr, "密钥错误:", err)
		os.Exit(1)
	}
	tok, err := signer.Sign(*id, protocol.Role(*role), *ttl)
	if err != nil {
		fmt.Fprintln(os.Stderr, "签发失败:", err)
		os.Exit(1)
	}
	fmt.Println(tok)
}

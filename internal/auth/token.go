// Package auth 实现设备 token 鉴权与会话审计。
//
// 令牌采用 HMAC-SHA256 签名的自包含格式（类 JWT 的紧凑二进制编码，但不引入 JWT 依赖）：
//
//	base64url(payload) + "." + base64url(signature)
//
// payload 为 JSON：{sub, role, exp, iat, nonce}。服务端只需持有共享密钥即可验签，
// 不存储会话状态，便于 signald 水平扩展。密钥不落日志、不随消息下发。
package auth

import (
	"crypto/hmac"
	"crypto/rand"
	"crypto/sha256"
	"encoding/base64"
	"encoding/json"
	"errors"
	"fmt"
	"strings"
	"time"

	"github.com/caoyingjunz/GoDesk/internal/protocol"
)

var (
	ErrEmptySecret    = errors.New("auth: empty secret")
	ErrMalformedToken = errors.New("auth: malformed token")
	ErrBadSignature   = errors.New("auth: bad signature")
	ErrExpired        = errors.New("auth: token expired")
	ErrNotBefore      = errors.New("auth: token not yet valid")
	ErrRoleMismatch   = errors.New("auth: role mismatch")
	ErrIDMismatch     = errors.New("auth: device id mismatch")
)

// Claims 是 token 携带的声明。
type Claims struct {
	Subject  string        `json:"sub"`             // 设备 ID
	Role     protocol.Role `json:"role"`            // agent / controller
	IssuedAt int64         `json:"iat"`             // Unix 秒
	Expires  int64         `json:"exp"`             // Unix 秒
	Nonce    string        `json:"nonce,omitempty"` // 防重放随机串
}

// Signer 负责签发与校验 token。
type Signer struct {
	secret []byte
	now    func() time.Time
}

// NewSigner 创建签名器。secret 至少 16 字节。
func NewSigner(secret string) (*Signer, error) {
	if len(secret) < 16 {
		return nil, ErrEmptySecret
	}
	return &Signer{secret: []byte(secret), now: time.Now}, nil
}

// SetClock 替换时间源，供测试使用。
func (s *Signer) SetClock(now func() time.Time) { s.now = now }

// Sign 为指定设备签发 token，ttl 为有效期。
func (s *Signer) Sign(id string, role protocol.Role, ttl time.Duration) (string, error) {
	if id == "" {
		return "", errors.New("auth: empty device id")
	}
	nonce := make([]byte, 12)
	if _, err := rand.Read(nonce); err != nil {
		return "", err
	}
	now := s.now().Unix()
	c := Claims{
		Subject:  id,
		Role:     role,
		IssuedAt: now,
		Expires:  now + int64(ttl.Seconds()),
		Nonce:    base64.RawURLEncoding.EncodeToString(nonce),
	}
	return s.signClaims(c)
}

func (s *Signer) signClaims(c Claims) (string, error) {
	payload, err := json.Marshal(c)
	if err != nil {
		return "", err
	}
	mac := hmac.New(sha256.New, s.secret)
	mac.Write(payload)
	sig := mac.Sum(nil)
	enc := base64.RawURLEncoding
	return enc.EncodeToString(payload) + "." + enc.EncodeToString(sig), nil
}

// Verify 校验 token 签名与有效期，返回声明。
func (s *Signer) Verify(token string) (Claims, error) {
	var c Claims
	parts := strings.Split(token, ".")
	if len(parts) != 2 {
		return c, ErrMalformedToken
	}
	enc := base64.RawURLEncoding
	payload, err := enc.DecodeString(parts[0])
	if err != nil {
		return c, ErrMalformedToken
	}
	sig, err := enc.DecodeString(parts[1])
	if err != nil {
		return c, ErrMalformedToken
	}
	mac := hmac.New(sha256.New, s.secret)
	mac.Write(payload)
	if !hmac.Equal(sig, mac.Sum(nil)) {
		return c, ErrBadSignature
	}
	if err := json.Unmarshal(payload, &c); err != nil {
		return c, ErrMalformedToken
	}
	now := s.now().Unix()
	if now < c.IssuedAt {
		return c, ErrNotBefore
	}
	if now >= c.Expires {
		return c, ErrExpired
	}
	return c, nil
}

// VerifyFor 校验 token 并核对设备 ID 与角色，用于信令握手。
func (s *Signer) VerifyFor(token, id string, role protocol.Role) (Claims, error) {
	c, err := s.Verify(token)
	if err != nil {
		return c, err
	}
	if c.Subject != id {
		return c, ErrIDMismatch
	}
	if c.Role != role {
		return c, ErrRoleMismatch
	}
	return c, nil
}

// String 返回脱敏后的 claims 描述，不含密钥。
func (c Claims) String() string {
	return fmt.Sprintf("sub=%s role=%s exp=%d", c.Subject, c.Role, c.Expires)
}

#ifndef GODESK_SCK_BRIDGE_H
#define GODESK_SCK_BRIDGE_H

#include <stddef.h>
#include <stdint.h>

// 初始化 ScreenCaptureKit 会话，选择显示器索引（0 为主屏）。
// 返回 0 成功，非 0 为错误码。同步等待 TCC 授权结果。
int gd_sck_init(int display_index);

// 抓取一帧到调用方提供的缓冲区（RGBA8888，w*h*4 字节）。
// 返回 0 成功；返回 1 表示无图像；返回 2 表示尚未初始化；返回 3 表示授权被拒绝。
int gd_sck_grab(uint8_t *out, size_t out_len, int *out_w, int *out_h);

// 返回主屏像素尺寸。
int gd_sck_bounds(int *out_w, int *out_h);

// 释放会话。
void gd_sck_close(void);

#endif

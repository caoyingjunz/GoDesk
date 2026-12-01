#ifndef GODESK_VT_BRIDGE_H
#define GODESK_VT_BRIDGE_H

#include <stddef.h>
#include <stdint.h>

typedef struct {
    uint8_t *data;      // Annex-B H.264 码流
    int      len;
    int      keyframe;  // 1 = IDR 关键帧
    int64_t  pts;       // 时间戳（纳秒）
} gdH264Packet;

typedef struct {
    void *ctx;          // 不透明会话句柄
} gdH264Encoder;

// 创建 H.264 硬编会话。返回 0 成功；非 0 为 OSStatus 错误码。
int gd_vt_create(gdH264Encoder *enc, int width, int height, int fps,
                 int bitrate_kbps, int keyframe_interval);

// 编码一帧 RGBA 数据。返回 0 成功。输出包需由调用方 gd_vt_packet_free 释放。
int gd_vt_encode(gdH264Encoder enc, const uint8_t *rgba, gdH264Packet *out);

// 冲刷待输出帧（可选）。
int gd_vt_flush(gdH264Encoder enc);

// 释放编码产生的包。
void gd_vt_packet_free(gdH264Packet *pkt);

// 关闭会话。
void gd_vt_close(gdH264Encoder *enc);

#endif

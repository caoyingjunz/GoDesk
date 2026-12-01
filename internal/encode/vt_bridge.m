#import <Foundation/Foundation.h>
#import <CoreMedia/CoreMedia.h>
#import <CoreVideo/CoreVideo.h>
#import <VideoToolbox/VideoToolbox.h>
#include <string.h>
#include <stdlib.h>
#include "vt_bridge.h"

// 内部编码会话：VTCompressionSession + 输出队列。
typedef struct {
    VTCompressionSessionRef session;
    NSMutableData *output;      // 累积的 Annex-B 数据
    int keyframe;
    dispatch_semaphore_t done;  // 每帧编码完成信号
    int has_sps_pps;
    NSData *sps;
    NSData *pps;
    int width;
    int height;
} VTContext;

static void appendStartCode(NSMutableData *d) {
    const uint8_t sc[4] = {0,0,0,1};
    [d appendBytes:sc length:4];
}

// 把 CMVideoFormatDescription 的 SPS/PPS（AVCC，无 start code）转成 Annex-B 并缓存。
static void extractParameterSets(VTContext *ctx, CMVideoFormatDescriptionRef desc) {
    if (ctx->has_sps_pps || desc == NULL) return;
    const uint8_t *ps = NULL;
    size_t psSize = 0;
    size_t count = 0;
    if (CMVideoFormatDescriptionGetH264ParameterSetAtIndex(desc, 0, &ps, &psSize, &count, NULL) == noErr && count >= 2) {
        NSMutableData *spsData = [[NSMutableData alloc] init];
        appendStartCode(spsData);
        [spsData appendBytes:ps length:psSize];
        ctx->sps = spsData;
    }
    if (CMVideoFormatDescriptionGetH264ParameterSetAtIndex(desc, 1, &ps, &psSize, &count, NULL) == noErr) {
        NSMutableData *ppsData = [[NSMutableData alloc] init];
        appendStartCode(ppsData);
        [ppsData appendBytes:ps length:psSize];
        ctx->pps = ppsData;
    }
    ctx->has_sps_pps = (ctx->sps != nil && ctx->pps != nil);
}

// VT 输出回调：把 CMSampleBuffer 的 NALU（AVCC 4字节长度）转成 Annex-B。
static void vtOutput(void *refcon, void *sourceFrameRefCon, OSStatus status,
                     VTEncodeInfoFlags infoFlags, CMSampleBufferRef sampleBuffer) {
    VTContext *ctx = (VTContext *)refcon;
    @autoreleasepool {
        if (status != noErr || sampleBuffer == NULL) {
            dispatch_semaphore_signal(ctx->done);
            return;
        }
        CFArrayRef attachments = CMSampleBufferGetSampleAttachmentsArray(sampleBuffer, false);
        BOOL isKeyframe = NO;
        if (attachments != NULL && CFArrayGetCount(attachments) > 0) {
            CFDictionaryRef d = CFArrayGetValueAtIndex(attachments, 0);
            isKeyframe = !CFDictionaryContainsKey(d, kCMSampleAttachmentKey_NotSync);
        }
        CMVideoFormatDescriptionRef desc = CMSampleBufferGetFormatDescription(sampleBuffer);
        extractParameterSets(ctx, desc);

        if (isKeyframe && ctx->has_sps_pps) {
            if (ctx->sps) [ctx->output appendData:ctx->sps];
            if (ctx->pps) [ctx->output appendData:ctx->pps];
            ctx->keyframe = 1;
        }

        CMBlockBufferRef block = CMSampleBufferGetDataBuffer(sampleBuffer);
        if (block != NULL) {
            size_t len = 0;
            char *data = NULL;
            if (CMBlockBufferGetDataPointer(block, 0, NULL, &len, &data) == noErr && len > 0) {
                size_t off = 0;
                while (off + 4 <= len) {
                    uint32_t naluLen = (uint32_t)((uint8_t)data[off] << 24 |
                                                  (uint8_t)data[off+1] << 16 |
                                                  (uint8_t)data[off+2] << 8 |
                                                  (uint8_t)data[off+3]);
                    off += 4;
                    if (naluLen == 0 || off + naluLen > len) break;
                    appendStartCode(ctx->output);
                    [ctx->output appendBytes:(data + off) length:naluLen];
                    off += naluLen;
                }
            }
        }
        dispatch_semaphore_signal(ctx->done);
    }
}

int gd_vt_create(gdH264Encoder *enc, int width, int height, int fps,
                 int bitrate_kbps, int keyframe_interval) {
    @autoreleasepool {
        VTContext *ctx = (VTContext *)calloc(1, sizeof(VTContext));
        ctx->output = [[NSMutableData alloc] init];
        ctx->done = dispatch_semaphore_create(0);
        ctx->keyframe = 0;
        ctx->has_sps_pps = 0;
        ctx->width = width;
        ctx->height = height;

        VTCompressionSessionRef session = NULL;
        OSStatus st = VTCompressionSessionCreate(
            kCFAllocatorDefault, width, height, kCMVideoCodecType_H264,
            NULL, NULL, NULL, vtOutput, ctx, &session);
        if (st != noErr) { free(ctx); return (int)st; }
        ctx->session = session;

        VTSessionSetProperty(session, kVTCompressionPropertyKey_RealTime, kCFBooleanTrue);
        VTSessionSetProperty(session, kVTCompressionPropertyKey_ProfileLevel, kVTProfileLevel_H264_Baseline_AutoLevel);
        CFNumberRef bitrate = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &bitrate_kbps);
        int bitrateBits = bitrate_kbps * 1000;
        CFRelease(bitrate);
        bitrate = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &bitrateBits);
        VTSessionSetProperty(session, kVTCompressionPropertyKey_AverageBitRate, bitrate);
        CFRelease(bitrate);
        CFNumberRef fpsNum = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &fps);
        VTSessionSetProperty(session, kVTCompressionPropertyKey_ExpectedFrameRate, fpsNum);
        CFRelease(fpsNum);
        CFNumberRef gop = CFNumberCreate(kCFAllocatorDefault, kCFNumberIntType, &keyframe_interval);
        VTSessionSetProperty(session, kVTCompressionPropertyKey_MaxKeyFrameInterval, gop);
        VTSessionSetProperty(session, kVTCompressionPropertyKey_AllowFrameReordering, kCFBooleanFalse);
        CFRelease(gop);
        VTCompressionSessionPrepareToEncodeFrames(session);

        enc->ctx = ctx;
        return 0;
    }
}

int gd_vt_encode(gdH264Encoder enc, const uint8_t *rgba, gdH264Packet *out) {
    out->data = NULL; out->len = 0; out->keyframe = 0; out->pts = 0;
    VTContext *ctx = (VTContext *)enc.ctx;
    if (ctx == NULL || ctx->session == NULL) return -1;
    @autoreleasepool {
        int w = ctx->width;
        int h = ctx->height;
        CVPixelBufferRef px = NULL;
        NSDictionary *attrs = @{
            (id)kCVPixelBufferPixelFormatTypeKey: @(kCVPixelFormatType_32BGRA),
            (id)kCVPixelBufferWidthKey: @(w),
            (id)kCVPixelBufferHeightKey: @(h),
        };
        CVReturn cv = CVPixelBufferCreate(kCFAllocatorDefault, w, h,
                                          kCVPixelFormatType_32BGRA,
                                          (__bridge CFDictionaryRef)attrs, &px);
        if (cv != kCVReturnSuccess) return (int)cv;
        CVPixelBufferLockBaseAddress(px, 0);
        uint8_t *base = (uint8_t *)CVPixelBufferGetBaseAddress(px);
        size_t bytesPerRow = CVPixelBufferGetBytesPerRow(px);
        // 输入是 RGBA；VT 期望 BGRA，逐像素交换 R/B。
        for (int y = 0; y < h; y++) {
            uint8_t *dst = base + y * bytesPerRow;
            const uint8_t *src = rgba + y * w * 4;
            for (int x = 0; x < w; x++) {
                dst[x*4+0] = src[x*4+2]; // B <- R
                dst[x*4+1] = src[x*4+1];
                dst[x*4+2] = src[x*4+0]; // R <- B
                dst[x*4+3] = src[x*4+3];
            }
        }
        CVPixelBufferUnlockBaseAddress(px, 0);

        [ctx->output setLength:0];
        ctx->keyframe = 0;
        CMTime ts = CMClockGetTime(CMClockGetHostTimeClock());
        OSStatus st = VTCompressionSessionEncodeFrame(ctx->session, px, ts,
                                                      kCMTimeInvalid, NULL, NULL, NULL);
        CVPixelBufferRelease(px);
        if (st != noErr) return (int)st;
        // 等待编码回调完成（最多 2 秒）
        dispatch_semaphore_wait(ctx->done, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC));

        if ([ctx->output length] > 0) {
            out->len = (int)[ctx->output length];
            out->data = (uint8_t *)malloc(out->len);
            memcpy(out->data, [ctx->output bytes], out->len);
            out->keyframe = ctx->keyframe;
            out->pts = (int64_t)(ts.value * (1000000000.0 / ts.timescale));
        }
        return 0;
    }
}

int gd_vt_flush(gdH264Encoder enc) {
    VTContext *ctx = (VTContext *)enc.ctx;
    if (ctx == NULL || ctx->session == NULL) return -1;
    return (int)VTCompressionSessionCompleteFrames(ctx->session, kCMTimeIndefinite);
}

void gd_vt_packet_free(gdH264Packet *pkt) {
    if (pkt->data) { free(pkt->data); pkt->data = NULL; }
    pkt->len = 0;
}

void gd_vt_close(gdH264Encoder *enc) {
    VTContext *ctx = (VTContext *)enc->ctx;
    if (ctx == NULL) return;
    @autoreleasepool {
        if (ctx->session) { VTCompressionSessionInvalidate(ctx->session); CFRelease(ctx->session); }
        [ctx->output release];
        [ctx->sps release]; [ctx->pps release];
        ctx->sps = nil; ctx->pps = nil; ctx->output = nil;
        free(ctx);
        enc->ctx = NULL;
    }
}

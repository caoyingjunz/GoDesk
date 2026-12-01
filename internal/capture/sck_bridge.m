#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreVideo/CoreVideo.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>

#include "sck_bridge.h"

// SCK 截图返回 BGRA(kCGBitmapByteOrder32Little|kCGImageAlphaPremultipliedFirst)。
// 这里直接把 BGRA 字节交给 Go 侧做通道转换，避免 ObjC 侧逐像素转换开销。

static SCContentFilter *gdFilter = nil;
static SCStreamConfiguration *gdConfig = nil;
static int gdState = 2; // 0 ready, 1 no image, 2 uninit, 3 denied

int gd_sck_init(int display_index) {
    @autoreleasepool {
        gd_sck_close(); // 重建前释放旧会话
        if (@available(macOS 12.3, *)) {
            dispatch_semaphore_t sem = dispatch_semaphore_create(0);
            __block SCShareableContent *content = nil;
            __block NSError *contentErr = nil;
            [SCShareableContent getShareableContentWithCompletionHandler:^(SCShareableContent *c, NSError *e) {
                content = [c retain]; // 回调线程 autoreleasepool 排空后仍有效
                contentErr = [e retain];
                dispatch_semaphore_signal(sem);
            }];
            dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
            if (content == nil || contentErr != nil || content.displays.count == 0) {
                gdState = 3; // 通常是屏幕录制权限未授予
                return gdState;
            }
            if (display_index < 0 || (NSUInteger)display_index >= content.displays.count) {
                display_index = 0;
            }
            SCDisplay *display = content.displays[display_index];
            gdFilter = [[SCContentFilter alloc] initWithDisplay:display excludingWindows:@[]];
            gdConfig = [[SCStreamConfiguration alloc] init];
            gdConfig.width = (size_t)display.width;
            gdConfig.height = (size_t)display.height;
            gdConfig.pixelFormat = kCVPixelFormatType_32BGRA;
            gdConfig.minimumFrameInterval = CMTimeMake(1, 30);
            gdConfig.showsCursor = YES;
            [content release];
            [contentErr release];
            gdState = 0;
            return 0;
        }
        gdState = 3;
        return gdState;
    }
}

int gd_sck_grab(uint8_t *out, size_t out_len, int *out_w, int *out_h) {
    @autoreleasepool {
        if (gdState != 0 || gdFilter == nil || gdConfig == nil) return gdState;
        if (@available(macOS 12.3, *)) {
            dispatch_semaphore_t sem = dispatch_semaphore_create(0);
            __block CGImageRef img = NULL;
            [SCScreenshotManager captureImageWithFilter:gdFilter
                                           configuration:gdConfig
                                       completionHandler:^(CGImageRef _Nullable image, NSError * _Nullable error) {
                if (image != NULL) img = CGImageRetain(image);
                dispatch_semaphore_signal(sem);
            }];
            dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 2 * NSEC_PER_SEC));
            if (img == NULL) return 1;

            size_t w = CGImageGetWidth(img);
            size_t h = CGImageGetHeight(img);
            size_t need = w * h * 4;
            if (out_len < need) {
                CGImageRelease(img);
                return 1;
            }
            CGColorSpaceRef cs = CGColorSpaceCreateDeviceRGB();
            CGContextRef ctx = CGBitmapContextCreate(out, w, h, 8, w * 4, cs,
                kCGBitmapByteOrder32Big | kCGImageAlphaPremultipliedLast); // Go image.RGBA 顺序: R,G,B,A
            if (ctx != NULL) {
                CGContextDrawImage(ctx, CGRectMake(0, 0, w, h), img);
                CGContextRelease(ctx);
            }
            CGColorSpaceRelease(cs);
            CGImageRelease(img);
            *out_w = (int)w;
            *out_h = (int)h;
            return 0;
        }
        return 3;
    }
}

int gd_sck_bounds(int *out_w, int *out_h) {
    @autoreleasepool {
        if (gdConfig != nil) {
            *out_w = (int)gdConfig.width;
            *out_h = (int)gdConfig.height;
            return 0;
        }
        if (@available(macOS 12.3, *)) {
            dispatch_semaphore_t sem = dispatch_semaphore_create(0);
            __block SCShareableContent *content = nil;
            [SCShareableContent getShareableContentWithCompletionHandler:^(SCShareableContent *c, NSError *e) {
                content = [c retain];
                dispatch_semaphore_signal(sem);
            }];
            dispatch_semaphore_wait(sem, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC));
            if (content != nil && content.displays.count > 0) {
                SCDisplay *d = content.displays[0];
                *out_w = (int)d.width;
                *out_h = (int)d.height;
                [content release];
                return 0;
            }
            [content release];
        }
        return 3;
    }
}

void gd_sck_close(void) {
    @autoreleasepool {
        [gdFilter release];
        [gdConfig release];
        gdFilter = nil;
        gdConfig = nil;
        gdState = 2;
    }
}

#import <Foundation/Foundation.h>
#import <CoreGraphics/CoreGraphics.h>
#import <CoreVideo/CoreVideo.h>
#import <ScreenCaptureKit/ScreenCaptureKit.h>

#include "sck_bridge.h"

// macOS 12.3/12.4 SDK 尚无 SCScreenshotManager（macOS 13+）。
// 这条兼容路径改用 SCStream 持续采集并缓存最近一帧，保持与上层相同的 RGBA 输出。
#if __MAC_OS_X_VERSION_MAX_ALLOWED < 130000

@interface GDFrameCollector : NSObject <SCStreamOutput, SCStreamDelegate> {
@public
    CVPixelBufferRef latestPixel;
    NSLock *lock;
}
- (void)reset;
- (BOOL)copyLatestInto:(uint8_t *)out outLen:(size_t)outLen outW:(int *)outW outH:(int *)outH;
@end

@implementation GDFrameCollector
- (instancetype)init {
    if (self = [super init]) {
        latestPixel = NULL;
        lock = [[NSLock alloc] init];
    }
    return self;
}

- (void)dealloc {
    if (latestPixel) CVPixelBufferRelease(latestPixel);
    [lock release];
    [super dealloc];
}

- (void)stream:(SCStream *)stream didOutputSampleBuffer:(CMSampleBufferRef)sampleBuffer ofType:(SCStreamOutputType)type {
    if (type != SCStreamOutputTypeScreen) return;
    CVImageBufferRef image = CMSampleBufferGetImageBuffer(sampleBuffer);
    if (image == NULL) return;
    [lock lock];
    if (latestPixel) CVPixelBufferRelease(latestPixel);
    latestPixel = (CVPixelBufferRef)CFRetain(image);
    [lock unlock];
}

- (void)stream:(SCStream *)stream didStopWithError:(NSError *)error {
    // 停止由 gd_sck_close 主动触发；错误通过下次 grab 返回「无图像」体现。
}

- (void)reset {
    [lock lock];
    if (latestPixel) {
        CVPixelBufferRelease(latestPixel);
        latestPixel = NULL;
    }
    [lock unlock];
}

- (BOOL)copyLatestInto:(uint8_t *)out outLen:(size_t)outLen outW:(int *)outW outH:(int *)outH {
    [lock lock];
    CVPixelBufferRef pixel = latestPixel ? (CVPixelBufferRef)CFRetain(latestPixel) : NULL;
    [lock unlock];
    if (pixel == NULL) return NO;

    CVPixelBufferLockBaseAddress(pixel, kCVPixelBufferLock_ReadOnly);
    size_t width = CVPixelBufferGetWidth(pixel);
    size_t height = CVPixelBufferGetHeight(pixel);
    size_t bytesPerRow = CVPixelBufferGetBytesPerRow(pixel);
    uint8_t *base = (uint8_t *)CVPixelBufferGetBaseAddress(pixel);
    OSType format = CVPixelBufferGetPixelFormatType(pixel);
    BOOL supported = (format == kCVPixelFormatType_32BGRA || format == kCVPixelFormatType_32ARGB);
    BOOL fits = (base != NULL && outLen >= width * height * 4);

    if (supported && fits) {
        BOOL swapRedBlue = (format == kCVPixelFormatType_32BGRA);
        for (size_t y = 0; y < height; y++) {
            uint8_t *src = base + y * bytesPerRow;
            uint8_t *dst = out + y * width * 4;
            for (size_t x = 0; x < width; x++, src += 4, dst += 4) {
                if (swapRedBlue) { // BGRA -> RGBA
                    dst[0] = src[2]; dst[1] = src[1]; dst[2] = src[0]; dst[3] = src[3];
                } else { // ARGB -> RGBA
                    dst[0] = src[1]; dst[1] = src[2]; dst[2] = src[3]; dst[3] = src[0];
                }
            }
        }
        *outW = (int)width;
        *outH = (int)height;
    }

    CVPixelBufferUnlockBaseAddress(pixel, kCVPixelBufferLock_ReadOnly);
    CVPixelBufferRelease(pixel);
    return supported && fits;
}
@end

static SCStream *gdStream = nil;
static GDFrameCollector *gdCollector = nil;

#endif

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

#if __MAC_OS_X_VERSION_MAX_ALLOWED < 130000
            // 老 SDK：用常驻 SCStream 缓存帧，避免依赖 SCScreenshotManager。
            gdCollector = [[GDFrameCollector alloc] init];
            NSError *streamErr = nil;
            gdStream = [[SCStream alloc] initWithFilter:gdFilter configuration:gdConfig delegate:gdCollector];
            [gdStream addStreamOutput:gdCollector
                                 type:SCStreamOutputTypeScreen
                     sampleHandlerQueue:dispatch_get_global_queue(DISPATCH_QUEUE_PRIORITY_HIGH, 0)
                                  error:&streamErr];
            if (streamErr != nil) {
                gdState = 3;
                return gdState;
            }
            dispatch_semaphore_t startSem = dispatch_semaphore_create(0);
            __block NSError *startErr = nil;
            [gdStream startCaptureWithCompletionHandler:^(NSError *error) {
                startErr = [error retain];
                dispatch_semaphore_signal(startSem);
            }];
            dispatch_semaphore_wait(startSem, dispatch_time(DISPATCH_TIME_NOW, 5 * NSEC_PER_SEC));
            if (startErr != nil) {
                [startErr release];
                gdState = 3;
                return gdState;
            }
            [startErr release];
#endif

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
#if __MAC_OS_X_VERSION_MAX_ALLOWED < 130000
            if (gdCollector != nil && [gdCollector copyLatestInto:out outLen:out_len outW:out_w outH:out_h]) {
                return 0;
            }
            return 1;
#else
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
#endif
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
#if __MAC_OS_X_VERSION_MAX_ALLOWED < 130000
        if (gdStream != nil) {
            [gdStream stopCaptureWithCompletionHandler:^(NSError *error) {}];
            [gdStream release];
            gdStream = nil;
        }
        if (gdCollector != nil) {
            [gdCollector reset];
            [gdCollector release];
            gdCollector = nil;
        }
#endif
        [gdFilter release];
        [gdConfig release];
        gdFilter = nil;
        gdConfig = nil;
        gdState = 2;
    }
}

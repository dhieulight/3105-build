#import <UIKit/UIKit.h>
#import <QuartzCore/QuartzCore.h>
#import <Foundation/Foundation.h>

__attribute__((used))
static const char kWatermarkConfigSlot[4096] =
    "3105_WM_START\0"
    "{\"text\":\"Tele @channel\",\"show_fps\":true,\"show_time\":true,\"url\":\"https://t.me/\"}";

@interface WatermarkOverlay : NSObject
@property (nonatomic, strong) UILabel *label;
@property (nonatomic, strong) CADisplayLink *link;
@property (nonatomic, assign) NSInteger count;
@property (nonatomic, assign) NSTimeInterval lastTime;
@property (nonatomic, strong) NSDateFormatter *formatter;
@property (nonatomic, copy) NSString *customText;
@property (nonatomic, copy) NSString *tapURL;
@property (nonatomic, assign) BOOL showFPS;
@property (nonatomic, assign) BOOL showTime;
@end

@implementation WatermarkOverlay

+ (instancetype)shared {
    static WatermarkOverlay *inst = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        inst = [[WatermarkOverlay alloc] init];
    });
    return inst;
}

- (void)loadConfig {
    const char *marker = "3105_WM_START";
    size_t mlen = strlen(marker);
    self.customText = @"3105";
    self.showFPS = YES;
    self.showTime = YES;
    self.tapURL = @"";

    if (memcmp(kWatermarkConfigSlot, marker, mlen) != 0) return;
    const char *jsonPtr = kWatermarkConfigSlot + mlen + 1;
    if (*jsonPtr != '{') return;
    NSData *data = [NSData dataWithBytes:jsonPtr length:strnlen(jsonPtr, sizeof(kWatermarkConfigSlot) - mlen - 1)];
    if (!data.length) return;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    if (![obj isKindOfClass:[NSDictionary class]]) return;
    NSDictionary *cfg = (NSDictionary *)obj;

    if ([cfg[@"text"] isKindOfClass:[NSString class]]) self.customText = cfg[@"text"];
    if ([cfg[@"url"] isKindOfClass:[NSString class]]) {
        self.tapURL = [cfg[@"url"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    }
    if ([cfg[@"show_fps"] respondsToSelector:@selector(boolValue)]) self.showFPS = [cfg[@"show_fps"] boolValue];
    if ([cfg[@"show_time"] respondsToSelector:@selector(boolValue)]) self.showTime = [cfg[@"show_time"] boolValue];
}

- (UIWindow *)activeWindow {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)scene;
        for (UIWindow *w in ws.windows) {
            if (w.isKeyWindow) return w;
        }
        if (ws.windows.count > 0) return ws.windows.firstObject;
    }
    #pragma clang diagnostic push
    #pragma clang diagnostic ignored "-Wdeprecated-declarations"
    return UIApplication.sharedApplication.keyWindow;
    #pragma clang diagnostic pop
}

- (void)startWithRetry:(int)attempt {
    UIWindow *win = [self activeWindow];
    if (!win) {
        if (attempt < 15) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                [self startWithRetry:attempt + 1];
            });
        }
        return;
    }
    if (self.label) return;

    [self loadConfig];

    self.formatter = [[NSDateFormatter alloc] init];
    [self.formatter setDateFormat:@"HH:mm:ss dd/MM"];

    CGFloat topY = 54.0;
    if (@available(iOS 11.0, *)) {
        if (win.safeAreaInsets.top > 20.0) {
            topY = win.safeAreaInsets.top + 2.0;
        }
    }

    CGRect bounds = win.bounds;
    UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake(12, topY, bounds.size.width - 24, 22)];
    lbl.textAlignment = NSTextAlignmentCenter;
    lbl.font = [UIFont fontWithName:@"Menlo-Bold" size:11.0] ?: [UIFont boldSystemFontOfSize:11.0];
    lbl.textColor = [UIColor colorWithRed:0.15 green:0.85 blue:1.0 alpha:1.0];
    lbl.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.45];
    lbl.layer.cornerRadius = 6.0;
    lbl.clipsToBounds = YES;
    lbl.userInteractionEnabled = (self.tapURL.length > 0);
    lbl.autoresizingMask = UIViewAutoresizingFlexibleWidth;

    if (self.tapURL.length > 0) {
        UITapGestureRecognizer *tap = [[UITapGestureRecognizer alloc] initWithTarget:self action:@selector(onTap)];
        [lbl addGestureRecognizer:tap];
    }

    [win addSubview:lbl];
    self.label = lbl;

    self.lastTime = 0;
    self.count = 0;
    self.link = [CADisplayLink displayLinkWithTarget:self selector:@selector(tick:)];
    [self.link addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}

- (void)onTap {
    if (!self.tapURL.length) return;
    NSURL *url = [NSURL URLWithString:self.tapURL];
    if (url) {
        [UIApplication.sharedApplication openURL:url options:@{} completionHandler:nil];
    }
}

- (void)tick:(CADisplayLink *)link {
    if (self.lastTime == 0) {
        self.lastTime = link.timestamp;
        return;
    }
    self.count++;
    NSTimeInterval delta = link.timestamp - self.lastTime;
    if (delta < 1.0) return;

    int fps = (int)llround((double)self.count / delta);
    self.lastTime = link.timestamp;
    self.count = 0;

    NSMutableArray *parts = [NSMutableArray array];
    if (self.customText.length > 0) [parts addObject:self.customText];
    if (self.showFPS) [parts addObject:[NSString stringWithFormat:@"%d FPS", fps]];
    if (self.showTime) [parts addObject:[self.formatter stringFromDate:[NSDate date]]];

    self.label.text = [parts componentsJoinedByString:@" | "];
    if (self.label.superview) {
        [self.label.superview bringSubviewToFront:self.label];
    }
}

@end

__attribute__((constructor))
static void wm_init(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        [[WatermarkOverlay shared] startWithRetry:0];
    });
}

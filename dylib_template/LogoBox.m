#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

__attribute__((used))
static const char kLogoBoxConfigSlot[4096] =
    "3105_LOGO_START\0"
    "{\"title\":\"@dhieureg VIP\",\"message\":\"Kênh hỗ trợ & cập nhật bản mới nhất.\\nLiên hệ Admin để được hỗ trợ 24/24.\",\"button_text\":\"Vào Telegram\",\"button_url\":\"https://t.me/+nmtpX2cd9PpiMmVl\",\"accent_color\":\"#3b82f6\"}";

static UIWindow *gLogoWin = nil;
static UIWindow *gBoxWin = nil;

@interface LBHandler : NSObject
@property (nonatomic, copy) void (^onTapLogo)(void);
@property (nonatomic, copy) void (^onCloseBox)(void);
@property (nonatomic, copy) void (^onOpenLink)(void);
@end

@implementation LBHandler
- (void)tapLogo { if (self.onTapLogo) self.onTapLogo(); }
- (void)closeBox { if (self.onCloseBox) self.onCloseBox(); }
- (void)openLink { if (self.onOpenLink) self.onOpenLink(); }
- (void)panLogo:(UIPanGestureRecognizer *)pan {
    UIWindow *w = pan.view.window;
    if (!w) return;
    CGPoint tr = [pan translationInView:w.superview ?: w];
    CGRect sb = [UIScreen mainScreen].bounds;
    CGFloat nx = MAX(32.0, MIN(sb.size.width - 32.0, w.center.x + tr.x));
    CGFloat ny = MAX(52.0, MIN(sb.size.height - 40.0, w.center.y + tr.y));
    w.center = CGPointMake(nx, ny);
    [pan setTranslation:CGPointMake(0, 0) inView:w.superview ?: w];
}
@end

static LBHandler *gLBHandler = nil;
static LBHandler *lb_handler(void) {
    if (!gLBHandler) gLBHandler = [[LBHandler alloc] init];
    return gLBHandler;
}

static UIWindowScene *lb_activeScene(void) {
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]] &&
            (scene.activationState == UISceneActivationStateForegroundActive || scene.activationState == UISceneActivationStateForegroundInactive)) {
            return (UIWindowScene *)scene;
        }
    }
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if ([scene isKindOfClass:[UIWindowScene class]]) return (UIWindowScene *)scene;
    }
    return nil;
}

static UIColor *lb_colorFromHex(NSString *hex, UIColor *fallback) {
    if (![hex isKindOfClass:[NSString class]] || hex.length < 6) return fallback;
    NSString *clean = [[hex stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] stringByReplacingOccurrencesOfString:@"#" withString:@""];
    if (clean.length != 6) return fallback;
    unsigned int rgb = 0;
    if (![[NSScanner scannerWithString:clean] scanHexInt:&rgb]) return fallback;
    return [UIColor colorWithRed:((rgb >> 16) & 0xFF) / 255.0
                           green:((rgb >> 8) & 0xFF) / 255.0
                            blue:(rgb & 0xFF) / 255.0
                           alpha:1.0];
}

static NSDictionary *lb_loadConfig(void) {
    NSString *jsonPath = [[NSBundle mainBundle] pathForResource:@"dhieureg_logobox" ofType:@"json"];
    if (jsonPath) {
        NSData *fData = [NSData dataWithContentsOfFile:jsonPath];
        if (fData.length > 0) {
            id fObj = [NSJSONSerialization JSONObjectWithData:fData options:0 error:nil];
            if ([fObj isKindOfClass:[NSDictionary class]]) return (NSDictionary *)fObj;
        }
    }
    const char *marker = "3105_LOGO_START";
    size_t mlen = strlen(marker);
    if (memcmp(kLogoBoxConfigSlot, marker, mlen) == 0) {
        const char *jsonPtr = kLogoBoxConfigSlot + mlen + 1;
        if (*jsonPtr == '{') {
            NSData *data = [NSData dataWithBytes:jsonPtr length:strnlen(jsonPtr, sizeof(kLogoBoxConfigSlot) - mlen - 1)];
            id obj = data.length ? [NSJSONSerialization JSONObjectWithData:data options:0 error:nil] : nil;
            if ([obj isKindOfClass:[NSDictionary class]]) return (NSDictionary *)obj;
        }
    }
    return @{
        @"title": @"@dhieureg VIP",
        @"message": @"Bấm nút bên dưới để mở kênh hỗ trợ.",
        @"button_text": @"Vào Telegram",
        @"button_url": @"https://t.me/+nmtpX2cd9PpiMmVl",
        @"accent_color": @"#3b82f6"
    };
}

static UIImage *lb_loadLogoImage(void) {
    NSBundle *b = [NSBundle mainBundle];
    NSArray *candidates = @[@"dhieureg_logo", @"icon", @"AppIcon60x60@2x", @"AppIcon60x60@3x"];
    for (NSString *name in candidates) {
        NSString *p = [b pathForResource:name ofType:@"png"];
        if (!p) p = [b pathForResource:name ofType:@"jpg"];
        if (p) {
            UIImage *img = [UIImage imageWithContentsOfFile:p];
            if (img) return img;
        }
    }
    return nil;
}

static void lb_dismissBox(void) {
    if (gBoxWin) {
        gBoxWin.hidden = YES;
        gBoxWin.rootViewController = nil;
        gBoxWin = nil;
    }
}

static void lb_showInfoBox(void) {
    if (gBoxWin) { lb_dismissBox(); return; }
    NSDictionary *cfg = lb_loadConfig();
    UIColor *accent = lb_colorFromHex(cfg[@"accent_color"], [UIColor systemBlueColor]);
    NSString *title = [cfg[@"title"] isKindOfClass:[NSString class]] && [cfg[@"title"] length] ? cfg[@"title"] : @"Thông Tin";
    NSString *msg = [cfg[@"message"] isKindOfClass:[NSString class]] ? cfg[@"message"] : @"";
    NSString *btnTxt = [cfg[@"button_text"] isKindOfClass:[NSString class]] && [cfg[@"button_text"] length] ? cfg[@"button_text"] : @"";
    NSString *btnUrl = [cfg[@"button_url"] isKindOfClass:[NSString class]] ? [cfg[@"button_url"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";

    CGRect sb = [UIScreen mainScreen].bounds;
    UIWindowScene *ws = lb_activeScene();
    UIWindow *win = ws ? [[UIWindow alloc] initWithWindowScene:ws] : [[UIWindow alloc] initWithFrame:sb];
    win.frame = sb;
    win.windowLevel = UIWindowLevelAlert + 95.0;
    win.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.55];
    UIViewController *vc = [[UIViewController alloc] init];
    vc.view.backgroundColor = [UIColor clearColor];
    win.rootViewController = vc;
    [win makeKeyAndVisible];
    gBoxWin = win;

    CGFloat cardW = MIN(320.0, sb.size.width - 40.0);
    CGFloat cardH = (btnTxt.length && btnUrl.length) ? 280.0 : 230.0;
    UIView *card = [[UIView alloc] initWithFrame:CGRectMake((sb.size.width - cardW) * 0.5, (sb.size.height - cardH) * 0.5, cardW, cardH)];
    card.backgroundColor = [UIColor colorWithRed:0.07 green:0.10 blue:0.17 alpha:0.96];
    card.layer.cornerRadius = 18.0;
    card.layer.borderWidth = 2.0;
    card.layer.borderColor = accent.CGColor;
    [vc.view addSubview:card];

    UIImage *logoImg = lb_loadLogoImage();
    UIView *avatarView = nil;
    if (logoImg) {
        UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake((cardW - 58) * 0.5, 16, 58, 58)];
        iv.image = logoImg;
        iv.contentMode = UIViewContentModeScaleAspectFill;
        iv.layer.cornerRadius = 29.0;
        iv.layer.borderWidth = 2.0;
        iv.layer.borderColor = accent.CGColor;
        iv.clipsToBounds = YES;
        avatarView = iv;
    } else {
        UILabel *lbl = [[UILabel alloc] initWithFrame:CGRectMake((cardW - 58) * 0.5, 16, 58, 58)];
        lbl.text = @"VIP";
        lbl.textColor = [UIColor whiteColor];
        lbl.backgroundColor = accent;
        lbl.font = [UIFont boldSystemFontOfSize:16.0];
        lbl.textAlignment = NSTextAlignmentCenter;
        lbl.layer.cornerRadius = 29.0;
        lbl.clipsToBounds = YES;
        avatarView = lbl;
    }
    [card addSubview:avatarView];

    UILabel *tLbl = [[UILabel alloc] initWithFrame:CGRectMake(16, 82, cardW - 32, 24)];
    tLbl.text = title;
    tLbl.textColor = [UIColor whiteColor];
    tLbl.font = [UIFont boldSystemFontOfSize:16.0];
    tLbl.textAlignment = NSTextAlignmentCenter;
    [card addSubview:tLbl];

    NSString *sysLine = [NSString stringWithFormat:@"iOS %@ • %@", UIDevice.currentDevice.systemVersion, NSBundle.mainBundle.infoDictionary[@"CFBundleDisplayName"] ?: @"App"];
    UILabel *sLbl = [[UILabel alloc] initWithFrame:CGRectMake(16, 106, cardW - 32, 16)];
    sLbl.text = sysLine;
    sLbl.textColor = [UIColor colorWithWhite:1.0 alpha:0.55];
    sLbl.font = [UIFont systemFontOfSize:11.0];
    sLbl.textAlignment = NSTextAlignmentCenter;
    [card addSubview:sLbl];

    UILabel *mLbl = [[UILabel alloc] initWithFrame:CGRectMake(16, 128, cardW - 32, 54)];
    mLbl.text = msg;
    mLbl.textColor = [UIColor colorWithWhite:1.0 alpha:0.88];
    mLbl.font = [UIFont systemFontOfSize:13.0];
    mLbl.textAlignment = NSTextAlignmentCenter;
    mLbl.numberOfLines = 3;
    [card addSubview:mLbl];

    CGFloat btnY = cardH - 52.0;
    if (btnTxt.length && btnUrl.length) {
        UIButton *openBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        openBtn.frame = CGRectMake(16, btnY - 46.0, cardW - 32, 38);
        openBtn.backgroundColor = accent;
        [openBtn setTitle:btnTxt forState:UIControlStateNormal];
        [openBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        openBtn.titleLabel.font = [UIFont boldSystemFontOfSize:14.0];
        openBtn.layer.cornerRadius = 10.0;
        [card addSubview:openBtn];
        lb_handler().onOpenLink = ^{
            NSURL *u = [NSURL URLWithString:btnUrl];
            if (u) [[UIApplication sharedApplication] openURL:u options:@{} completionHandler:nil];
        };
        [openBtn addTarget:lb_handler() action:@selector(openLink) forControlEvents:UIControlEventTouchUpInside];
    }

    UIButton *closeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
    closeBtn.frame = CGRectMake(16, btnY, cardW - 32, 36);
    closeBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.12];
    [closeBtn setTitle:@"Đóng" forState:UIControlStateNormal];
    [closeBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    closeBtn.titleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
    closeBtn.layer.cornerRadius = 10.0;
    [card addSubview:closeBtn];
    lb_handler().onCloseBox = ^{ lb_dismissBox(); };
    [closeBtn addTarget:lb_handler() action:@selector(closeBox) forControlEvents:UIControlEventTouchUpInside];
}

static void lb_showFloatingLogo(int attempt) {
    if (gLogoWin) return;
    UIWindowScene *ws = lb_activeScene();
    if (!ws && attempt < 15) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.6 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            lb_showFloatingLogo(attempt + 1);
        });
        return;
    }
    NSDictionary *cfg = lb_loadConfig();
    UIColor *accent = lb_colorFromHex(cfg[@"accent_color"], [UIColor systemBlueColor]);
    CGRect sb = [UIScreen mainScreen].bounds;
    CGRect frame = CGRectMake(sb.size.width - 72.0, sb.size.height * 0.35, 56.0, 56.0);

    gLogoWin = ws ? [[UIWindow alloc] initWithWindowScene:ws] : [[UIWindow alloc] initWithFrame:frame];
    gLogoWin.frame = frame;
    gLogoWin.windowLevel = UIWindowLevelAlert + 40.0;
    gLogoWin.backgroundColor = [UIColor clearColor];
    UIViewController *vc = [[UIViewController alloc] init];
    vc.view.backgroundColor = [UIColor clearColor];
    gLogoWin.rootViewController = vc;

    UIView *circle = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 56.0, 56.0)];
    circle.backgroundColor = [UIColor colorWithRed:0.08 green:0.11 blue:0.18 alpha:0.92];
    circle.layer.cornerRadius = 28.0;
    circle.layer.borderWidth = 2.5;
    circle.layer.borderColor = accent.CGColor;
    circle.clipsToBounds = YES;
    [vc.view addSubview:circle];

    UIImage *logoImg = lb_loadLogoImage();
    if (logoImg) {
        UIImageView *iv = [[UIImageView alloc] initWithFrame:circle.bounds];
        iv.image = logoImg;
        iv.contentMode = UIViewContentModeScaleAspectFill;
        [circle addSubview:iv];
    } else {
        UILabel *lbl = [[UILabel alloc] initWithFrame:circle.bounds];
        lbl.text = @"VIP";
        lbl.textColor = [UIColor whiteColor];
        lbl.font = [UIFont boldSystemFontOfSize:14.0];
        lbl.textAlignment = NSTextAlignmentCenter;
        [circle addSubview:lbl];
    }

    lb_handler().onTapLogo = ^{ lb_showInfoBox(); };
    [circle addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:lb_handler() action:@selector(tapLogo)]];
    [circle addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:lb_handler() action:@selector(panLogo:)]];
    gLogoWin.hidden = NO;
}

__attribute__((constructor))
static void lb_init(void) {
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        lb_showFloatingLogo(0);
    });
}

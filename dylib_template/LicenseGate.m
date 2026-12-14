#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <CommonCrypto/CommonHMAC.h>
#import <mach-o/dyld.h>
#import <sys/sysctl.h>
#import <dlfcn.h>

// Shared HMAC secret between ipa_mod.py / server.py and LicenseGate.dylib
static NSString *const kHMACSecret = @"dhieureg#2026!AntiCrack_9f8a7c6b";

__attribute__((used))
static const char kLicenseConfigSlot[8192] =
    "3105_KEY_START\0"
    "{\"title\":\"Kich hoat Key\",\"message\":\"Nhap Key de su dung\",\"keys\":[{\"key\":\"DHIEU-1D-001\",\"hours\":24}],\"api_url\":\"\",\"buy_url\":\"https://t.me/+nmtpX2cd9PpiMmVl\"}";

static BOOL gGateShowing = NO;
static NSTimer *gExpiryTimer = nil;
static NSTimer *gPillTimer = nil;
static UIWindow *gGateWin = nil;
static UIWindow *gPillWin = nil;
static UILabel *gPillLabel = nil;
static UIView *gPillBox = nil;
static UITextField *gGateTextField = nil;

@interface LGHandler : NSObject
@property (nonatomic, copy) void (^onActivate)(void);
@property (nonatomic, copy) void (^onBuy)(void);
@property (nonatomic, copy) void (^onTheme)(void);
@property (nonatomic, copy) void (^onPillTap)(void);
@end

@implementation LGHandler
- (void)tapActivate { if (self.onActivate) self.onActivate(); }
- (void)tapBuy { if (self.onBuy) self.onBuy(); }
- (void)tapTheme { if (self.onTheme) self.onTheme(); }
- (void)tapPill { if (self.onPillTap) self.onPillTap(); }
- (void)handlePan:(UIPanGestureRecognizer *)pan {
    UIView *v = pan.view;
    UIWindow *w = v.window;
    if (!w) return;
    CGPoint tr = [pan translationInView:w.superview ?: w];
    CGPoint c = w.center;
    CGRect sb = [UIScreen mainScreen].bounds;
    CGFloat nx = MAX(w.bounds.size.width * 0.5 + 4, MIN(sb.size.width - w.bounds.size.width * 0.5 - 4, c.x + tr.x));
    CGFloat ny = MAX(44, MIN(sb.size.height - w.bounds.size.height * 0.5 - 20, c.y + tr.y));
    w.center = CGPointMake(nx, ny);
    [pan setTranslation:CGPointMake(0, 0) inView:w.superview ?: w];
}
@end

static LGHandler *gHandler = nil;
static LGHandler *lg_handler(void) {
    if (!gHandler) gHandler = [[LGHandler alloc] init];
    return gHandler;
}

static NSString *lg_hmacSHA256(NSString *msg) {
    if (!msg) return @"";
    const char *cKey = [kHMACSecret UTF8String];
    const char *cData = [msg UTF8String];
    unsigned char cHMAC[CC_SHA256_DIGEST_LENGTH];
    CCHmac(kCCHmacAlgSHA256, cKey, strlen(cKey), cData, strlen(cData), cHMAC);
    NSMutableString *hex = [NSMutableString stringWithCapacity:CC_SHA256_DIGEST_LENGTH * 2];
    for (int i = 0; i < CC_SHA256_DIGEST_LENGTH; i++) {
        [hex appendFormat:@"%02x", cHMAC[i]];
    }
    return hex;
}

static UIColor *lg_colorFromHex(NSString *hex, UIColor *fallback) {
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

static BOOL lg_isDebuggerAttached(void) {
    int mib[4] = {CTL_KERN, KERN_PROC, KERN_PROC_PID, getpid()};
    struct kinfo_proc info;
    memset(&info, 0, sizeof(info));
    size_t size = sizeof(info);
    if (sysctl(mib, 4, &info, &size, NULL, 0) == 0) {
        if ((info.kp_proc.p_flag & P_TRACED) != 0) return YES;
    }
    return NO;
}

static void lg_antiDebug(void) {
    // Do not call ptrace(PT_DENY_ATTACH) or exit(0) in constructor on iOS TrollStore/JB
    // as it can cause instant launch crashes on some iOS versions.
}

static BOOL lg_hasSuspiciousDylib(void) {
    const char *badWords[] = {
        "frida", "cycript", "ssl_kill", "sslkill",
        "httpcanary", "mitmproxy", "patchgate", "keypatch",
        "localiap", "satella"
    };
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; i++) {
        const char *name = _dyld_get_image_name(i);
        if (!name) continue;
        NSString *fname = [[[NSString stringWithUTF8String:name] lastPathComponent] lowercaseString];
        for (size_t j = 0; j < sizeof(badWords) / sizeof(badWords[0]); j++) {
            if ([fname containsString:[NSString stringWithUTF8String:badWords[j]]]) return YES;
        }
    }
    return NO;
}

static NSDictionary *lg_loadConfig(void) {
    NSString *jsonPath = [[NSBundle mainBundle] pathForResource:@"dhieureg_key" ofType:@"json"];
    if (jsonPath) {
        NSData *fData = [NSData dataWithContentsOfFile:jsonPath];
        if (fData.length > 0) {
            id fObj = [NSJSONSerialization JSONObjectWithData:fData options:0 error:nil];
            if ([fObj isKindOfClass:[NSDictionary class]]) {
                NSDictionary *d = (NSDictionary *)fObj;
                NSString *sig = [d[@"sig"] isKindOfClass:[NSString class]] ? d[@"sig"] : @"";
                NSString *api = [d[@"api_url"] isKindOfClass:[NSString class]] ? d[@"api_url"] : @"";
                NSString *buy = [d[@"buy_url"] isKindOfClass:[NSString class]] ? d[@"buy_url"] : @"";
                NSArray *keys = [d[@"keys"] isKindOfClass:[NSArray class]] ? d[@"keys"] : @[];
                NSString *payload = [NSString stringWithFormat:@"%@|%@|%lu", api, buy, (unsigned long)keys.count];
                if (![sig isEqualToString:lg_hmacSHA256(payload)]) return nil;
                return d;
            }
        }
    }
    const char *marker = "3105_KEY_START";
    size_t mlen = strlen(marker);
    if (memcmp(kLicenseConfigSlot, marker, mlen) != 0) return nil;
    const char *jsonPtr = kLicenseConfigSlot + mlen + 1;
    if (*jsonPtr != '{') return nil;
    NSData *data = [NSData dataWithBytes:jsonPtr length:strnlen(jsonPtr, sizeof(kLicenseConfigSlot) - mlen - 1)];
    if (!data.length) return nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [obj isKindOfClass:[NSDictionary class]] ? (NSDictionary *)obj : nil;
}

static NSDictionary *lg_effectiveUI(NSDictionary *localCfg) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSDictionary *srv = [ud dictionaryForKey:@"com.dhieureg.ui.server_cfg"] ?: @{};
    NSMutableDictionary *ui = [NSMutableDictionary dictionary];

    ui[@"menu_title"] = ([srv[@"menu_title"] isKindOfClass:[NSString class]] && [srv[@"menu_title"] length]) ? srv[@"menu_title"]
        : (([localCfg[@"title"] isKindOfClass:[NSString class]] && [localCfg[@"title"] length]) ? localCfg[@"title"] : @"KÍCH HOẠT KEY @dhieureg");
    ui[@"menu_subtitle"] = ([srv[@"menu_subtitle"] isKindOfClass:[NSString class]] && [srv[@"menu_subtitle"] length]) ? srv[@"menu_subtitle"]
        : (([localCfg[@"message"] isKindOfClass:[NSString class]] && [localCfg[@"message"] length]) ? localCfg[@"message"] : @"Nhập key để mở khóa menu.");
    ui[@"buy_url"] = ([srv[@"buy_url"] isKindOfClass:[NSString class]] && [srv[@"buy_url"] length]) ? srv[@"buy_url"]
        : ([localCfg[@"buy_url"] isKindOfClass:[NSString class]] ? localCfg[@"buy_url"] : @"");
    ui[@"buy_btn_text"] = ([srv[@"buy_btn_text"] isKindOfClass:[NSString class]] && [srv[@"buy_btn_text"] length]) ? srv[@"buy_btn_text"] : @"Mua Key (Telegram)";
    ui[@"badge_text"] = ([srv[@"badge_text"] isKindOfClass:[NSString class]] && [srv[@"badge_text"] length]) ? srv[@"badge_text"] : @"@dhieureg";

    NSString *userAccent = [ud stringForKey:@"com.dhieureg.ui.accent_hex"];
    NSString *userBg = [ud stringForKey:@"com.dhieureg.ui.bg_hex"];
    ui[@"accent_color"] = userAccent.length ? userAccent : (([srv[@"accent_color"] isKindOfClass:[NSString class]] && [srv[@"accent_color"] length]) ? srv[@"accent_color"] : @"#3b82f6");
    ui[@"bg_color"] = userBg.length ? userBg : (([srv[@"bg_color"] isKindOfClass:[NSString class]] && [srv[@"bg_color"] length]) ? srv[@"bg_color"] : @"#0f172a");
    ui[@"text_color"] = ([srv[@"text_color"] isKindOfClass:[NSString class]] && [srv[@"text_color"] length]) ? srv[@"text_color"] : @"#f8fafc";

    id userShow = [ud objectForKey:@"com.dhieureg.ui.show_pill"];
    BOOL showPill = userShow ? [userShow boolValue] : ([srv[@"show_timer_badge"] respondsToSelector:@selector(boolValue)] ? [srv[@"show_timer_badge"] boolValue] : YES);
    ui[@"show_timer_badge"] = @(showPill);
    return ui;
}

static void lg_saveServerUI(NSDictionary *srvUI) {
    if (![srvUI isKindOfClass:[NSDictionary class]] || !srvUI.count) return;
    [[NSUserDefaults standardUserDefaults] setObject:srvUI forKey:@"com.dhieureg.ui.server_cfg"];
    [[NSUserDefaults standardUserDefaults] synchronize];
}

static NSString *lg_deviceID(void) {
    NSString *idfv = UIDevice.currentDevice.identifierForVendor.UUIDString;
    return idfv.length ? idfv : @"UNKNOWN-DEVICE";
}

static NSString *lg_savedKeyDefaultsKey(void) { return @"com.dhieureg.licensegate.activated_key"; }
static NSString *lg_savedExpDefaultsKey(void) { return @"com.dhieureg.licensegate.expires_at"; }
static NSString *lg_savedSigDefaultsKey(void) { return @"com.dhieureg.licensegate.sig"; }

static double lg_lookupKeyHours(NSString *inputKey, NSArray *allowedKeys) {
    NSString *clean = [inputKey stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!clean.length) return -1.0;
    for (id item in allowedKeys) {
        if ([item isKindOfClass:[NSString class]]) {
            NSString *k = [(NSString *)item stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (k.length > 0 && [k isEqualToString:clean]) return 0.0;
        } else if ([item isKindOfClass:[NSDictionary class]]) {
            NSDictionary *d = (NSDictionary *)item;
            NSString *k = [d[@"key"] isKindOfClass:[NSString class]] ? [d[@"key"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";
            if (k.length > 0 && [k isEqualToString:clean]) {
                double hrs = [d[@"hours"] respondsToSelector:@selector(doubleValue)] ? [d[@"hours"] doubleValue] : 0.0;
                return hrs >= 0.0 ? hrs : 0.0;
            }
        }
    }
    return -1.0;
}

static UIWindowScene *lg_activeScene(void) {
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

static UIViewController *lg_topVC(void) {
    UIWindow *keyWindow = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)scene;
        for (UIWindow *w in ws.windows) {
            if (w == gPillWin) continue;
            if (w.isKeyWindow) { keyWindow = w; break; }
        }
        if (!keyWindow) {
            for (UIWindow *w in ws.windows) {
                if (w != gPillWin) { keyWindow = w; break; }
            }
        }
        if (keyWindow) break;
    }
    UIViewController *vc = keyWindow.rootViewController;
    while (vc.presentedViewController && ![vc.presentedViewController isKindOfClass:[UIAlertController class]]) {
        vc = vc.presentedViewController;
    }
    return vc;
}

static void lg_showGate(NSString *errorHint);
static void lg_updateFloatingPill(void);

static void lg_fetchServerUI(NSString *apiURL, void (^done)(void)) {
    if (!apiURL.length) { if (done) done(); return; }
    NSString *uiURLStr = [apiURL stringByReplacingOccurrencesOfString:@"/api/verify" withString:@"/api/ui-config"];
    NSURL *u = [NSURL URLWithString:uiURLStr];
    if (!u) { if (done) done(); return; }
    NSURLRequest *req = [NSURLRequest requestWithURL:u cachePolicy:NSURLRequestReloadIgnoringLocalCacheData timeoutInterval:5.0];
    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        if (!err && data.length > 0) {
            id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            if ([obj isKindOfClass:[NSDictionary class]]) {
                NSDictionary *d = (NSDictionary *)obj;
                NSDictionary *cfg = [d[@"config"] isKindOfClass:[NSDictionary class]] ? d[@"config"] : nil;
                NSString *sig = [d[@"sig"] isKindOfClass:[NSString class]] ? d[@"sig"] : @"";
                long long ts = [d[@"ts"] respondsToSelector:@selector(longLongValue)] ? [d[@"ts"] longLongValue] : 0;
                if (cfg && sig.length > 0) {
                    NSString *payload = [NSString stringWithFormat:@"%@|%@|%@|%lld",
                        cfg[@"menu_title"] ?: @"", cfg[@"accent_color"] ?: @"", cfg[@"bg_color"] ?: @"", ts];
                    if ([sig isEqualToString:lg_hmacSHA256(payload)]) {
                        lg_saveServerUI(cfg);
                    }
                }
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            lg_updateFloatingPill();
            if (done) done();
        });
    }] resume];
}

static void lg_showActivatedToast(double hours) {
    UIViewController *top = lg_topVC();
    if (!top) return;
    NSString *dur = @"Vĩnh viễn";
    NSString *expLine = @"";
    if (hours > 0) {
        if (hours >= 720) dur = [NSString stringWithFormat:@"%.0f tháng (%.0f giờ)", hours / 720.0, hours];
        else if (hours >= 168) dur = [NSString stringWithFormat:@"%.0f tuần (%.0f giờ)", hours / 168.0, hours];
        else if (hours >= 24) dur = [NSString stringWithFormat:@"%.0f ngày (%.0f giờ)", hours / 24.0, hours];
        else dur = [NSString stringWithFormat:@"%.0f giờ", hours];
        NSDate *expDate = [NSDate dateWithTimeIntervalSinceNow:(hours * 3600.0)];
        NSDateFormatter *df = [[NSDateFormatter alloc] init];
        df.dateFormat = @"dd/MM/yyyy HH:mm";
        expLine = [NSString stringWithFormat:@"\nHết hạn: %@", [df stringFromDate:expDate]];
    }
    UIAlertController *ok = [UIAlertController alertControllerWithTitle:@"Kích hoạt thành công"
                                                                message:[NSString stringWithFormat:@"Thời hạn: %@ (tính 24/24)%@", dur, expLine]
                                                         preferredStyle:UIAlertControllerStyleAlert];
    [ok addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [top presentViewController:ok animated:YES completion:nil];
}

static void lg_verifyOnline(NSString *key, NSString *apiURL, void (^completion)(BOOL ok, double hours, NSString *msg)) {
    NSURL *url = [NSURL URLWithString:apiURL];
    if (!url) { completion(NO, -1, @"URL server không hợp lệ"); return; }

    NSString *dev = lg_deviceID();
    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 10.0;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    NSDictionary *body = @{@"key": key ?: @"", @"device": dev};
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];

    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err) { completion(NO, -1, @"Không kết nối được server key."); return; }
            NSInteger code = [(NSHTTPURLResponse *)resp statusCode];
            if (data.length > 0) {
                id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                if ([obj isKindOfClass:[NSDictionary class]]) {
                    NSDictionary *d = (NSDictionary *)obj;
                    BOOL ok = ([d[@"ok"] respondsToSelector:@selector(boolValue)] && [d[@"ok"] boolValue]) ||
                              ([d[@"valid"] respondsToSelector:@selector(boolValue)] && [d[@"valid"] boolValue]);
                    if (ok && code >= 200 && code < 300) {
                        NSString *srvSig = [d[@"sig"] isKindOfClass:[NSString class]] ? d[@"sig"] : @"";
                        if (srvSig.length > 0) {
                            long long ts = [d[@"ts"] respondsToSelector:@selector(longLongValue)] ? [d[@"ts"] longLongValue] : 0;
                            long long nowTs = (long long)[[NSDate date] timeIntervalSince1970];
                            if (llabs(nowTs - ts) > 600) {
                                completion(NO, -1, @"Phản hồi server hết hạn (sai giờ máy).");
                                return;
                            }
                            NSString *expected = lg_hmacSHA256([NSString stringWithFormat:@"%@|%@|%lld", key ?: @"", dev, ts]);
                            if (![srvSig isEqualToString:expected]) {
                                completion(NO, -1, @"Phát hiện giả mạo phản hồi Server!");
                                return;
                            }
                        }
                        if ([d[@"ui"] isKindOfClass:[NSDictionary class]]) {
                            lg_saveServerUI(d[@"ui"]);
                        }
                        double hrs = [d[@"hours"] respondsToSelector:@selector(doubleValue)] ? [d[@"hours"] doubleValue] : 0.0;
                        completion(YES, hrs, nil);
                        return;
                    }
                    NSString *m = [d[@"message"] isKindOfClass:[NSString class]] ? d[@"message"] : @"Key không hợp lệ hoặc đã hết hạn.";
                    completion(NO, -1, m);
                    return;
                }
            }
            completion(NO, -1, @"Key không hợp lệ.");
        });
    }] resume];
}

static void lg_saveActivation(NSString *key, double hours) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    long long expInt = (hours > 0) ? (long long)([[NSDate date] timeIntervalSince1970] + (hours * 3600.0)) : 0;
    NSString *sig = lg_hmacSHA256([NSString stringWithFormat:@"%@|%lld|%@", key, expInt, lg_deviceID()]);
    [ud setObject:key forKey:lg_savedKeyDefaultsKey()];
    [ud setDouble:(double)expInt forKey:lg_savedExpDefaultsKey()];
    [ud setObject:sig forKey:lg_savedSigDefaultsKey()];
    [ud synchronize];
}

static BOOL lg_verifySavedSignature(NSString *key, double exp) {
    if (!key.length) return NO;
    NSString *savedSig = [[NSUserDefaults standardUserDefaults] stringForKey:lg_savedSigDefaultsKey()] ?: @"";
    NSString *expected = lg_hmacSHA256([NSString stringWithFormat:@"%@|%lld|%@", key, (long long)exp, lg_deviceID()]);
    return [savedSig isEqualToString:expected];
}

static void lg_clearActivation(void) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    [ud removeObjectForKey:lg_savedKeyDefaultsKey()];
    [ud removeObjectForKey:lg_savedExpDefaultsKey()];
    [ud removeObjectForKey:lg_savedSigDefaultsKey()];
    [ud synchronize];
    if (gPillWin) { gPillWin.hidden = YES; gPillWin = nil; gPillLabel = nil; gPillBox = nil; }
}

static void lg_openInAppThemeMenu(BOOL fromGate) {
    UIViewController *top = fromGate ? gGateWin.rootViewController : lg_topVC();
    if (!top) return;

    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSString *savedKey = [ud stringForKey:lg_savedKeyDefaultsKey()] ?: @"Chưa kích hoạt";
    double exp = [ud doubleForKey:lg_savedExpDefaultsKey()];
    NSString *remStr = @"Vĩnh viễn";
    if (exp > 0) {
        double rem = MAX(0.0, exp - [[NSDate date] timeIntervalSince1970]);
        long d = (long)(rem / 86400);
        long h = ((long)rem % 86400) / 3600;
        long m = ((long)rem % 3600) / 60;
        remStr = d > 0 ? [NSString stringWithFormat:@"%ld ngày %ldg %ldp", d, h, m] : [NSString stringWithFormat:@"%ldg %ldp", h, m];
    }

    NSString *info = [NSString stringWithFormat:@"Key: %@\nCòn lại: %@\nIDFV: %@", savedKey, remStr, lg_deviceID()];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"🎨 Chỉnh Giao Diện Menu"
                                                                   message:info
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    if (UIDevice.currentDevice.userInterfaceIdiom == UIUserInterfaceIdiomPad) {
        sheet.popoverPresentationController.sourceView = top.view;
        sheet.popoverPresentationController.sourceRect = CGRectMake(top.view.bounds.size.width * 0.5, top.view.bounds.size.height * 0.5, 1, 1);
    }

    NSArray *presets = @[
        @[@"🔵 Xanh Dương", @"#3b82f6", @"#0f172a"],
        @[@"🔴 Đỏ Rực", @"#ef4444", @"#18181b"],
        @[@"🟣 Tím Neon", @"#a855f7", @"#130f26"],
        @[@"🟡 Vàng Gold", @"#f59e0b", @"#1c1917"],
        @[@"🟢 Xanh Lá", @"#22c55e", @"#052e16"],
        @[@"🩷 Hồng Pastel", @"#ec4899", @"#1f1224"]
    ];
    for (NSArray *p in presets) {
        [sheet addAction:[UIAlertAction actionWithTitle:p[0] style:UIAlertActionStyleDefault handler:^(UIAlertAction * _Nonnull a) {
            [ud setObject:p[1] forKey:@"com.dhieureg.ui.accent_hex"];
            [ud setObject:p[2] forKey:@"com.dhieureg.ui.bg_hex"];
            [ud synchronize];
            lg_updateFloatingPill();
            if (fromGate) lg_showGate(nil);
        }]];
    }

    BOOL curShow = ([ud objectForKey:@"com.dhieureg.ui.show_pill"] == nil) ? YES : [ud boolForKey:@"com.dhieureg.ui.show_pill"];
    [sheet addAction:[UIAlertAction actionWithTitle:(curShow ? @"🙈 Ẩn thanh nổi thời gian" : @"👁️ Hiện thanh nổi thời gian")
                                              style:UIAlertActionStyleDefault
                                            handler:^(UIAlertAction * _Nonnull a) {
        [ud setBool:!curShow forKey:@"com.dhieureg.ui.show_pill"];
        [ud synchronize];
        lg_updateFloatingPill();
    }]];

    if (!fromGate) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"🔄 Đổi Key khác" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull a) {
            lg_clearActivation();
            lg_showGate(nil);
        }]];
    }

    [sheet addAction:[UIAlertAction actionWithTitle:@"Đóng" style:UIAlertActionStyleCancel handler:nil]];
    [top presentViewController:sheet animated:YES completion:nil];
}

static void lg_updateFloatingPill(void) {
    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSString *savedKey = [ud stringForKey:lg_savedKeyDefaultsKey()];
    if (!savedKey.length || gGateShowing) {
        if (gPillWin) gPillWin.hidden = YES;
        return;
    }

    NSDictionary *ui = lg_effectiveUI(lg_loadConfig());
    if (![ui[@"show_timer_badge"] boolValue]) {
        if (gPillWin) gPillWin.hidden = YES;
        return;
    }

    double exp = [ud doubleForKey:lg_savedExpDefaultsKey()];
    NSString *remTxt = @"VIP";
    if (exp > 0) {
        double rem = MAX(0.0, exp - [[NSDate date] timeIntervalSince1970]);
        long d = (long)(rem / 86400);
        long h = ((long)rem % 86400) / 3600;
        long m = ((long)rem % 3600) / 60;
        long s = (long)rem % 60;
        if (d > 0) remTxt = [NSString stringWithFormat:@"%ldn %ldg %ldp", d, h, m];
        else remTxt = [NSString stringWithFormat:@"%02ldg:%02ldp:%02lds", h, m, s];
    }

    UIColor *accent = lg_colorFromHex(ui[@"accent_color"], [UIColor systemBlueColor]);
    UIColor *bg = lg_colorFromHex(ui[@"bg_color"], [UIColor colorWithRed:0.06 green:0.09 blue:0.16 alpha:1.0]);
    UIColor *txt = lg_colorFromHex(ui[@"text_color"], [UIColor whiteColor]);

    if (!gPillWin) {
        CGRect sb = [UIScreen mainScreen].bounds;
        UIWindowScene *ws = lg_activeScene();
        gPillWin = ws ? [[UIWindow alloc] initWithWindowScene:ws] : [[UIWindow alloc] initWithFrame:CGRectMake(sb.size.width - 186, 50, 176, 30)];
        gPillWin.frame = CGRectMake(sb.size.width - 186, 50, 176, 30);
        gPillWin.windowLevel = UIWindowLevelAlert + 50.0;
        gPillWin.backgroundColor = [UIColor clearColor];
        UIViewController *vc = [[UIViewController alloc] init];
        vc.view.backgroundColor = [UIColor clearColor];
        gPillWin.rootViewController = vc;

        gPillBox = [[UIView alloc] initWithFrame:gPillWin.bounds];
        gPillBox.layer.cornerRadius = 15.0;
        gPillBox.layer.borderWidth = 1.5;
        gPillBox.clipsToBounds = YES;
        [vc.view addSubview:gPillBox];

        gPillLabel = [[UILabel alloc] initWithFrame:CGRectMake(10, 2, gPillBox.bounds.size.width - 20, gPillBox.bounds.size.height - 4)];
        gPillLabel.font = [UIFont boldSystemFontOfSize:11.0];
        gPillLabel.textAlignment = NSTextAlignmentCenter;
        gPillLabel.adjustsFontSizeToFitWidth = YES;
        gPillLabel.minimumScaleFactor = 0.75;
        [gPillBox addSubview:gPillLabel];

        lg_handler().onPillTap = ^{ lg_openInAppThemeMenu(NO); };
        [gPillBox addGestureRecognizer:[[UITapGestureRecognizer alloc] initWithTarget:lg_handler() action:@selector(tapPill)]];
        [gPillBox addGestureRecognizer:[[UIPanGestureRecognizer alloc] initWithTarget:lg_handler() action:@selector(handlePan:)]];
    } else if (!gPillWin.windowScene) {
        UIWindowScene *ws = lg_activeScene();
        if (ws) gPillWin.windowScene = ws;
    }

    gPillBox.backgroundColor = [bg colorWithAlphaComponent:0.90];
    gPillBox.layer.borderColor = accent.CGColor;
    gPillLabel.textColor = txt;
    gPillLabel.text = [NSString stringWithFormat:@"%@ • %@", ui[@"badge_text"] ?: @"@dhieureg", remTxt];
    gPillWin.hidden = NO;

    if (!gPillTimer) {
        gPillTimer = [NSTimer scheduledTimerWithTimeInterval:1.0 repeats:YES block:^(NSTimer * _Nonnull timer) {
            lg_updateFloatingPill();
        }];
    }
}

static void lg_dismissGateWin(void) {
    gGateShowing = NO;
    gGateTextField = nil;
    if (gGateWin) {
        gGateWin.hidden = YES;
        gGateWin.rootViewController = nil;
        gGateWin = nil;
    }
    lg_updateFloatingPill();
}

static void lg_showGateWithRetry(int attempt, NSString *errorHint) {
    @try {
        if (gGateShowing && !errorHint.length) return;
        UIApplication *app = [UIApplication sharedApplication];
        if (!app) {
            if (attempt < 20) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    lg_showGateWithRetry(attempt + 1, errorHint);
                });
            }
            return;
        }

        lg_dismissGateWin();
        gGateShowing = YES;
        if (gPillWin) gPillWin.hidden = YES;

        CGRect sb = [UIScreen mainScreen].bounds;
        UIWindowScene *ws = lg_activeScene();
        UIWindow *win = ws ? [[UIWindow alloc] initWithWindowScene:ws] : [[UIWindow alloc] initWithFrame:sb];
        win.frame = sb;
        win.windowLevel = UIWindowLevelAlert + 100.0;
        win.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.65];
        UIViewController *vc = [[UIViewController alloc] init];
        vc.view.backgroundColor = [UIColor clearColor];
        win.rootViewController = vc;
        [win makeKeyAndVisible];
        gGateWin = win;

        NSDictionary *cfg = lg_loadConfig();
        if (!cfg) {
            UIAlertController *tamper = [UIAlertController alertControllerWithTitle:@"Bảo mật"
                                                                            message:@"Phát hiện chỉnh sửa tệp cấu hình (dhieureg_key.json)."
                                                                     preferredStyle:UIAlertControllerStyleAlert];
            [tamper addAction:[UIAlertAction actionWithTitle:@"Thoát" style:UIAlertActionStyleDestructive handler:^(UIAlertAction * _Nonnull a) { exit(0); }]];
            dispatch_async(dispatch_get_main_queue(), ^{ [vc presentViewController:tamper animated:YES completion:nil]; });
            return;
        }

        NSDictionary *ui = lg_effectiveUI(cfg);
        UIColor *accent = lg_colorFromHex(ui[@"accent_color"], [UIColor systemBlueColor]);
        UIColor *bg = lg_colorFromHex(ui[@"bg_color"], [UIColor colorWithRed:0.06 green:0.09 blue:0.16 alpha:1.0]);
        UIColor *txt = lg_colorFromHex(ui[@"text_color"], [UIColor whiteColor]);

        NSArray *allowedKeys = [cfg[@"keys"] isKindOfClass:[NSArray class]] ? cfg[@"keys"] : @[];
        NSString *apiURL = [cfg[@"api_url"] isKindOfClass:[NSString class]] ? [cfg[@"api_url"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";
        NSString *buyURL = [ui[@"buy_url"] isKindOfClass:[NSString class]] ? [ui[@"buy_url"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";

        CGFloat cardW = MIN(330.0, sb.size.width - 36.0);
        CGFloat cardH = errorHint.length ? 305.0 : 275.0;
        UIView *card = [[UIView alloc] initWithFrame:CGRectMake((sb.size.width - cardW) * 0.5, (sb.size.height - cardH) * 0.45, cardW, cardH)];
        card.backgroundColor = [bg colorWithAlphaComponent:0.96];
        card.layer.cornerRadius = 18.0;
        card.layer.borderWidth = 2.0;
        card.layer.borderColor = accent.CGColor;
        [vc.view addSubview:card];

        // Header icon + Title + Theme button
        CGFloat y = 16.0;
        NSString *iconPath = [[NSBundle mainBundle] pathForResource:@"icon" ofType:@"png"];
        if (iconPath) {
            UIImageView *iv = [[UIImageView alloc] initWithFrame:CGRectMake(16, y, 40, 40)];
            iv.image = [UIImage imageWithContentsOfFile:iconPath];
            iv.layer.cornerRadius = 10.0;
            iv.clipsToBounds = YES;
            [card addSubview:iv];
        }
        CGFloat txX = iconPath ? 66.0 : 16.0;
        UILabel *titleLbl = [[UILabel alloc] initWithFrame:CGRectMake(txX, y, cardW - txX - 48, 22)];
        titleLbl.text = ui[@"menu_title"];
        titleLbl.textColor = txt;
        titleLbl.font = [UIFont boldSystemFontOfSize:16.0];
        [card addSubview:titleLbl];

        UIButton *themeBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        themeBtn.frame = CGRectMake(cardW - 44, y, 30, 30);
        [themeBtn setTitle:@"🎨" forState:UIControlStateNormal];
        themeBtn.titleLabel.font = [UIFont systemFontOfSize:18.0];
        [card addSubview:themeBtn];

        UILabel *subLbl = [[UILabel alloc] initWithFrame:CGRectMake(txX, y + 23, cardW - txX - 16, 36)];
        subLbl.text = ui[@"menu_subtitle"];
        subLbl.textColor = [txt colorWithAlphaComponent:0.78];
        subLbl.font = [UIFont systemFontOfSize:12.0];
        subLbl.numberOfLines = 2;
        [card addSubview:subLbl];
        y += 66.0;

        if (errorHint.length) {
            UILabel *errLbl = [[UILabel alloc] initWithFrame:CGRectMake(16, y, cardW - 32, 26)];
            errLbl.text = [NSString stringWithFormat:@"⚠️ %@", errorHint];
            errLbl.textColor = [UIColor colorWithRed:0.98 green:0.45 blue:0.45 alpha:1.0];
            errLbl.font = [UIFont boldSystemFontOfSize:12.0];
            errLbl.numberOfLines = 2;
            [card addSubview:errLbl];
            y += 30.0;
        }

        UITextField *tf = [[UITextField alloc] initWithFrame:CGRectMake(16, y, cardW - 32, 42)];
        tf.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.08];
        tf.textColor = txt;
        tf.attributedPlaceholder = [[NSAttributedString alloc] initWithString:@"Nhập Key tại đây..."
                                                                 attributes:@{NSForegroundColorAttributeName: [txt colorWithAlphaComponent:0.45]}];
        tf.layer.cornerRadius = 10.0;
        tf.layer.borderWidth = 1.0;
        tf.layer.borderColor = [accent colorWithAlphaComponent:0.6].CGColor;
        tf.leftView = [[UIView alloc] initWithFrame:CGRectMake(0, 0, 12, 42)];
        tf.leftViewMode = UITextFieldViewModeAlways;
        tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
        tf.autocorrectionType = UITextAutocorrectionTypeNo;
        [card addSubview:tf];
        gGateTextField = tf;
        y += 54.0;

        UIButton *actBtn = [UIButton buttonWithType:UIButtonTypeSystem];
        actBtn.frame = CGRectMake(16, y, cardW - 32, 42);
        actBtn.backgroundColor = accent;
        [actBtn setTitle:@"Kích hoạt" forState:UIControlStateNormal];
        [actBtn setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
        actBtn.titleLabel.font = [UIFont boldSystemFontOfSize:15.0];
        actBtn.layer.cornerRadius = 10.0;
        [card addSubview:actBtn];
        y += 50.0;

        if (buyURL.length > 0) {
            UIButton *buyBtn = [UIButton buttonWithType:UIButtonTypeSystem];
            buyBtn.frame = CGRectMake(16, y, cardW - 32, 36);
            buyBtn.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.10];
            [buyBtn setTitle:ui[@"buy_btn_text"] forState:UIControlStateNormal];
            [buyBtn setTitleColor:txt forState:UIControlStateNormal];
            buyBtn.titleLabel.font = [UIFont systemFontOfSize:13.0 weight:UIFontWeightSemibold];
            buyBtn.layer.cornerRadius = 10.0;
            [card addSubview:buyBtn];
            [buyBtn addTarget:lg_handler() action:@selector(tapBuy) forControlEvents:UIControlEventTouchUpInside];
        }

        lg_handler().onTheme = ^{ lg_openInAppThemeMenu(YES); };
        lg_handler().onBuy = ^{
            NSURL *u = [NSURL URLWithString:buyURL];
            if (u) [[UIApplication sharedApplication] openURL:u options:@{} completionHandler:nil];
        };
        lg_handler().onActivate = ^{
            NSString *entered = gGateTextField.text ?: @"";
            if (apiURL.length > 0) {
                lg_verifyOnline(entered, apiURL, ^(BOOL ok, double hrs, NSString *msg) {
                    if (ok) {
                        lg_saveActivation(entered, hrs);
                        lg_dismissGateWin();
                        lg_showActivatedToast(hrs);
                    } else {
                        lg_showGate(msg ?: @"Key không hợp lệ!");
                    }
                });
            } else {
                double hrs = lg_lookupKeyHours(entered, allowedKeys);
                if (hrs >= 0.0) {
                    lg_saveActivation(entered, hrs);
                    lg_dismissGateWin();
                    lg_showActivatedToast(hrs);
                } else {
                    lg_showGate(@"Key không đúng, vui lòng kiểm tra lại!");
                }
            }
        };
        [themeBtn addTarget:lg_handler() action:@selector(tapTheme) forControlEvents:UIControlEventTouchUpInside];
        [actBtn addTarget:lg_handler() action:@selector(tapActivate) forControlEvents:UIControlEventTouchUpInside];
    } @catch (NSException *ex) {
        lg_dismissGateWin();
    }
}

static void lg_showGate(NSString *errorHint) {
    lg_showGateWithRetry(0, errorHint);
}

static void lg_checkNow(void) {
    if (lg_isDebuggerAttached() || lg_hasSuspiciousDylib()) {
        lg_showGate(@"Phát hiện công cụ debug/crack!");
        return;
    }

    NSDictionary *cfg = lg_loadConfig();
    if (!cfg) {
        lg_showGate(@"Lỗi cấu hình bảo mật!");
        return;
    }
    NSArray *allowedKeys = [cfg[@"keys"] isKindOfClass:[NSArray class]] ? cfg[@"keys"] : @[];
    NSString *apiURL = [cfg[@"api_url"] isKindOfClass:[NSString class]] ? [cfg[@"api_url"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";

    if (apiURL.length > 0) lg_fetchServerUI(apiURL, nil);

    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSString *saved = [ud stringForKey:lg_savedKeyDefaultsKey()];
    double exp = [ud doubleForKey:lg_savedExpDefaultsKey()];

    if (saved.length > 0) {
        if (!lg_verifySavedSignature(saved, exp)) {
            lg_clearActivation();
            lg_showGate(@"Phát hiện chỉnh sửa dữ liệu kích hoạt!");
            return;
        }
        if (exp > 0.0 && [[NSDate date] timeIntervalSince1970] >= exp) {
            lg_clearActivation();
            lg_showGate(@"Key của bạn đã hết hạn!");
            return;
        }
    }

    if (apiURL.length > 0) {
        if (saved.length > 0) {
            lg_verifyOnline(saved, apiURL, ^(BOOL ok, double hrs, NSString *msg) {
                if (!ok) {
                    lg_clearActivation();
                    lg_showGate(msg);
                } else {
                    lg_updateFloatingPill();
                }
            });
        } else {
            lg_showGate(nil);
        }
    } else {
        if (lg_lookupKeyHours(saved ?: @"", allowedKeys) < 0.0) {
            lg_showGate(nil);
        } else {
            lg_updateFloatingPill();
        }
    }
}

__attribute__((constructor))
static void lg_init(void) {
    lg_antiDebug();

    [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidBecomeActiveNotification
                                                    object:nil
                                                     queue:[NSOperationQueue mainQueue]
                                                usingBlock:^(NSNotification * _Nonnull note) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            lg_checkNow();
        });
    }];

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        lg_checkNow();
        if (!gExpiryTimer) {
            gExpiryTimer = [NSTimer scheduledTimerWithTimeInterval:60.0 repeats:YES block:^(NSTimer * _Nonnull timer) {
                lg_checkNow();
            }];
        }
    });
}

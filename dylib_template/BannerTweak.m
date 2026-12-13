#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

// 4096-byte embedded config slot patched by CongCu_SuaIPA.pyw on Windows.
// Keep volatile/used so clang never strips it under -Os.
__attribute__((used))
static const char kBannerConfigSlot[4096] =
    "3105_CFG_START\0"
    "{\"title\":\"Thong bao\",\"message\":\"Chao mung ban!\",\"button_text\":\"Mo Kenh\",\"button_url\":\"https://t.me/\",\"close_text\":\"Dong\"}";

static UIViewController *bt_topViewController(void) {
    UIWindow *keyWindow = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (scene.activationState != UISceneActivationStateForegroundActive) continue;
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        UIWindowScene *ws = (UIWindowScene *)scene;
        for (UIWindow *w in ws.windows) {
            if (w.isKeyWindow) { keyWindow = w; break; }
        }
        if (!keyWindow && ws.windows.count > 0) keyWindow = ws.windows.firstObject;
        if (keyWindow) break;
    }
    if (!keyWindow) {
        #pragma clang diagnostic push
        #pragma clang diagnostic ignored "-Wdeprecated-declarations"
        keyWindow = UIApplication.sharedApplication.keyWindow;
        #pragma clang diagnostic pop
    }
    UIViewController *vc = keyWindow.rootViewController;
    while (vc.presentedViewController) {
        vc = vc.presentedViewController;
    }
    return vc;
}

static NSDictionary *bt_loadConfig(void) {
    const char *marker = "3105_CFG_START";
    size_t mlen = strlen(marker);
    if (memcmp(kBannerConfigSlot, marker, mlen) != 0) return nil;
    const char *jsonPtr = kBannerConfigSlot + mlen + 1;
    if (*jsonPtr != '{') return nil;
    NSData *data = [NSData dataWithBytes:jsonPtr length:strnlen(jsonPtr, sizeof(kBannerConfigSlot) - mlen - 1)];
    if (!data.length) return nil;
    id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
    return [obj isKindOfClass:[NSDictionary class]] ? (NSDictionary *)obj : nil;
}

static NSURL *bt_telegramSchemeURL(NSURL *url) {
    if (!url) return nil;
    NSString *host = url.host.lowercaseString;
    if ([host isEqualToString:@"t.me"] || [host isEqualToString:@"telegram.me"]) {
        NSString *path = [url.path stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
        if ([path hasPrefix:@"+"]) {
            NSString *invite = [path substringFromIndex:1];
            if (invite.length > 0) {
                return [NSURL URLWithString:[NSString stringWithFormat:@"tg://join?invite=%@", invite]];
            }
        } else if (path.length > 0) {
            NSString *domain = [[path componentsSeparatedByString:@"/"] firstObject];
            if (domain.length > 0) {
                return [NSURL URLWithString:[NSString stringWithFormat:@"tg://resolve?domain=%@", domain]];
            }
        }
    }
    return nil;
}

static BOOL bt_openViaWorkspace(NSURL *url) {
    if (!url) return NO;
    Class cls = NSClassFromString(@"LSApplicationWorkspace");
    SEL defSel = NSSelectorFromString(@"defaultWorkspace");
    SEL openSel = NSSelectorFromString(@"openURL:withOptions:");
    if (!cls || ![cls respondsToSelector:defSel]) return NO;
    #pragma clang diagnostic push
    #pragma clang diagnostic ignored "-Warc-performSelector-leaks"
    id ws = [cls performSelector:defSel];
    if (ws && [ws respondsToSelector:openSel]) {
        BOOL (*fn)(id, SEL, NSURL *, NSDictionary *) = (BOOL (*)(id, SEL, NSURL *, NSDictionary *))[ws methodForSelector:openSel];
        if (fn) {
            return fn(ws, openSel, url, nil);
        }
    }
    #pragma clang diagnostic pop
    return NO;
}

static void bt_openURLRaw(NSURL *url, void (^done)(BOOL ok)) {
    if (!url) { if (done) done(NO); return; }
    if (bt_openViaWorkspace(url)) {
        if (done) done(YES);
        return;
    }
    UIWindowScene *activeScene = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
        if (scene.activationState == UISceneActivationStateForegroundActive && [scene isKindOfClass:[UIWindowScene class]]) {
            activeScene = (UIWindowScene *)scene;
            break;
        }
    }
    if (activeScene && [activeScene respondsToSelector:@selector(openURL:options:completionHandler:)]) {
        [activeScene openURL:url options:nil completionHandler:^(BOOL success) {
            if (success) {
                if (done) done(YES);
            } else {
                [UIApplication.sharedApplication openURL:url options:@{} completionHandler:done];
            }
        }];
    } else {
        [UIApplication.sharedApplication openURL:url options:@{} completionHandler:done];
    }
}

static void bt_openURLSmart(NSURL *url) {
    if (!url) return;
    NSURL *tgURL = bt_telegramSchemeURL(url);
    if (tgURL) {
        bt_openURLRaw(tgURL, ^(BOOL ok) {
            if (!ok) {
                bt_openURLRaw(url, nil);
            }
        });
    } else {
        bt_openURLRaw(url, nil);
    }
}

static void bt_showBannerWithRetry(int attempt) {
    NSDictionary *cfg = bt_loadConfig();
    NSString *title = [cfg[@"title"] isKindOfClass:[NSString class]] ? cfg[@"title"] : @"";
    NSString *message = [cfg[@"message"] isKindOfClass:[NSString class]] ? cfg[@"message"] : @"";
    NSString *btnText = [cfg[@"button_text"] isKindOfClass:[NSString class]] ? cfg[@"button_text"] : @"";
    NSString *rawURL = [cfg[@"button_url"] isKindOfClass:[NSString class]] ? cfg[@"button_url"] : @"";
    NSString *btnURL = [rawURL stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSString *closeText = [cfg[@"close_text"] isKindOfClass:[NSString class]] ? cfg[@"close_text"] : @"Đóng";
    if (!closeText.length) closeText = @"Đóng";

    if (!title.length && !message.length) return;

    UIViewController *top = bt_topViewController();
    if (!top) {
        if (attempt < 15) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.4 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                bt_showBannerWithRetry(attempt + 1);
            });
        }
        return;
    }

    NSURL *targetURL = (btnURL.length > 0) ? [NSURL URLWithString:btnURL] : nil;

    UIAlertController *alert = [UIAlertController alertControllerWithTitle:(title.length ? title : @"Thông báo")
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];

    if (btnText.length > 0 && targetURL) {
        [alert addAction:[UIAlertAction actionWithTitle:btnText
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction * _Nonnull action) {
            [[UIApplication sharedApplication] openURL:targetURL options:@{} completionHandler:nil];
        }]];
    }

    [alert addAction:[UIAlertAction actionWithTitle:closeText
                                              style:UIAlertActionStyleCancel
                                            handler:nil]];

    [top presentViewController:alert animated:YES completion:nil];
}

__attribute__((constructor))
static void bt_init(void) {
    NSDictionary *cfg = bt_loadConfig();
    NSString *rawURL = [cfg[@"button_url"] isKindOfClass:[NSString class]] ? cfg[@"button_url"] : @"";
    NSString *btnURL = [rawURL stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    BOOL autoOpen = [cfg[@"auto_open"] respondsToSelector:@selector(boolValue)] ? [cfg[@"auto_open"] boolValue] : NO;
    NSURL *targetURL = (btnURL.length > 0) ? [NSURL URLWithString:btnURL] : nil;

    __block BOOL didAutoOpen = NO;
    void (^tryAutoOpen)(void) = ^{
        if (didAutoOpen || !autoOpen || !targetURL) return;
        UIApplication *app = [UIApplication sharedApplication];
        if (!app) return;
        didAutoOpen = YES;
        [app openURL:targetURL options:@{} completionHandler:nil];
    };

    if (autoOpen && targetURL) {
        __block id obs = nil;
        obs = [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification
                                                                object:nil
                                                                 queue:[NSOperationQueue mainQueue]
                                                            usingBlock:^(NSNotification * _Nonnull note) {
            if (obs) {
                [[NSNotificationCenter defaultCenter] removeObserver:obs];
                obs = nil;
            }
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), tryAutoOpen);
        }];
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), tryAutoOpen);
    }

    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((autoOpen && targetURL ? 2.5 : 1.0) * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        bt_showBannerWithRetry(0);
    });
}

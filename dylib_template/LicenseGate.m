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
static UIWindow *gGateWin = nil;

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
    typedef int (*ptrace_fn)(int, pid_t, caddr_t, int);
    ptrace_fn pt = (ptrace_fn)dlsym(RTLD_DEFAULT, "ptrace");
    if (pt) {
        pt(31 /* PT_DENY_ATTACH */, 0, 0, 0);
    }
    if (lg_isDebuggerAttached()) {
        exit(0);
    }
}

static BOOL lg_hasSuspiciousDylib(void) {
    const char *badWords[] = {
        "frida", "cycript", "flex", "ssl_kill", "sslkill",
        "httpcanary", "mitm", "charles", "crack", "bypass",
        "patchgate", "keypatch", "localiap", "satella"
    };
    uint32_t count = _dyld_image_count();
    for (uint32_t i = 0; i < count; i++) {
        const char *name = _dyld_get_image_name(i);
        if (!name) continue;
        NSString *lower = [[NSString stringWithUTF8String:name] lowercaseString];
        for (size_t j = 0; j < sizeof(badWords) / sizeof(badWords[0]); j++) {
            NSString *bw = [NSString stringWithUTF8String:badWords[j]];
            if ([lower containsString:bw]) return YES;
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
                // Verify HMAC signature on dhieureg_key.json to prevent manual JSON tampering
                NSString *sig = [d[@"sig"] isKindOfClass:[NSString class]] ? d[@"sig"] : @"";
                NSString *api = [d[@"api_url"] isKindOfClass:[NSString class]] ? d[@"api_url"] : @"";
                NSString *buy = [d[@"buy_url"] isKindOfClass:[NSString class]] ? d[@"buy_url"] : @"";
                NSArray *keys = [d[@"keys"] isKindOfClass:[NSArray class]] ? d[@"keys"] : @[];
                NSString *payload = [NSString stringWithFormat:@"%@|%@|%lu", api, buy, (unsigned long)keys.count];
                NSString *expected = lg_hmacSHA256(payload);
                if (![sig isEqualToString:expected]) {
                    return nil; // Tampered dhieureg_key.json!
                }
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

static UIViewController *lg_topVC(void) {
    UIWindow *keyWindow = nil;
    for (UIScene *scene in UIApplication.sharedApplication.connectedScenes) {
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
        if (!keyWindow && UIApplication.sharedApplication.windows.count > 0) {
            keyWindow = UIApplication.sharedApplication.windows.firstObject;
        }
        #pragma clang diagnostic pop
    }
    UIViewController *vc = keyWindow.rootViewController;
    while (vc.presentedViewController && ![vc.presentedViewController isKindOfClass:[UIAlertController class]]) {
        vc = vc.presentedViewController;
    }
    return vc;
}

static void lg_showGate(NSString *errorHint);

static void lg_showActivatedToast(double hours) {
    UIViewController *top = lg_topVC();
    if (!top) return;
    NSString *dur = @"Vĩnh viễn";
    if (hours > 0) {
        if (hours >= 720) dur = [NSString stringWithFormat:@"%.0f tháng (%.0f giờ)", hours / 720.0, hours];
        else if (hours >= 168) dur = [NSString stringWithFormat:@"%.0f tuần (%.0f giờ)", hours / 168.0, hours];
        else if (hours >= 24) dur = [NSString stringWithFormat:@"%.0f ngày (%.0f giờ)", hours / 24.0, hours];
        else dur = [NSString stringWithFormat:@"%.0f giờ", hours];
    }
    UIAlertController *ok = [UIAlertController alertControllerWithTitle:@"Kích hoạt thành công"
                                                                message:[NSString stringWithFormat:@"Thời hạn: %@ (tính 24/24)", dur]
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
                        // Verify server HMAC signature if provided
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
}

static void lg_dismissGateWin(void) {
    gGateShowing = NO;
    if (gGateWin) {
        gGateWin.hidden = YES;
        gGateWin.rootViewController = nil;
        gGateWin = nil;
    }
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

        UIWindow *win = [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];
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

        NSString *title = [cfg[@"title"] isKindOfClass:[NSString class]] && [cfg[@"title"] length] ? cfg[@"title"] : @"Kích hoạt Key";
        NSString *baseMsg = [cfg[@"message"] isKindOfClass:[NSString class]] ? cfg[@"message"] : @"Nhập Key để tiếp tục sử dụng.";
        NSString *fullMsg = errorHint.length ? [NSString stringWithFormat:@"%@\n\n⚠️ %@", baseMsg, errorHint] : baseMsg;
        NSArray *allowedKeys = [cfg[@"keys"] isKindOfClass:[NSArray class]] ? cfg[@"keys"] : @[];
        NSString *apiURL = [cfg[@"api_url"] isKindOfClass:[NSString class]] ? [cfg[@"api_url"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";
        NSString *buyURL = [cfg[@"buy_url"] isKindOfClass:[NSString class]] ? [cfg[@"buy_url"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";

        UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                       message:fullMsg
                                                                preferredStyle:UIAlertControllerStyleAlert];

        [alert addTextFieldWithConfigurationHandler:^(UITextField * _Nonnull tf) {
            tf.placeholder = @"Nhập Key tại đây...";
            tf.autocapitalizationType = UITextAutocapitalizationTypeNone;
            tf.autocorrectionType = UITextAutocorrectionTypeNo;
        }];

        [alert addAction:[UIAlertAction actionWithTitle:@"Kích hoạt"
                                                  style:UIAlertActionStyleDefault
                                                handler:^(UIAlertAction * _Nonnull action) {
            NSString *entered = alert.textFields.firstObject.text ?: @"";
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
        }]];

        if (buyURL.length > 0) {
            NSURL *u = [NSURL URLWithString:buyURL];
            if (u) {
                [alert addAction:[UIAlertAction actionWithTitle:@"Mua Key (Telegram)"
                                                          style:UIAlertActionStyleDefault
                                                        handler:^(UIAlertAction * _Nonnull action) {
                    [[UIApplication sharedApplication] openURL:u options:@{} completionHandler:nil];
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        lg_showGate(nil);
                    });
                }]];
            }
        }

        dispatch_async(dispatch_get_main_queue(), ^{
            @try {
                [vc presentViewController:alert animated:YES completion:nil];
            } @catch (NSException *ex) {
                lg_dismissGateWin();
            }
        });
    } @catch (NSException *ex) {
        lg_dismissGateWin();
    }
}

static void lg_showGate(NSString *errorHint) {
    lg_showGateWithRetry(0, errorHint);
}

static void lg_checkNow(void) {
    if (lg_isDebuggerAttached() || lg_hasSuspiciousDylib()) {
        exit(0);
    }

    NSDictionary *cfg = lg_loadConfig();
    if (!cfg) {
        lg_showGate(@"Lỗi cấu hình bảo mật!");
        return;
    }
    NSArray *allowedKeys = [cfg[@"keys"] isKindOfClass:[NSArray class]] ? cfg[@"keys"] : @[];
    NSString *apiURL = [cfg[@"api_url"] isKindOfClass:[NSString class]] ? [cfg[@"api_url"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";

    NSUserDefaults *ud = [NSUserDefaults standardUserDefaults];
    NSString *saved = [ud stringForKey:lg_savedKeyDefaultsKey()];
    double exp = [ud doubleForKey:lg_savedExpDefaultsKey()];

    if (saved.length > 0) {
        // Anti-Filza plist edit check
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
                }
            });
        } else {
            lg_showGate(nil);
        }
    } else {
        if (lg_lookupKeyHours(saved ?: @"", allowedKeys) < 0.0) {
            lg_showGate(nil);
        }
    }
}

__attribute__((constructor))
static void lg_init(void) {
    lg_antiDebug();
    if (lg_hasSuspiciousDylib()) {
        exit(0);
    }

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

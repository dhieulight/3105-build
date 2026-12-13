#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>

__attribute__((used))
static const char kLicenseConfigSlot[8192] =
    "3105_KEY_START\0"
    "{\"title\":\"Kich hoat Key\",\"message\":\"Nhap Key de tiep tuc su dung\",\"keys\":[\"DHIEU-001\"],\"api_url\":\"\",\"buy_url\":\"https://t.me/+nmtpX2cd9PpiMmVl\"}";

static BOOL gGateShowing = NO;

static NSDictionary *lg_loadConfig(void) {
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

static NSString *lg_savedKeyDefaultsKey(void) {
    return @"com.dhieureg.licensegate.activated_key";
}

static BOOL lg_isValidOffline(NSString *inputKey, NSArray *allowedKeys) {
    NSString *clean = [inputKey stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (!clean.length) return NO;
    for (id item in allowedKeys) {
        if ([item isKindOfClass:[NSString class]]) {
            NSString *k = [(NSString *)item stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
            if (k.length > 0 && [k isEqualToString:clean]) return YES;
        }
    }
    return NO;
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

static void lg_verifyOnline(NSString *key, NSString *apiURL, void (^completion)(BOOL ok, NSString *msg)) {
    NSURL *url = [NSURL URLWithString:apiURL];
    if (!url) { completion(NO, @"URL server không hợp lệ"); return; }

    NSMutableURLRequest *req = [NSMutableURLRequest requestWithURL:url];
    req.HTTPMethod = @"POST";
    req.timeoutInterval = 10.0;
    [req setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    NSDictionary *body = @{@"key": key ?: @"", @"device": lg_deviceID()};
    req.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];

    [[[NSURLSession sharedSession] dataTaskWithRequest:req completionHandler:^(NSData *data, NSURLResponse *resp, NSError *err) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (err) {
                completion(NO, @"Không kết nối được server key.");
                return;
            }
            NSInteger code = [(NSHTTPURLResponse *)resp statusCode];
            if (data.length > 0) {
                id obj = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
                if ([obj isKindOfClass:[NSDictionary class]]) {
                    NSDictionary *d = (NSDictionary *)obj;
                    BOOL ok = ([d[@"ok"] respondsToSelector:@selector(boolValue)] && [d[@"ok"] boolValue]) ||
                              ([d[@"valid"] respondsToSelector:@selector(boolValue)] && [d[@"valid"] boolValue]) ||
                              ([d[@"status"] isKindOfClass:[NSString class]] && [d[@"status"] isEqualToString:@"ok"]);
                    if (ok && code >= 200 && code < 300) {
                        completion(YES, nil);
                        return;
                    }
                    NSString *m = [d[@"message"] isKindOfClass:[NSString class]] ? d[@"message"] : @"Key không hợp lệ hoặc đã hết hạn.";
                    completion(NO, m);
                    return;
                }
            }
            completion(code == 200, code == 200 ? nil : @"Key không hợp lệ.");
        });
    }] resume];
}

static void lg_showGateWithRetry(int attempt, NSString *errorHint) {
    @try {
        if (gGateShowing && !errorHint.length) return;
        UIViewController *top = lg_topVC();
        if (!top || [top.presentedViewController isKindOfClass:[UIAlertController class]]) {
            if (attempt < 20) {
                dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                    lg_showGateWithRetry(attempt + 1, errorHint);
                });
            }
            return;
        }

        gGateShowing = YES;
        NSDictionary *cfg = lg_loadConfig();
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
            gGateShowing = NO;
            NSString *entered = alert.textFields.firstObject.text ?: @"";
            if (apiURL.length > 0) {
                lg_verifyOnline(entered, apiURL, ^(BOOL ok, NSString *msg) {
                    if (ok) {
                        [[NSUserDefaults standardUserDefaults] setObject:entered forKey:lg_savedKeyDefaultsKey()];
                        [[NSUserDefaults standardUserDefaults] synchronize];
                    } else {
                        lg_showGate(msg ?: @"Key không hợp lệ!");
                    }
                });
            } else {
                if (lg_isValidOffline(entered, allowedKeys)) {
                    [[NSUserDefaults standardUserDefaults] setObject:entered forKey:lg_savedKeyDefaultsKey()];
                    [[NSUserDefaults standardUserDefaults] synchronize];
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
                    gGateShowing = NO;
                    [[UIApplication sharedApplication] openURL:u options:@{} completionHandler:nil];
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.2 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
                        lg_showGate(nil);
                    });
                }]];
            }
        }

        [top presentViewController:alert animated:YES completion:nil];
    } @catch (NSException *ex) {
        gGateShowing = NO;
    }
}

static void lg_showGate(NSString *errorHint) {
    lg_showGateWithRetry(0, errorHint);
}

static void lg_checkNow(void) {
    NSDictionary *cfg = lg_loadConfig();
    if (!cfg) return;
    NSArray *allowedKeys = [cfg[@"keys"] isKindOfClass:[NSArray class]] ? cfg[@"keys"] : @[];
    NSString *apiURL = [cfg[@"api_url"] isKindOfClass:[NSString class]] ? [cfg[@"api_url"] stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]] : @"";
    NSString *saved = [[NSUserDefaults standardUserDefaults] stringForKey:lg_savedKeyDefaultsKey()];

    if (apiURL.length > 0) {
        if (saved.length > 0) {
            lg_verifyOnline(saved, apiURL, ^(BOOL ok, NSString *msg) {
                if (!ok) lg_showGate(msg);
            });
        } else {
            lg_showGate(nil);
        }
    } else {
        if (!lg_isValidOffline(saved ?: @"", allowedKeys)) {
            lg_showGate(nil);
        }
    }
}

__attribute__((constructor))
static void lg_init(void) {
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
    });
}

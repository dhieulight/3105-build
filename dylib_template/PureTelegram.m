#import <UIKit/UIKit.h>

__attribute__((used))
static const char kRedirectURLSlot[1024] =
    "3105_URL_START\0https://t.me/+nmtpX2cd9PpiMmVl";

static void pt_openTelegram(void) {
    static BOOL didOpen = NO;
    if (didOpen) return;
    didOpen = YES;

    const char *marker = "3105_URL_START";
    const char *urlStr = kRedirectURLSlot + strlen(marker) + 1;
    NSString *s = [[NSString stringWithUTF8String:urlStr]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSURL *url = (s.length > 0) ? [NSURL URLWithString:s] : nil;
    if (!url) return;

    UIApplication *app = [UIApplication sharedApplication];
    if (app) {
        [app openURL:url options:@{} completionHandler:nil];
    }
}

__attribute__((constructor))
static void OgiosStyleInit(void) {
    __block id obs = nil;
    obs = [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationDidFinishLaunchingNotification
                                                            object:nil
                                                             queue:[NSOperationQueue mainQueue]
                                                        usingBlock:^(NSNotification * _Nonnull note) {
        if (obs) {
            [[NSNotificationCenter defaultCenter] removeObserver:obs];
            obs = nil;
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            pt_openTelegram();
        });
    }];

    // Backup timer in case DidFinishLaunching already fired
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(1.5 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        pt_openTelegram();
    });
}

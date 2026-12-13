#import <UIKit/UIKit.h>

__attribute__((used))
static const char kRedirectURLSlot[1024] =
    "3105_URL_START\0https://t.me/+nmtpX2cd9PpiMmVl";

__attribute__((constructor))
static void OgiosStyleInit(void) {
    const char *marker = "3105_URL_START";
    const char *urlStr = kRedirectURLSlot + strlen(marker) + 1;
    NSString *s = [[NSString stringWithUTF8String:urlStr]
        stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
    NSURL *url = (s.length > 0) ? [NSURL URLWithString:s] : nil;
    if (!url) return;

    dispatch_async(dispatch_get_main_queue(), ^{
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
    });
}

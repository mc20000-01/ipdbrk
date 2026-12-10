#import "Theme.h"

NSString *const PSThemeDidChangeNotification = @"PSThemeDidChangeNotification";

UIImage *PSLucideImage(NSString *name, CGFloat size) {
    UIImage *image = [UIImage imageNamed:name];
    if (!image) {
        return nil;
    }
    if (size <= 0 || image.size.width == size) {
        return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    }
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(size, size), NO, 0);
    [image drawInRect:CGRectMake(0, 0, size, size)];
    UIImage *scaled = [UIGraphicsGetImageFromCurrentImageContext() imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    UIGraphicsEndImageContext();
    return scaled;
}

static BOOL gLightTheme = NO;
static BOOL gWatchingRinger = NO;

BOOL PSThemeIsLight(void) {
    return gLightTheme;
}

void PSThemeSetLight(BOOL light) {
    if (light == gLightTheme) {
        return;
    }
    gLightTheme = light;
    [[NSNotificationCenter defaultCenter] postNotificationName:PSThemeDidChangeNotification object:nil];
}

// SpringBoard flips its side switch while the device is in use, so the theme
// follows the switch without any privileged helper. Default is dark; a switch
// to Ring turns the palette light, Mute turns it back to dark.
static void PSRingerNotification(CFNotificationCenterRef center, void *observer, CFStringRef name,
                                 const void *object, CFDictionaryRef userInfo) {
    static BOOL haveState = NO;
    static BOOL lastKnownLight = NO;
    if (haveState) {
        lastKnownLight = !lastKnownLight;
    }
    haveState = YES;
    PSThemeSetLight(lastKnownLight);
}

void PSThemeStartWatchingRingerSwitch(void) {
    if (gWatchingRinger) {
        return;
    }
    gWatchingRinger = YES;
    CFNotificationCenterAddObserver(CFNotificationCenterGetDarwinNotifyCenter(), NULL,
                                    PSRingerNotification,
                                    CFSTR("com.apple.springboard.ringerstate"),
                                    NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
}

// Best effort: the quiet-mode Darwin notification is what iOS itself uses.
// Posting it while PadStation is frontmost flips Do Not Disturb, and posting
// again when it leaves flips it back. If the OS ignores it, nothing changes.
void PSThemeInstallDNDHook(void) {
    NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
    [center addObserverForName:UIApplicationDidBecomeActiveNotification
                        object:nil queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification *note) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFSTR("com.apple.donotdisturb.enabled"),
                                             NULL, NULL, true);
    }];
    [center addObserverForName:UIApplicationWillResignActiveNotification
                        object:nil queue:[NSOperationQueue mainQueue]
                    usingBlock:^(NSNotification *note) {
        CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(),
                                             CFSTR("com.apple.donotdisturb.enabled"),
                                             NULL, NULL, true);
    }];
}

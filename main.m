#import <UIKit/UIKit.h>
#import <stdlib.h>
#import "Theme.h"
#import "ReadViewController.h"
#import "DrawViewController.h"
#import "MusicViewController.h"
#import "MoreViewController.h"
#import "MCMusicClient.h"
#import "PSBluetoothLink.h"
#import "PSEpub.h"

static UIImage *PSTabIcon(NSString *icon, NSString *glyph) {
    UIImage *lucide = PSLucideImage(icon, 28);
    if (lucide) {
        return lucide;
    }
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(28, 28), NO, 0);
    NSDictionary *attributes = @{
        NSFontAttributeName: [UIFont systemFontOfSize:22],
        NSForegroundColorAttributeName: [UIColor blackColor]
    };
    CGSize size = [glyph sizeWithAttributes:attributes];
    [glyph drawAtPoint:CGPointMake((28 - size.width) / 2, (28 - size.height) / 2) withAttributes:attributes];
    UIImage *image = [UIGraphicsGetImageFromCurrentImageContext() imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    UIGraphicsEndImageContext();
    return image;
}

@interface PSAppDelegate : UIResponder <UIApplicationDelegate>

@property (nonatomic, strong) UIWindow *window;
@property (nonatomic, strong) UITabBarController *tabs;

- (BOOL)handleIncomingURL:(NSURL *)url;

@end

@implementation PSAppDelegate

- (UINavigationController *)navigationWithController:(UIViewController *)controller
                                               title:(NSString *)title
                                                icon:(NSString *)icon
                                               glyph:(NSString *)glyph
                                                 tag:(NSInteger)tag {
    UINavigationController *nav = [[UINavigationController alloc] initWithRootViewController:controller];
    controller.title = title;
    nav.tabBarItem = [[UITabBarItem alloc] initWithTitle:title image:PSTabIcon(icon, glyph) tag:tag];
    nav.navigationBar.barStyle = UIBarStyleBlack;
    nav.navigationBar.translucent = NO;
    nav.navigationBar.barTintColor = PSColorBackground();
    nav.navigationBar.tintColor = PSColorTint();
    nav.navigationBar.titleTextAttributes = @{ NSForegroundColorAttributeName: PSColorText() };
    return nav;
}

- (void)themeChanged {
    // Colours are baked into the views when they are created, so a palette
    // switch rebuilds the tab stack and keeps the selected tab.
    NSInteger selected = self.tabs.selectedIndex;
    self.window.backgroundColor = PSColorBackground();
    UITabBarController *tabs = [[UITabBarController alloc] init];
    tabs.viewControllers = @[
        [self navigationWithController:[[ReadViewController alloc] init] title:@"Read" icon:@"LucideBookOpen" glyph:@"\u25A4" tag:0],
        [self navigationWithController:[[DrawViewController alloc] init] title:@"Draw" icon:@"LucidePenTool" glyph:@"\u270E" tag:1],
        [self navigationWithController:[[MusicViewController alloc] init] title:@"Music" icon:@"LucideAudioLines" glyph:@"\u266B" tag:2],
        [self navigationWithController:[[MoreViewController alloc] init] title:@"More" icon:@"LucideMenu" glyph:@"\u2630" tag:3]
    ];
    tabs.tabBar.barStyle = UIBarStyleBlack;
    tabs.tabBar.translucent = NO;
    tabs.tabBar.barTintColor = [UIColor colorWithRed:0.035 green:0.043 blue:0.055 alpha:1.0];
    tabs.tabBar.tintColor = PSColorTint();
    if ([tabs.tabBar respondsToSelector:@selector(setUnselectedItemTintColor:)]) {
        tabs.tabBar.unselectedItemTintColor = PSColorDim();
    }
    tabs.selectedIndex = selected;
    self.tabs = tabs;
    self.window.rootViewController = tabs;
}

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
    self.window.backgroundColor = PSColorBackground();
    self.window.tintColor = PSColorTint();

    UITabBarController *tabs = [[UITabBarController alloc] init];
    self.tabs = tabs;
    tabs.viewControllers = @[
        [self navigationWithController:[[ReadViewController alloc] init] title:@"Read" icon:@"LucideBookOpen" glyph:@"\u25A4" tag:0],
        [self navigationWithController:[[DrawViewController alloc] init] title:@"Draw" icon:@"LucidePenTool" glyph:@"\u270E" tag:1],
        [self navigationWithController:[[MusicViewController alloc] init] title:@"Music" icon:@"LucideAudioLines" glyph:@"\u266B" tag:2],
        [self navigationWithController:[[MoreViewController alloc] init] title:@"More" icon:@"LucideMenu" glyph:@"\u2630" tag:3]
    ];
    // Touch the Bluetooth link at launch so "Send Draw over Bluetooth"
    // reconnects without visiting a screen first (it observes app activation).
    (void)[PSBluetoothLink shared];

    tabs.tabBar.barStyle = UIBarStyleBlack;
    tabs.tabBar.translucent = NO;
    tabs.tabBar.barTintColor = [UIColor colorWithRed:0.035 green:0.043 blue:0.055 alpha:1.0];
    tabs.tabBar.tintColor = PSColorTint();
    if ([tabs.tabBar respondsToSelector:@selector(setUnselectedItemTintColor:)]) {
        tabs.tabBar.unselectedItemTintColor = PSColorDim();
    }

    const char *baseEnv = getenv("MCM_BASE");
    if (baseEnv) {
        [[MCMusicClient shared] setBaseURLString:[NSString stringWithUTF8String:baseEnv]];
    }
    if (getenv("MCM_CLEAR_TOKEN")) {
        [[MCMusicClient shared] clearSession];
    }
    const char *tokenEnv = getenv("MCM_TOKEN");
    if (tokenEnv) {
        [[MCMusicClient shared] setTokenForTesting:[NSString stringWithUTF8String:tokenEnv] account:@"env"];
    }

    const char *tabEnv = getenv("PADSTATION_TAB");
    if (tabEnv) {
        NSString *tab = [NSString stringWithUTF8String:tabEnv];
        if ([tab isEqualToString:@"draw"]) {
            tabs.selectedIndex = 1;
        } else if ([tab isEqualToString:@"music"]) {
            tabs.selectedIndex = 2;
        } else if ([tab isEqualToString:@"more"]) {
            tabs.selectedIndex = 3;
        } else {
            tabs.selectedIndex = 0;
        }
    }

    self.window.rootViewController = tabs;
    [self.window makeKeyAndVisible];

    PSThemeStartWatchingRingerSwitch();
    PSThemeInstallDNDHook();
    [[NSNotificationCenter defaultCenter] addObserver:self selector:@selector(themeChanged)
                                                 name:PSThemeDidChangeNotification object:nil];
    NSURL *launchURL = launchOptions[UIApplicationLaunchOptionsURLKey];
    if (launchURL) {
        [self handleIncomingURL:launchURL];
    }
    if (getenv("PADSTATION_SELFTEST")) {
        NSDictionary *result = PSRunEPUBSelfTest(NULL);
        NSLog(@"[padstation] EPUB self-test %@: %@", result ? @"passed" : @"failed", result ?: @"no result");
    }
    if (getenv("PADSTATION_LOG")) {
        NSLog(@"[padstation] launched %@ (%@) tab=%ld base=%@ loggedIn=%d",
              [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleShortVersionString"],
              [[NSBundle mainBundle] objectForInfoDictionaryKey:@"CFBundleVersion"],
              (long)tabs.selectedIndex,
              [[MCMusicClient shared] baseURLString],
              [[MCMusicClient shared] isLoggedIn]);
    }
    return YES;
}

- (BOOL)application:(UIApplication *)application
            openURL:(NSURL *)url
            options:(NSDictionary<UIApplicationOpenURLOptionsKey, id> *)options {
    return [self handleIncomingURL:url];
}

- (BOOL)application:(UIApplication *)application
            openURL:(NSURL *)url
  sourceApplication:(NSString *)sourceApplication
         annotation:(id)annotation {
    return [self handleIncomingURL:url];
}

- (BOOL)handleIncomingURL:(NSURL *)url {
    if (![url.scheme.lowercaseString isEqualToString:@"mcmusic"]) {
        return NO;
    }
    NSURLComponents *components = [NSURLComponents componentsWithURL:url resolvingAgainstBaseURL:NO];
    NSMutableDictionary<NSString *, NSString *> *query = [NSMutableDictionary dictionary];
    for (NSURLQueryItem *item in components.queryItems) {
        if (item.name.length) query[item.name] = item.value ?: @"";
    }
    NSString *token = query[@"token"];
    if (token.length) {
        self.tabs.selectedIndex = 2;
        __weak PSAppDelegate *weakSelf = self;
        [[MCMusicClient shared] acceptAuthToken:token account:query[@"username"] completion:^(NSError *error) {
            if (error) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    [weakSelf showMessage:@"Rotur sign-in" body:error.localizedDescription];
                });
            }
        }];
        return YES;
    }
    if (query[@"linked"].length) {
        self.tabs.selectedIndex = 3;
        [[MCMusicClient shared] refreshProfileWithCompletion:nil];
        [self showMessage:@"Rotur linked" body:@"Your Rotur identity is now linked to this mcmusic account."];
        return YES;
    }
    return NO;
}

- (void)showMessage:(NSString *)title body:(NSString *)body {
    UIViewController *root = self.tabs ?: self.window.rootViewController;
    if (!root || root.presentedViewController) return;
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:body
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [root presentViewController:alert animated:YES completion:nil];
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(argc, argv, nil, NSStringFromClass([PSAppDelegate class]));
    }
}

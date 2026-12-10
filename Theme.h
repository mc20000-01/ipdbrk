#import <UIKit/UIKit.h>

// Light/dark palette. Defaults to dark; PSThemeSetLight() flips it and posts
// PSThemeDidChangeNotification so the UI can rebuild.
BOOL PSThemeIsLight(void);
void PSThemeSetLight(BOOL light);
void PSThemeStartWatchingRingerSwitch(void);
void PSThemeInstallDNDHook(void);
extern NSString *const PSThemeDidChangeNotification;

static inline UIColor *PSColorTint(void) {
    return [UIColor colorWithRed:1.00 green:0.58 blue:0.20 alpha:1.0];
}

static inline UIColor *PSColorBackground(void) {
    if (PSThemeIsLight()) {
        return [UIColor colorWithWhite:0.97 alpha:1.0];
    }
    return [UIColor colorWithRed:0.055 green:0.067 blue:0.086 alpha:1.0];
}

static inline UIColor *PSColorCard(void) {
    if (PSThemeIsLight()) {
        return [UIColor whiteColor];
    }
    return [UIColor colorWithRed:0.10 green:0.12 blue:0.15 alpha:1.0];
}

static inline UIColor *PSColorText(void) {
    if (PSThemeIsLight()) {
        return [UIColor colorWithWhite:0.10 alpha:1.0];
    }
    return [UIColor colorWithWhite:0.96 alpha:1.0];
}

static inline UIColor *PSColorDim(void) {
    if (PSThemeIsLight()) {
        return [UIColor colorWithWhite:0.42 alpha:1.0];
    }
    return [UIColor colorWithWhite:0.64 alpha:1.0];
}

static inline UIColor *PSColorSeparator(void) {
    if (PSThemeIsLight()) {
        return [UIColor colorWithWhite:0.0 alpha:0.10];
    }
    return [UIColor colorWithWhite:1.0 alpha:0.08];
}

// Lucide icons ship as template PNGs in Resources/. Returns a tintable image
// scaled to `size` points, or nil when the asset is missing.
UIImage *PSLucideImage(NSString *name, CGFloat size);

static inline NSString *MCTimeString(NSTimeInterval time) {
    if (!isfinite(time) || time < 0) {
        time = 0;
    }
    NSInteger seconds = (NSInteger)llround(time);
    return [NSString stringWithFormat:@"%ld:%02ld", (long)(seconds / 60), (long)(seconds % 60)];
}

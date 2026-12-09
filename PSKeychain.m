#import "PSKeychain.h"
#import <Security/Security.h>

static NSString *MCFallbackKey(NSString *key) {
    // Legacy prefix kept so tokens saved before the class rename still load.
    return [@"MCKeychainFallback." stringByAppendingString:key];
}

@implementation PSKeychain

+ (NSMutableDictionary *)queryForKey:(NSString *)key {
    return [@{
        (__bridge id)kSecClass: (__bridge id)kSecClassGenericPassword,
        (__bridge id)kSecAttrService: @"com.padstation.mcmusic",
        (__bridge id)kSecAttrAccount: key
    } mutableCopy];
}

+ (BOOL)setString:(NSString *)value forKey:(NSString *)key {
    if (value.length == 0) {
        [self removeKey:key];
        return YES;
    }
    NSData *data = [value dataUsingEncoding:NSUTF8StringEncoding];
    NSMutableDictionary *query = [self queryForKey:key];
    NSDictionary *update = @{ (__bridge id)kSecValueData: data };
    OSStatus status = SecItemUpdate((__bridge CFDictionaryRef)query,
                                    (__bridge CFDictionaryRef)update);
    if (status == errSecItemNotFound) {
        [query setObject:data forKey:(__bridge id)kSecValueData];
        [query setObject:(__bridge id)kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
                  forKey:(__bridge id)kSecAttrAccessible];
        status = SecItemAdd((__bridge CFDictionaryRef)query, NULL);
    }
    BOOL keychainOK = (status == errSecSuccess);
    if (!keychainOK) {
        NSLog(@"[keychain] store failed for %@: %d (falling back to defaults)", key, (int)status);
    }
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    if (keychainOK) {
        [defaults removeObjectForKey:MCFallbackKey(key)];
    } else {
        [defaults setObject:value forKey:MCFallbackKey(key)];
    }
    [defaults synchronize];
    return keychainOK;
}

+ (NSString *)stringForKey:(NSString *)key {
    NSMutableDictionary *query = [self queryForKey:key];
    // The values must be kCFBooleanTrue / kSecMatchLimitOne; storing the key
    // constants themselves makes SecItemCopyMatching return errSecParam (-50)
    // and every saved session looked logged out after an update.
    [query setObject:(__bridge id)kCFBooleanTrue forKey:(__bridge id)kSecReturnData];
    [query setObject:(__bridge id)kSecMatchLimitOne forKey:(__bridge id)kSecMatchLimit];
    CFTypeRef result = NULL;
    OSStatus status = SecItemCopyMatching((__bridge CFDictionaryRef)query, &result);
    if (status != errSecSuccess && status != errSecItemNotFound) {
        NSLog(@"[keychain] load failed for %@: %d", key, (int)status);
    }
    if (status == errSecSuccess && result) {
        NSData *data = (__bridge_transfer NSData *)result;
        NSString *value = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
        if (value.length) {
            return value;
        }
    }
    return [[NSUserDefaults standardUserDefaults] stringForKey:MCFallbackKey(key)];
}

+ (void)removeKey:(NSString *)key {
    NSMutableDictionary *query = [self queryForKey:key];
    SecItemDelete((__bridge CFDictionaryRef)query);
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults removeObjectForKey:MCFallbackKey(key)];
    [defaults synchronize];
}

@end

#import <Foundation/Foundation.h>

@interface PSKeychain : NSObject

+ (BOOL)setString:(NSString *)value forKey:(NSString *)key;
+ (NSString *)stringForKey:(NSString *)key;
+ (void)removeKey:(NSString *)key;

@end

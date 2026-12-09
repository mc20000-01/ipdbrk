#import <Foundation/Foundation.h>

/**
 * Converts a downloaded local book into the same dictionary shape the reader
 * expects: { title, format, sections: [{ title, text }] }.
 *
 * EPUB is unpacked and parsed entirely on-device. Text/HTML/Markdown files are
 * decoded and converted locally too; no /api/book conversion is required.
 */
@interface PSBookParser : NSObject

+ (NSDictionary *)parseData:(NSData *)data
                       name:(NSString *)name
                      error:(NSError **)error;

@end

/**
 * Opens the bundled PadStationSelfTest.epub through PSBookParser and checks
 * the title, NCX chapter titles, XHTML text and the known sentinel paragraph.
 * Returns a result dictionary for display, or nil with an error.
 */
FOUNDATION_EXPORT NSDictionary *PSRunEPUBSelfTest(NSError **error);

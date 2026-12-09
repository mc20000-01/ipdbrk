#import "PSBookSearchViewController.h"
#import "PSBook.h"
#import "Theme.h"

// Search a free provider (Project Gutenberg today) and download the EPUB
// straight into the laptop's books/ folder. No browser and no manual copy.
@interface PSBookSearchViewController () <UISearchBarDelegate>

@property (nonatomic, copy) NSArray<NSDictionary *> *results;
@property (nonatomic, strong) UISearchBar *searchBar;
@property (nonatomic, strong) NSURLSessionDataTask *task;
@property (nonatomic, strong) NSMutableSet<NSString *> *downloading;
@property (nonatomic, strong) UILabel *hintLabel;
@property (nonatomic, copy) NSString *provider;
@property (nonatomic, strong) NSCache<NSString *, UIImage *> *covers;

@end

@implementation PSBookSearchViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStylePlain];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Find Books";
    self.provider = @"gutenberg";
    self.results = @[];
    self.downloading = [NSMutableSet set];
    self.covers = [[NSCache alloc] init];
    self.covers.countLimit = 60;
    self.tableView.backgroundColor = PSColorBackground();
    self.tableView.separatorColor = PSColorSeparator();
    self.tableView.rowHeight = 66.0;
    self.tableView.indicatorStyle = UIScrollViewIndicatorStyleWhite;
    self.tableView.tableFooterView = [[UIView alloc] init];

    self.searchBar = [[UISearchBar alloc] initWithFrame:CGRectMake(0, 0, 0, 52)];
    self.searchBar.delegate = self;
    self.searchBar.placeholder = @"Title or author";
    self.searchBar.barStyle = UIBarStyleBlack;
    self.searchBar.barTintColor = PSColorBackground();
    self.searchBar.tintColor = PSColorTint();
    self.searchBar.autocapitalizationType = UITextAutocapitalizationTypeNone;
    self.searchBar.autocorrectionType = UITextAutocorrectionTypeNo;
    self.searchBar.returnKeyType = UIReturnKeySearch;
    self.tableView.tableHeaderView = self.searchBar;

    self.hintLabel = [[UILabel alloc] init];
    self.hintLabel.text = @"Search Project Gutenberg and tap a result to download the EPUB into your library.\n\nNo website is opened.";
    self.hintLabel.textColor = PSColorDim();
    self.hintLabel.font = [UIFont systemFontOfSize:14];
    self.hintLabel.textAlignment = NSTextAlignmentCenter;
    self.hintLabel.numberOfLines = 0;
    self.tableView.backgroundView = self.hintLabel;

    UILongPressGestureRecognizer *press =
        [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPressed:)];
    [self.tableView addGestureRecognizer:press];
}

- (void)dealloc {
    [self.task cancel];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    UINavigationBar *bar = self.navigationController.navigationBar;
    bar.barStyle = UIBarStyleBlack;
    bar.translucent = NO;
    bar.barTintColor = PSColorBackground();
    bar.tintColor = PSColorTint();
    bar.titleTextAttributes = @{ NSForegroundColorAttributeName: PSColorText() };
}

- (void)setHint:(NSString *)message {
    self.hintLabel.text = message;
    self.tableView.backgroundView = (self.results.count == 0) ? self.hintLabel : nil;
}

#pragma mark - Search

- (void)searchBarSearchButtonClicked:(UISearchBar *)searchBar {
    [searchBar resignFirstResponder];
    [self runSearch:searchBar.text];
}

- (void)runSearch:(NSString *)query {
    NSString *clean = [(query ?: @"") stringByTrimmingCharactersInSet:
                       [NSCharacterSet whitespaceAndNewlineCharacterSet]];
    if (clean.length < 2) {
        [self setHint:@"Type at least two characters to search."];
        return;
    }
    [self.task cancel];
    [self setHint:[NSString stringWithFormat:@"Searching for “%@”…", clean]];
    __weak PSBookSearchViewController *weakSelf = self;
    self.task = [[PSBookClient shared] searchProvider:self.provider query:clean
        completion:^(NSArray<NSDictionary *> *results, NSError *error) {
        PSBookSearchViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        if (error) {
            [strongSelf setHint:error.localizedDescription];
            return;
        }
        strongSelf.results = results ?: @[];
        [strongSelf.tableView reloadData];
        if (strongSelf.results.count == 0) {
            [strongSelf setHint:[NSString stringWithFormat:@"No Project Gutenberg results for “%@”.", clean]];
        } else {
            [strongSelf setHint:nil];
        }
    }];
}

#pragma mark - Table

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.results.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"SearchCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
        UIView *selected = [[UIView alloc] init];
        selected.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.06];
        cell.selectedBackgroundView = selected;
    }
    NSDictionary *result = self.results[indexPath.row];
    NSString *title = result[@"title"];
    NSString *author = result[@"author"];
    cell.backgroundColor = PSColorCard();
    cell.textLabel.text = title.length ? title : @"Untitled";
    cell.textLabel.textColor = PSColorText();
    cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    cell.textLabel.numberOfLines = 2;
    cell.imageView.contentMode = UIViewContentModeScaleAspectFit;
    cell.imageView.image = [self coverForResult:result];
    NSString *detail = author.length ? author : @"Unknown author";
    cell.detailTextLabel.text = [detail stringByAppendingString:@" · Project Gutenberg"];
    cell.detailTextLabel.textColor = PSColorDim();
    cell.detailTextLabel.font = [UIFont systemFontOfSize:12];
    NSString *key = [NSString stringWithFormat:@"%@", result[@"id"] ?: @""];
    if ([self.downloading containsObject:key]) {
        UIActivityIndicatorView *spinner =
            [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhite];
        [spinner startAnimating];
        cell.accessoryView = spinner;
    } else {
        cell.accessoryView = nil;
        cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    }
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    NSDictionary *result = self.results[indexPath.row];
    NSString *key = [NSString stringWithFormat:@"%@", result[@"id"] ?: @""];
    if ([self.downloading containsObject:key]) {
        return;
    }
    [self.downloading addObject:key];
    [tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
    __weak PSBookSearchViewController *weakSelf = self;
    [[PSBookClient shared] downloadProviderResult:result completion:^(PSBook *book, NSError *error) {
        PSBookSearchViewController *strongSelf = weakSelf;
        if (!strongSelf) return;
        [strongSelf.downloading removeObject:key];
        [strongSelf.tableView reloadRowsAtIndexPaths:@[indexPath] withRowAnimation:UITableViewRowAnimationNone];
        if (error) {
            [strongSelf showAlertWithTitle:@"Download failed" message:error.localizedDescription];
            return;
        }
        [strongSelf showAlertWithTitle:@"Added to library"
                               message:[NSString stringWithFormat:@"%@ is in your books folder now. Open it from Local Books.",
                                        book.displayTitle ?: @"The book"]];
    }];
}

- (UIImage *)thumbnailForImage:(UIImage *)image {
    CGSize target = CGSizeMake(44, 60);
    if (image.size.width <= 0 || image.size.height <= 0) {
        return nil;
    }
    UIGraphicsBeginImageContextWithOptions(target, NO, 1.0);
    CGFloat scale = MIN(target.width / image.size.width, target.height / image.size.height);
    CGSize size = CGSizeMake(floor(image.size.width * scale), floor(image.size.height * scale));
    [image drawInRect:CGRectMake((target.width - size.width) / 2,
                                 (target.height - size.height) / 2,
                                 size.width, size.height)];
    UIImage *thumb = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return thumb;
}

// Gutenberg's OPDS thumbnails are inline data: URIs, so results can show a
// cover before anything is downloaded.
- (UIImage *)coverForResult:(NSDictionary *)result {
    NSString *key = [NSString stringWithFormat:@"%@", result[@"id"] ?: @""];
    UIImage *cached = [self.covers objectForKey:key];
    if (cached) {
        return cached;
    }
    NSString *thumb = result[@"thumb"];
    if (![thumb isKindOfClass:[NSString class]] || ![thumb hasPrefix:@"data:image/"]) {
        return nil;
    }
    NSRange comma = [thumb rangeOfString:@","];
    if (comma.location == NSNotFound) {
        return nil;
    }
    NSString *base64 = [thumb substringFromIndex:comma.location + 1];
    NSData *data = [[NSData alloc] initWithBase64EncodedString:base64
                                                       options:NSDataBase64DecodingIgnoreUnknownCharacters];
    UIImage *image = data.length ? [UIImage imageWithData:data] : nil;
    UIImage *thumbnail = image ? [self thumbnailForImage:image] : nil;
    if (thumbnail) {
        [self.covers setObject:thumbnail forKey:key];
    }
    return thumbnail;
}

- (void)longPressed:(UILongPressGestureRecognizer *)press {
    if (press.state != UIGestureRecognizerStateBegan) {
        return;
    }
    CGPoint point = [press locationInView:self.tableView];
    NSIndexPath *path = [self.tableView indexPathForRowAtPoint:point];
    if (!path) {
        return;
    }
    NSDictionary *result = self.results[path.row];
    NSString *identifier = [NSString stringWithFormat:@"Gutenberg #%@", result[@"id"] ?: @"?"];
    [self showAlertWithTitle:result[@"title"] ?: @"Result"
                     message:[NSString stringWithFormat:@"%@\n\n%@", result[@"author"] ?: @"", identifier]];
}

- (void)showAlertWithTitle:(NSString *)title message:(NSString *)message {
    if (self.presentedViewController) {
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title
                                                                   message:message
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

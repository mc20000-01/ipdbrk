#import "ReadViewController.h"
#import "Theme.h"
#import "PSBookLibraryViewController.h"
#import <SafariServices/SafariServices.h>

@interface ReadViewController () <SFSafariViewControllerDelegate>

@property (nonatomic, strong) NSArray *sections;

@end

static UIImage *PSSymbolImage(NSString *letter) {
    UIGraphicsBeginImageContextWithOptions(CGSizeMake(36, 36), NO, 0);
    UIBezierPath *path = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(0, 0, 36, 36) cornerRadius:9];
    [[PSColorTint() colorWithAlphaComponent:0.18] setFill];
    [path fill];
    NSDictionary *attributes = @{
        NSFontAttributeName: [UIFont boldSystemFontOfSize:16],
        NSForegroundColorAttributeName: PSColorTint()
    };
    CGSize size = [letter sizeWithAttributes:attributes];
    [letter drawAtPoint:CGPointMake((36 - size.width) / 2, (36 - size.height) / 2) withAttributes:attributes];
    UIImage *image = UIGraphicsGetImageFromCurrentImageContext();
    UIGraphicsEndImageContext();
    return image;
}

@implementation ReadViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStyleGrouped];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Read";
    self.tableView.backgroundColor = PSColorBackground();
    self.tableView.separatorColor = PSColorSeparator();
    self.tableView.rowHeight = 64.0;
    self.tableView.indicatorStyle = UIScrollViewIndicatorStyleWhite;

    NSString *local = [[NSBundle mainBundle] objectForInfoDictionaryKey:@"PadStationURL"];
    if (local.length == 0) {
        local = @"http://192.168.1.155:8765/";
    }

    self.sections = @[
        @{
            @"title": @"Reading",
            @"footer": @"Kindle and Libby need an account. Tap the (i) to open in full Safari if a service misbehaves on iOS 10.",
            @"items": @[
                @{ @"title": @"Kindle Cloud Reader", @"subtitle": @"Amazon Kindle web reader", @"url": @"https://read.amazon.com/", @"letter": @"K" },
                @{ @"title": @"Libby", @"subtitle": @"Library ebooks and audiobooks", @"url": @"https://libbyapp.com/", @"letter": @"L" },
                @{ @"title": @"Project Gutenberg", @"subtitle": @"Free public-domain ebooks", @"url": @"https://www.gutenberg.org/", @"letter": @"G" },
                @{ @"title": @"Open Library", @"subtitle": @"Borrow from the Internet Archive", @"url": @"https://openlibrary.org/", @"letter": @"O" },
                @{ @"title": @"Standard Ebooks", @"subtitle": @"Curated public-domain ebooks", @"url": @"https://standardebooks.org/", @"letter": @"S" }
            ]
        },
        @{
            @"title": @"Local library",
            @"footer": @"Books live on the laptop's books folder. The native reader supports EPUB, TXT, MD and HTML without a WebView.",
            @"items": @[
                @{ @"title": @"Local Books", @"subtitle": @"Native EPUB/TXT/MD/HTML reader", @"letter": @"B", @"native": @YES }
            ]
        },
        @{
            @"title": @"PadStation",
            @"footer": @"The local PadStation server on the laptop powers drawing and local books.",
            @"items": @[
                @{ @"title": @"PadStation web UI", @"subtitle": @"Draw, books and status in Safari", @"url": local, @"letter": @"P" }
            ]
        }
    ];
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    UINavigationBar *bar = self.navigationController.navigationBar;
    bar.barStyle = UIBarStyleBlack;
    bar.translucent = NO;
    bar.barTintColor = PSColorBackground();
    bar.tintColor = PSColorTint();
    bar.titleTextAttributes = @{ NSForegroundColorAttributeName: PSColorText() };
    if ([self.tabBarController.tabBar respondsToSelector:@selector(setUnselectedItemTintColor:)]) {
        self.tabBarController.tabBar.unselectedItemTintColor = PSColorDim();
    }
}

- (NSDictionary *)itemAtIndexPath:(NSIndexPath *)indexPath {
    return self.sections[indexPath.section][@"items"][indexPath.row];
}

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView {
    return self.sections.count;
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return [self.sections[section][@"items"] count];
}

- (NSString *)tableView:(UITableView *)tableView titleForHeaderInSection:(NSInteger)section {
    return self.sections[section][@"title"];
}

- (NSString *)tableView:(UITableView *)tableView titleForFooterInSection:(NSInteger)section {
    return self.sections[section][@"footer"];
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"ReadCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
    }
    NSDictionary *item = [self itemAtIndexPath:indexPath];
    cell.textLabel.text = item[@"title"];
    cell.textLabel.textColor = PSColorText();
    cell.textLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightMedium];
    cell.detailTextLabel.text = item[@"subtitle"];
    cell.detailTextLabel.textColor = PSColorDim();
    cell.detailTextLabel.font = [UIFont systemFontOfSize:12];
    cell.imageView.image = PSSymbolImage(item[@"letter"]);
    cell.backgroundColor = PSColorCard();
    cell.accessoryType = UITableViewCellAccessoryDetailButton;
    cell.tintColor = PSColorTint();
    UIView *selected = [[UIView alloc] init];
    selected.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.06];
    cell.selectedBackgroundView = selected;
    return cell;
}

- (void)tableView:(UITableView *)tableView willDisplayHeaderView:(UIView *)view forSection:(NSInteger)section {
    if ([view isKindOfClass:[UITableViewHeaderFooterView class]]) {
        UITableViewHeaderFooterView *header = (UITableViewHeaderFooterView *)view;
        header.textLabel.textColor = PSColorDim();
        header.textLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    }
}

- (void)tableView:(UITableView *)tableView willDisplayFooterView:(UIView *)view forSection:(NSInteger)section {
    if ([view isKindOfClass:[UITableViewHeaderFooterView class]]) {
        UITableViewHeaderFooterView *footer = (UITableViewHeaderFooterView *)view;
        footer.textLabel.textColor = PSColorDim();
        footer.textLabel.font = [UIFont systemFontOfSize:11];
    }
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self openItem:[self itemAtIndexPath:indexPath] external:NO];
}

- (void)tableView:(UITableView *)tableView accessoryButtonTappedForRowWithIndexPath:(NSIndexPath *)indexPath {
    [self openItem:[self itemAtIndexPath:indexPath] external:YES];
}

- (void)openItem:(NSDictionary *)item external:(BOOL)external {
    if ([item[@"native"] boolValue]) {
        PSBookLibraryViewController *library = [[PSBookLibraryViewController alloc] init];
        [self.navigationController pushViewController:library animated:YES];
        return;
    }
    NSURL *url = [NSURL URLWithString:item[@"url"]];
    if (!url) {
        return;
    }
    if (external) {
        [[UIApplication sharedApplication] openURL:url options:@{} completionHandler:nil];
        return;
    }
    SFSafariViewController *safari = [[SFSafariViewController alloc] initWithURL:url];
    safari.delegate = self;
    if ([safari respondsToSelector:@selector(setPreferredControlTintColor:)]) {
        safari.preferredControlTintColor = PSColorTint();
    }
    [self presentViewController:safari animated:YES completion:nil];
}

@end

#import "PSBookLibraryViewController.h"
#import "PSBookReaderViewController.h"
#import "PSBookSearchViewController.h"
#import "PSBook.h"
#import "PadPointer.h"
#import "Theme.h"
#import <SafariServices/SafariServices.h>

@interface PSBookLibraryViewController ()

@property (nonatomic, copy) NSArray<PSBook *> *books;
@property (nonatomic, strong) NSURLSessionDataTask *task;
@property (nonatomic, strong) UIView *statusView;
@property (nonatomic, strong) UILabel *statusLabel;
@property (nonatomic, strong) UIActivityIndicatorView *spinner;
@property (nonatomic) BOOL loading;
@property (nonatomic) BOOL offline;
@property (nonatomic, strong) NSCache<NSString *, UIImage *> *covers;

@end

@implementation PSBookLibraryViewController

- (instancetype)init {
    return [super initWithStyle:UITableViewStylePlain];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Local Books";
    self.tableView.backgroundColor = PSColorBackground();
    self.tableView.separatorColor = PSColorSeparator();
    self.tableView.rowHeight = 80.0;
    self.tableView.indicatorStyle = UIScrollViewIndicatorStyleWhite;
    self.tableView.tableFooterView = [[UIView alloc] init];
    self.covers = [[NSCache alloc] init];
    self.covers.countLimit = 120;

    UIRefreshControl *refresh = [[UIRefreshControl alloc] init];
    refresh.tintColor = PSColorDim();
    [refresh addTarget:self action:@selector(loadBooks) forControlEvents:UIControlEventValueChanged];
    self.refreshControl = refresh;

    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"Find"
                                                                             style:UIBarButtonItemStylePlain
                                                                            target:self
                                                                            action:@selector(openSearch)];

    UILongPressGestureRecognizer *press =
        [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(longPressed:)];
    [self.tableView addGestureRecognizer:press];

    UIView *status = [[UIView alloc] init];
    self.statusView = status;

    self.statusLabel = [[UILabel alloc] init];
    self.statusLabel.translatesAutoresizingMaskIntoConstraints = NO;
    self.statusLabel.textColor = PSColorDim();
    self.statusLabel.font = [UIFont systemFontOfSize:14];
    self.statusLabel.textAlignment = NSTextAlignmentCenter;
    self.statusLabel.numberOfLines = 0;
    [status addSubview:self.statusLabel];

    self.spinner = [[UIActivityIndicatorView alloc] initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleWhite];
    self.spinner.translatesAutoresizingMaskIntoConstraints = NO;
    self.spinner.hidesWhenStopped = YES;
    [status addSubview:self.spinner];

    [NSLayoutConstraint activateConstraints:@[
        [self.spinner.centerXAnchor constraintEqualToAnchor:status.centerXAnchor],
        [self.spinner.centerYAnchor constraintEqualToAnchor:status.centerYAnchor constant:-24],
        [self.statusLabel.topAnchor constraintEqualToAnchor:self.spinner.bottomAnchor constant:12],
        [self.statusLabel.centerXAnchor constraintEqualToAnchor:status.centerXAnchor],
        [self.statusLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:status.leadingAnchor constant:24],
        [self.statusLabel.trailingAnchor constraintLessThanOrEqualToAnchor:status.trailingAnchor constant:-24],
        [self.statusLabel.widthAnchor constraintLessThanOrEqualToConstant:440]
    ]];
    self.tableView.backgroundView = status;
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
    // Reloading here is the sync: catalogue edits made on the laptop (or in the
    // Find screen) show up as soon as the list is visible again.
    [self loadBooks];
}

- (void)openSearch {
    PSBookSearchViewController *search = [[PSBookSearchViewController alloc] init];
    [self.navigationController pushViewController:search animated:YES];
}

- (void)setStatus:(NSString *)message loading:(BOOL)loading {
    self.loading = loading;
    self.statusLabel.text = message;
    self.statusView.hidden = (message.length == 0);
    if (loading) {
        [self.spinner startAnimating];
    } else {
        [self.spinner stopAnimating];
    }
}

- (void)loadBooks {
    [self.task cancel];
    self.navigationItem.rightBarButtonItem.enabled = NO;
    if (self.books.count == 0) {
        [self setStatus:@"Loading local books…" loading:YES];
    }
    __weak PSBookLibraryViewController *weakSelf = self;
    self.task = [[PSBookClient shared] fetchLibraryWithCompletion:^(NSArray<PSBook *> *books, BOOL offline, NSError *error) {
        PSBookLibraryViewController *strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        strongSelf.navigationItem.rightBarButtonItem.enabled = YES;
        [strongSelf.refreshControl endRefreshing];
        if (error) {
            if (strongSelf.books.count == 0) {
                [strongSelf setStatus:error.localizedDescription loading:NO];
            } else {
                strongSelf.statusView.hidden = YES;
            }
            return;
        }
        strongSelf.offline = offline;
        strongSelf.books = books ?: @[];
        [strongSelf.tableView reloadData];
        if (offline) {
            strongSelf.navigationItem.prompt = strongSelf.books.count ? @"Offline · downloaded books" : nil;
            if (strongSelf.books.count == 0) {
                [strongSelf setStatus:@"Offline · no downloaded books.\n\nReconnect to the laptop and open a book once to save it."
                            loading:NO];
            } else {
                [strongSelf setStatus:nil loading:NO];
            }
        } else {
            strongSelf.navigationItem.prompt = nil;
            if (strongSelf.books.count == 0) {
                [strongSelf setStatus:@"No books yet.\n\nAdd EPUB, TXT, MD or HTML files to the laptop's books folder, then pull to refresh."
                            loading:NO];
            } else {
                [strongSelf setStatus:nil loading:NO];
            }
        }
    }];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.books.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"BookCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
        UIView *selected = [[UIView alloc] init];
        selected.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.06];
        cell.selectedBackgroundView = selected;
    }
    PSBook *book = self.books[indexPath.row];
    cell.backgroundColor = PSColorCard();
    cell.textLabel.text = book.displayTitle;
    cell.textLabel.textColor = PSColorText();
    cell.textLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    NSString *size = [NSByteCountFormatter stringFromByteCount:book.size countStyle:NSByteCountFormatterCountStyleFile];
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    [parts addObject:(book.author.length ? book.author : @"Unknown author")];
    [parts addObject:(book.provider.length ? book.provider : @"Local")];
    [parts addObject:book.format];
    [parts addObject:size];
    if (book.cached) {
        [parts addObject:@"Saved"];
    } else if (self.offline) {
        [parts addObject:@"Not saved"];
    }
    cell.detailTextLabel.text = [parts componentsJoinedByString:@" · "];
    cell.detailTextLabel.textColor = PSColorDim();
    cell.detailTextLabel.font = [UIFont systemFontOfSize:12];
    cell.accessoryType = UITableViewCellAccessoryDisclosureIndicator;
    cell.imageView.contentMode = UIViewContentModeScaleAspectFit;
    cell.imageView.image = [self.covers objectForKey:book.name];
    if (!cell.imageView.image && !self.offline) {
        [self loadCoverForBook:book];
    }
    return cell;
}

- (NSIndexPath *)indexPathForBookNamed:(NSString *)name {
    NSUInteger row = [self.books indexOfObjectPassingTest:^BOOL(PSBook *book, NSUInteger idx, BOOL *stop) {
        return [book.name isEqualToString:name];
    }];
    return (row == NSNotFound) ? nil : [NSIndexPath indexPathForRow:(NSInteger)row inSection:0];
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

- (void)loadCoverForBook:(PSBook *)book {
    NSString *base = [PadPointer shared].serverURLString;
    if (base.length == 0 || book.name.length == 0) {
        return;
    }
    NSString *urlString = [NSString stringWithFormat:@"%@/api/cover?name=%@",
                           base, [self urlEncodedName:book.name]];
    NSURL *url = [NSURL URLWithString:urlString];
    if (!url) {
        return;
    }
    __weak PSBookLibraryViewController *weakSelf = self;
    [[[NSURLSession sharedSession] dataTaskWithURL:url completionHandler:^(NSData *data,
                                                                           NSURLResponse *response,
                                                                           NSError *error) {
        if (error || data.length == 0) {
            return;
        }
        UIImage *image = [UIImage imageWithData:data];
        if (!image) {
            return;
        }
        UIImage *thumb = [weakSelf thumbnailForImage:image];
        if (!thumb) {
            return;
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            PSBookLibraryViewController *strongSelf = weakSelf;
            if (!strongSelf) {
                return;
            }
            [strongSelf.covers setObject:thumb forKey:book.name];
            NSIndexPath *path = [strongSelf indexPathForBookNamed:book.name];
            if (path) {
                [strongSelf.tableView reloadRowsAtIndexPaths:@[path]
                                            withRowAnimation:UITableViewRowAnimationNone];
            }
        });
    }] resume];
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    [self openBook:self.books[indexPath.row]];
}

- (void)openBook:(PSBook *)book {
    if (self.offline) {
        if ([book.format isEqualToString:@"PDF"]) {
            [self showAlertWithTitle:@"Not available offline"
                             message:@"PDFs open in a browser and are not saved for offline reading."];
            return;
        }
        if (!book.cached) {
            [self showAlertWithTitle:@"Not saved for offline"
                             message:@"Reconnect to the PadStation server and open this book once to save it."];
            return;
        }
    }
    if ([book.format isEqualToString:@"PDF"]) {
        [self openPDF:book];
        return;
    }
    NSSet *readable = [NSSet setWithArray:@[@"EPUB", @"TXT", @"TEXT", @"MD", @"HTML", @"HTM", @"XHTML"]];
    if (![readable containsObject:book.format]) {
        [self showAlertWithTitle:@"Unsupported book"
                         message:[NSString stringWithFormat:@"%@ is not a format the native reader understands.", book.format]];
        return;
    }
    PSBookReaderViewController *reader = [[PSBookReaderViewController alloc] initWithBook:book];
    [self.navigationController pushViewController:reader animated:YES];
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
    PSBook *book = self.books[path.row];
    UITableViewCell *cell = [self.tableView cellForRowAtIndexPath:path];
    if (self.offline) {
        [self showAlertWithTitle:@"Offline"
                         message:@"Reconnect to the laptop to edit a book's title, author or provider."];
        return;
    }
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:book.displayTitle
                                                                  message:nil
                                                           preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Edit title, author, provider"
                                             style:UIAlertActionStyleDefault
                                           handler:^(UIAlertAction *action) {
        [self editBook:book];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Open" style:UIAlertActionStyleDefault
                                           handler:^(UIAlertAction *action) {
        [self openBook:book];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = cell ?: self.view;
    sheet.popoverPresentationController.sourceRect = cell ? cell.bounds : CGRectMake(0, 0, 1, 1);
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)editBook:(PSBook *)book {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"Book details"
                                                                  message:@"Stored in the laptop catalogue, so the change shows up everywhere."
                                                           preferredStyle:UIAlertControllerStyleAlert];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"Title";
        field.text = book.displayTitle;
        field.autocapitalizationType = UITextAutocapitalizationTypeWords;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"Author";
        field.text = book.author;
        field.autocapitalizationType = UITextAutocapitalizationTypeWords;
    }];
    [alert addTextFieldWithConfigurationHandler:^(UITextField *field) {
        field.placeholder = @"Provider";
        field.text = book.provider;
        field.autocapitalizationType = UITextAutocapitalizationTypeWords;
    }];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak PSBookLibraryViewController *weakSelf = self;
    [alert addAction:[UIAlertAction actionWithTitle:@"Save" style:UIAlertActionStyleDefault
                                           handler:^(UIAlertAction *action) {
        NSString *title = alert.textFields[0].text ?: @"";
        NSString *author = alert.textFields[1].text ?: @"";
        NSString *provider = alert.textFields[2].text ?: @"";
        [[PSBookClient shared] updateBookNamed:book.name title:title author:author provider:provider
            completion:^(PSBook *updated, NSError *error) {
            PSBookLibraryViewController *strongSelf = weakSelf;
            if (!strongSelf) return;
            if (error) {
                [strongSelf showAlertWithTitle:@"Could not save" message:error.localizedDescription];
                return;
            }
            [strongSelf loadBooks];
        }];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (NSString *)urlEncodedName:(NSString *)name {
    NSMutableCharacterSet *allowed = [[NSCharacterSet URLPathAllowedCharacterSet] mutableCopy];
    [allowed removeCharactersInString:@"/?#"];
    return [name stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: @"";
}

- (void)openPDF:(PSBook *)book {
    NSString *base = [PadPointer shared].serverURLString;
    if (base.length == 0) {
        [self showAlertWithTitle:@"PadStation server" message:@"Set the PadStation server in More first."];
        return;
    }
    NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"%@/books/%@",
                                      base, [self urlEncodedName:book.name]]];
    if (!url) {
        [self showAlertWithTitle:@"PDF" message:@"Could not build the PDF URL."];
        return;
    }
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"PDF"
                                                                   message:@"PDFs open in a browser view; the native reader handles text and EPUB."
                                                            preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"Open" style:UIAlertActionStyleDefault handler:^(UIAlertAction *action) {
        SFSafariViewController *safari = [[SFSafariViewController alloc] initWithURL:url];
        [self presentViewController:safari animated:YES completion:nil];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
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

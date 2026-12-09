#import "PSBookReaderViewController.h"
#import "PSBook.h"
#import "Theme.h"

static NSString *const PSBookFontSizeKey = @"PSBookFontSize";
static NSString *const PSBookChapterKeyPrefix = @"PSBookChapter.";

@interface PSChapterListViewController : UITableViewController

@property (nonatomic, copy) NSArray<PSBookSection *> *sections;
@property (nonatomic) NSInteger currentIndex;
@property (nonatomic, copy) void (^onSelect)(NSInteger index);

@end

@implementation PSChapterListViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Chapters";
    self.tableView.backgroundColor = PSColorBackground();
    self.tableView.separatorColor = PSColorSeparator();
    self.tableView.rowHeight = 52.0;
    self.tableView.indicatorStyle = UIScrollViewIndicatorStyleWhite;
    self.tableView.tableFooterView = [[UIView alloc] init];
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

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.sections.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"ChapterCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleDefault reuseIdentifier:identifier];
        UIView *selected = [[UIView alloc] init];
        selected.backgroundColor = [[UIColor whiteColor] colorWithAlphaComponent:0.06];
        cell.selectedBackgroundView = selected;
    }
    PSBookSection *section = self.sections[indexPath.row];
    cell.textLabel.text = section.title.length ? section.title
        : [NSString stringWithFormat:@"Section %ld", (long)(indexPath.row + 1)];
    cell.textLabel.textColor = PSColorText();
    cell.textLabel.font = [UIFont systemFontOfSize:15];
    cell.backgroundColor = PSColorCard();
    cell.accessoryType = (indexPath.row == self.currentIndex)
        ? UITableViewCellAccessoryCheckmark : UITableViewCellAccessoryNone;
    cell.tintColor = PSColorTint();
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [tableView deselectRowAtIndexPath:indexPath animated:YES];
    if (self.onSelect) {
        self.onSelect(indexPath.row);
    }
    [self.navigationController popViewControllerAnimated:YES];
}

@end

@interface PSBookReaderViewController ()

@property (nonatomic, strong) PSBook *book;
@property (nonatomic, copy) NSArray<PSBookSection *> *sections;
@property (nonatomic, copy) NSString *bookTitle;
@property (nonatomic) NSInteger chapterIndex;
@property (nonatomic) CGFloat fontSize;
@property (nonatomic, strong) UITextView *textView;
@property (nonatomic, strong) UILabel *chapterLabel;
@property (nonatomic, strong) UIButton *prevButton;
@property (nonatomic, strong) UIButton *nextButton;
@property (nonatomic, strong) NSURLSessionDataTask *task;

@end

@implementation PSBookReaderViewController

- (instancetype)initWithBook:(PSBook *)book {
    if ((self = [super initWithNibName:nil bundle:nil])) {
        _book = book;
        _chapterIndex = 0;
        _sections = @[];
        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        CGFloat size = [defaults objectForKey:PSBookFontSizeKey] ? [defaults doubleForKey:PSBookFontSizeKey] : 19.0;
        _fontSize = MAX(14.0, MIN(30.0, size));
    }
    return self;
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = self.book.displayTitle;
    self.view.backgroundColor = PSColorBackground();

    self.textView = [[UITextView alloc] init];
    self.textView.translatesAutoresizingMaskIntoConstraints = NO;
    self.textView.editable = NO;
    self.textView.selectable = YES;
    self.textView.backgroundColor = PSColorBackground();
    self.textView.textColor = PSColorDim();
    self.textView.font = [UIFont systemFontOfSize:self.fontSize];
    self.textView.textContainerInset = UIEdgeInsetsMake(22, 18, 24, 18);
    self.textView.textContainer.lineFragmentPadding = 0;
    self.textView.indicatorStyle = UIScrollViewIndicatorStyleWhite;
    self.textView.alwaysBounceVertical = YES;
    self.textView.text = @"Loading book…";
    [self.view addSubview:self.textView];

    UIView *bar = [[UIView alloc] init];
    bar.translatesAutoresizingMaskIntoConstraints = NO;
    bar.backgroundColor = PSColorCard();
    [self.view addSubview:bar];

    UIView *line = [[UIView alloc] init];
    line.translatesAutoresizingMaskIntoConstraints = NO;
    line.backgroundColor = PSColorSeparator();
    [bar addSubview:line];

    self.prevButton = [self toolButtonWithTitle:@"\u25C0" action:@selector(previousChapter)];
    self.nextButton = [self toolButtonWithTitle:@"\u25B6" action:@selector(nextChapter)];
    UIButton *smaller = [self toolButtonWithTitle:@"A\u2212" action:@selector(fontSmaller)];
    UIButton *larger = [self toolButtonWithTitle:@"A+" action:@selector(fontLarger)];

    self.chapterLabel = [[UILabel alloc] init];
    self.chapterLabel.font = [UIFont monospacedDigitSystemFontOfSize:12 weight:UIFontWeightRegular];
    self.chapterLabel.textColor = PSColorDim();
    self.chapterLabel.textAlignment = NSTextAlignmentCenter;
    self.chapterLabel.text = @"0 / 0";
    [self.chapterLabel setContentHuggingPriority:UILayoutPriorityDefaultLow
                                 forAxis:UILayoutConstraintAxisHorizontal];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[
        self.prevButton, self.chapterLabel, self.nextButton, smaller, larger
    ]];
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    stack.axis = UILayoutConstraintAxisHorizontal;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 8.0;
    [bar addSubview:stack];

    [NSLayoutConstraint activateConstraints:@[
        [self.textView.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [self.textView.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [self.textView.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [self.textView.bottomAnchor constraintEqualToAnchor:bar.topAnchor],

        [bar.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [bar.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [bar.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor],
        [bar.heightAnchor constraintEqualToConstant:52],

        [line.topAnchor constraintEqualToAnchor:bar.topAnchor],
        [line.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor],
        [line.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor],
        [line.heightAnchor constraintEqualToConstant:1],

        [stack.leadingAnchor constraintEqualToAnchor:bar.leadingAnchor constant:12],
        [stack.trailingAnchor constraintEqualToAnchor:bar.trailingAnchor constant:-12],
        [stack.centerYAnchor constraintEqualToAnchor:bar.centerYAnchor]
    ]];

    [self loadBook];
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

- (UIButton *)toolButtonWithTitle:(NSString *)title action:(SEL)action {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:PSColorText() forState:UIControlStateNormal];
    [button setTitleColor:PSColorDim() forState:UIControlStateDisabled];
    button.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
    [button addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [button.widthAnchor constraintEqualToConstant:44].active = YES;
    [button.heightAnchor constraintEqualToConstant:40].active = YES;
    return button;
}

- (void)loadBook {
    [self.task cancel];
    self.navigationItem.rightBarButtonItem = nil;
    self.navigationItem.prompt = nil;
    self.textView.text = @"Loading book…";
    self.textView.textColor = PSColorDim();
    __weak PSBookReaderViewController *weakSelf = self;
    self.task = [[PSBookClient shared] fetchBookNamed:self.book.name
        expectedSize:self.book.size
        completion:^(NSString *title, NSArray<PSBookSection *> *sections, BOOL offline, NSError *error) {
        PSBookReaderViewController *strongSelf = weakSelf;
        if (!strongSelf) {
            return;
        }
        if (error) {
            strongSelf.textView.text = [NSString stringWithFormat:@"Could not load this book.\n\n%@\n\nOpen it once while the PadStation server is reachable to save an offline copy.",
                                        error.localizedDescription];
            strongSelf.chapterLabel.text = @"0 / 0";
            strongSelf.prevButton.enabled = NO;
            strongSelf.nextButton.enabled = NO;
            strongSelf.navigationItem.rightBarButtonItem =
                [[UIBarButtonItem alloc] initWithTitle:@"Retry" style:UIBarButtonItemStylePlain
                                                target:strongSelf action:@selector(loadBook)];
            return;
        }
        strongSelf.sections = sections ?: @[];
        strongSelf.bookTitle = title.length ? title : strongSelf.book.displayTitle;
        strongSelf.title = strongSelf.bookTitle;
        strongSelf.navigationItem.prompt = offline ? @"Offline copy" : nil;

        NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
        NSString *key = [PSBookChapterKeyPrefix stringByAppendingString:strongSelf.book.name];
        NSInteger saved = [defaults integerForKey:key];
        strongSelf.chapterIndex = (saved >= 0 && saved < (NSInteger)strongSelf.sections.count) ? saved : 0;

        if (strongSelf.sections.count > 1) {
            strongSelf.navigationItem.rightBarButtonItem =
                [[UIBarButtonItem alloc] initWithTitle:@"Chapters" style:UIBarButtonItemStylePlain
                                                target:strongSelf action:@selector(chaptersTapped)];
        }
        [strongSelf renderChapter];
    }];
}

- (void)renderChapter {
    if (self.sections.count == 0) {
        self.textView.text = @"No readable text was found in this book.";
        self.textView.textColor = PSColorDim();
        self.chapterLabel.text = @"0 / 0";
        self.prevButton.enabled = NO;
        self.nextButton.enabled = NO;
        return;
    }
    self.chapterIndex = MAX(0, MIN(self.chapterIndex, (NSInteger)self.sections.count - 1));
    PSBookSection *section = self.sections[self.chapterIndex];
    NSString *text = section.text.length ? section.text : @"This section has no text.";

    NSMutableParagraphStyle *paragraph = [[NSMutableParagraphStyle alloc] init];
    paragraph.lineSpacing = 4.0;
    paragraph.paragraphSpacing = 11.0;
    NSDictionary *attributes = @{
        NSFontAttributeName: [UIFont systemFontOfSize:self.fontSize],
        NSForegroundColorAttributeName: PSColorText(),
        NSParagraphStyleAttributeName: paragraph
    };
    self.textView.attributedText = [[NSAttributedString alloc] initWithString:text attributes:attributes];
    self.textView.contentOffset = CGPointZero;

    self.chapterLabel.text = [NSString stringWithFormat:@"%ld / %lu",
                              (long)(self.chapterIndex + 1), (unsigned long)self.sections.count];
    self.prevButton.enabled = self.chapterIndex > 0;
    self.nextButton.enabled = self.chapterIndex + 1 < (NSInteger)self.sections.count;

    NSString *key = [PSBookChapterKeyPrefix stringByAppendingString:self.book.name];
    [[NSUserDefaults standardUserDefaults] setInteger:self.chapterIndex forKey:key];
}

- (void)setChapter:(NSInteger)index {
    if (index < 0 || index >= (NSInteger)self.sections.count) {
        return;
    }
    self.chapterIndex = index;
    [self renderChapter];
}

- (void)previousChapter {
    [self setChapter:self.chapterIndex - 1];
}

- (void)nextChapter {
    [self setChapter:self.chapterIndex + 1];
}

- (void)chaptersTapped {
    PSChapterListViewController *list = [[PSChapterListViewController alloc] initWithStyle:UITableViewStylePlain];
    list.sections = self.sections;
    list.currentIndex = self.chapterIndex;
    __weak PSBookReaderViewController *weakSelf = self;
    list.onSelect = ^(NSInteger index) {
        [weakSelf setChapter:index];
    };
    [self.navigationController pushViewController:list animated:YES];
}

- (void)changeFontBy:(CGFloat)delta {
    CGFloat updated = MAX(14.0, MIN(30.0, self.fontSize + delta));
    if (updated == self.fontSize) {
        return;
    }
    CGFloat oldMax = MAX(1.0, self.textView.contentSize.height - self.textView.bounds.size.height);
    CGFloat fraction = MAX(0.0, MIN(1.0, self.textView.contentOffset.y / oldMax));
    self.fontSize = updated;
    [[NSUserDefaults standardUserDefaults] setDouble:updated forKey:PSBookFontSizeKey];
    [self renderChapter];
    dispatch_async(dispatch_get_main_queue(), ^{
        CGFloat newMax = MAX(0.0, self.textView.contentSize.height - self.textView.bounds.size.height);
        self.textView.contentOffset = CGPointMake(0, newMax * fraction);
    });
}

- (void)fontSmaller {
    [self changeFontBy:-1.0];
}

- (void)fontLarger {
    [self changeFontBy:1.0];
}

@end

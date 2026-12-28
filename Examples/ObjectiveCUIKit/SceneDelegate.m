#import <UIKit/UIKit.h>

@interface DashboardViewController : UIViewController
@property (nonatomic) NSInteger count;
@end

@implementation DashboardViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;

    UILabel *heading = [[UILabel alloc] init];
    heading.text = @"Objective-C UIKit 业务首页";
    heading.font = [UIFont preferredFontForTextStyle:UIFontTextStyleTitle2];
    heading.accessibilityTraits |= UIAccessibilityTraitHeader;

    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    [button setTitle:@"点击次数 0" forState:UIControlStateNormal];
    [button addTarget:self action:@selector(incrementCount:) forControlEvents:UIControlEventTouchUpInside];

    UIStackView *stack = [[UIStackView alloc] initWithArrangedSubviews:@[heading, button]];
    stack.axis = UILayoutConstraintAxisVertical;
    stack.alignment = UIStackViewAlignmentCenter;
    stack.spacing = 16;
    stack.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:stack];
    [NSLayoutConstraint activateConstraints:@[
        [stack.centerXAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerXAnchor],
        [stack.centerYAnchor constraintEqualToAnchor:self.view.safeAreaLayoutGuide.centerYAnchor]
    ]];
}

- (void)incrementCount:(UIButton *)button {
    self.count += 1;
    [button setTitle:[NSString stringWithFormat:@"点击次数 %ld", (long)self.count]
            forState:UIControlStateNormal];
}

@end

@interface SceneDelegate : UIResponder <UIWindowSceneDelegate>
@property (nonatomic, strong) UIWindow *window;
@end

@implementation SceneDelegate

- (void)scene:(UIScene *)scene
    willConnectToSession:(UISceneSession *)session
                  options:(UISceneConnectionOptions *)connectionOptions {
    if (![scene isKindOfClass:UIWindowScene.class]) {
        return;
    }

    self.window = [[UIWindow alloc] initWithWindowScene:(UIWindowScene *)scene];
    self.window.rootViewController = [[DashboardViewController alloc] init];
    [self.window makeKeyAndVisible];
}

@end

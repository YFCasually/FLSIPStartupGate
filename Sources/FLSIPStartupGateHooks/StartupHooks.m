#import <TargetConditionals.h>

#if TARGET_OS_IOS
#import <UIKit/UIKit.h>
#import <objc/runtime.h>

extern void FLSIPStartupGateDidFinishLaunching(void);
extern void FLSIPStartupGateWindowNeedsCover(const void *window);

static void exchangeWindowMethod(SEL original, SEL replacement) {
    Class cls = UIWindow.class;
    Method inherited = class_getInstanceMethod(cls, original);
    // setHidden: can be inherited from UIView. Keep the exchange local to UIWindow.
    class_addMethod(cls, original, method_getImplementation(inherited), method_getTypeEncoding(inherited));
    method_exchangeImplementations(class_getInstanceMethod(cls, original),
                                   class_getInstanceMethod(cls, replacement));
}

@implementation UIWindow (FLSIPStartupGateStartupHooks)

+ (void)load {
    exchangeWindowMethod(@selector(makeKeyAndVisible), @selector(fls_ipstartupgate_makeKeyAndVisible));
    exchangeWindowMethod(@selector(setHidden:), @selector(fls_ipstartupgate_setHidden:));
    exchangeWindowMethod(@selector(setWindowLevel:), @selector(fls_ipstartupgate_setWindowLevel:));
    [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidFinishLaunchingNotification
                                                    object:nil
                                                     queue:nil
                                                usingBlock:^(__unused NSNotification *notification) {
        FLSIPStartupGateDidFinishLaunching();
    }];
}

- (void)fls_ipstartupgate_makeKeyAndVisible {
    [self fls_ipstartupgate_makeKeyAndVisible];
    FLSIPStartupGateWindowNeedsCover((__bridge const void *)self);
}

- (void)fls_ipstartupgate_setHidden:(BOOL)hidden {
    [self fls_ipstartupgate_setHidden:hidden];
    if (!hidden) {
        FLSIPStartupGateWindowNeedsCover((__bridge const void *)self);
    }
}

- (void)fls_ipstartupgate_setWindowLevel:(UIWindowLevel)level {
    [self fls_ipstartupgate_setWindowLevel:level];
    FLSIPStartupGateWindowNeedsCover((__bridge const void *)self);
}

@end
#endif

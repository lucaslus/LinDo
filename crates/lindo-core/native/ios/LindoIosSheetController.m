// @contract
// Owned state:    none (UIViewController presentation wrapper for verify/auth modal)
// Inputs/Events:  LindoIosCfScriptHandler decl, LindoIosSheetController lifecycle
// Forbidden:      network/cookie state ownership inside view controller
// Log tag:        [ios.sheet_controller]
// Targeted test:  cargo check --manifest-path crates/lindo-core/Cargo.toml --locked --target aarch64-apple-ios-sim

@interface LindoIosCfScriptHandler : NSObject <WKScriptMessageHandler>
@property (weak) LindoIosBridgeHost *host;
@end

@interface LindoIosSheetController : UIViewController
@property (copy) dispatch_block_t onDismissedByUser;
@property (copy) dispatch_block_t onDismissAnimationFinished;
@property BOOL programmaticDismissInFlight;
@end

@implementation LindoIosSheetController
- (void)viewDidDisappear:(BOOL)animated {
    [super viewDidDisappear:animated];
    if (self.isBeingDismissed) {
        BOOL programmatic = self.programmaticDismissInFlight;
        self.programmaticDismissInFlight = NO;
        if (!programmatic && self.onDismissedByUser) {
            self.onDismissedByUser();
        }
        if (self.onDismissAnimationFinished) {
            self.onDismissAnimationFinished();
        }
    }
}
@end


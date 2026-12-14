#import "WebUIDelegate.h"

@implementation WebUIDelegate {
    void (^_pending)(NSArray<NSURL *> *);
}

+ (instancetype)shared {
    static WebUIDelegate *s;
    static dispatch_once_t once;
    dispatch_once(&once, ^{ s = [WebUIDelegate new]; });
    return s;
}

#pragma mark - helpers

- (UIViewController *)topVC {
    UIWindow *key = nil;
    for (UIScene *sc in UIApplication.sharedApplication.connectedScenes) {
        if (![sc isKindOfClass:UIWindowScene.class]) continue;
        for (UIWindow *w in ((UIWindowScene *)sc).windows) {
            if (w.isKeyWindow) { key = w; break; }
        }
        if (key) break;
    }
    UIViewController *vc = key.rootViewController;
    while (vc.presentedViewController) vc = vc.presentedViewController;
    return vc;
}

- (void)finish:(nullable NSArray<NSURL *> *)urls {
    if (_pending) {
        _pending(urls);
        _pending = nil;
    }
}

#pragma mark - JS panels

- (void)webView:(WKWebView *)webView
    runJavaScriptAlertPanelWithMessage:(NSString *)message
                      initiatedByFrame:(WKFrameInfo *)frame
                     completionHandler:(void (^)(void))completionHandler {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:nil
                                                              message:message
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault
                                       handler:^(UIAlertAction *x) { completionHandler(); }]];
    [[self topVC] presentViewController:a animated:YES completion:nil];
}

- (void)webView:(WKWebView *)webView
    runJavaScriptConfirmPanelWithMessage:(NSString *)message
                        initiatedByFrame:(WKFrameInfo *)frame
                       completionHandler:(void (^)(BOOL))completionHandler {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:nil
                                                              message:message
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel
                                       handler:^(UIAlertAction *x) { completionHandler(NO); }]];
    [a addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault
                                       handler:^(UIAlertAction *x) { completionHandler(YES); }]];
    [[self topVC] presentViewController:a animated:YES completion:nil];
}

- (void)webView:(WKWebView *)webView
    runJavaScriptTextInputPanelWithPrompt:(NSString *)prompt
                              defaultText:(nullable NSString *)defaultText
                         initiatedByFrame:(WKFrameInfo *)frame
                        completionHandler:(void (^)(NSString * _Nullable))completionHandler {
    UIAlertController *a = [UIAlertController alertControllerWithTitle:nil
                                                              message:prompt
                                                       preferredStyle:UIAlertControllerStyleAlert];
    [a addTextFieldWithConfigurationHandler:^(UITextField *t) { t.text = defaultText; }];
    [a addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel
                                       handler:^(UIAlertAction *x) { completionHandler(nil); }]];
    [a addAction:[UIAlertAction actionWithTitle:@"确定" style:UIAlertActionStyleDefault
                                       handler:^(UIAlertAction *x) {
        completionHandler(a.textFields.firstObject.text);
    }]];
    [[self topVC] presentViewController:a animated:YES completion:nil];
}

#pragma mark - <input type=file>

- (void)webView:(WKWebView *)webView
    runOpenPanelWithParameters:(WKOpenPanelParameters *)parameters
              initiatedByFrame:(WKFrameInfo *)frame
             completionHandler:(void (^)(NSArray<NSURL *> * _Nullable))completionHandler {
    _pending = [completionHandler copy];

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"选择来源"
                                                                   message:nil
                                                            preferredStyle:UIAlertControllerStyleActionSheet];
    __weak typeof(self) weakSelf = self;
    // action sheet 的 dismiss 动画没走完就 present 下一个，会报
    // "Attempt to present ... while a presentation is in progress"，这里等 0.25s
    [sheet addAction:[UIAlertAction actionWithTitle:@"照片图库" style:UIAlertActionStyleDefault
                                           handler:^(UIAlertAction *x) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [weakSelf presentPhotos]; });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"文件" style:UIAlertActionStyleDefault
                                           handler:^(UIAlertAction *x) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(0.25 * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{ [weakSelf presentFiles]; });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel
                                           handler:^(UIAlertAction *x) { [weakSelf finish:nil]; }]];

    UIViewController *host = [self topVC];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = host.view;
        sheet.popoverPresentationController.sourceRect =
            CGRectMake(CGRectGetMidX(host.view.bounds), CGRectGetMaxY(host.view.bounds), 0, 0);
    }
    [host presentViewController:sheet animated:YES completion:nil];
}

- (void)presentPhotos {
    PHPickerConfiguration *cfg = [[PHPickerConfiguration alloc] init];
    cfg.selectionLimit = 1;
    cfg.preferredAssetRepresentationMode = PHPickerConfigurationAssetRepresentationModeCurrent;
    cfg.filter = [PHPickerFilter anyFilterMatchingSubfilters:@[ [PHPickerFilter imagesFilter],
                                                                [PHPickerFilter videosFilter] ]];
    PHPickerViewController *p = [[PHPickerViewController alloc] initWithConfiguration:cfg];
    p.delegate = self;
    [[self topVC] presentViewController:p animated:YES completion:nil];
}

- (void)presentFiles {
    UIDocumentPickerViewController *p =
        [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[ UTTypeItem ] asCopy:YES];
    p.delegate = self;
    p.allowsMultipleSelection = NO;
    [[self topVC] presentViewController:p animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    PHPickerResult *r = results.firstObject;
    if (!r) { [self finish:nil]; return; }

    NSItemProvider *prov = r.itemProvider;
    BOOL isMovie = [prov hasItemConformingToTypeIdentifier:UTTypeMovie.identifier];
    NSString *typeID = isMovie ? UTTypeMovie.identifier : UTTypeImage.identifier;
    NSString *ext = isMovie ? @"mov" : @"jpg";
    NSURL *dst = [NSFileManager.defaultManager.temporaryDirectory
                  URLByAppendingPathComponent:[NSUUID.UUID.UUIDString stringByAppendingPathExtension:ext]];

    __weak typeof(self) weakSelf = self;
    [prov loadFileRepresentationForTypeIdentifier:typeID
                                completionHandler:^(NSURL *url, NSError *err) {
        NSArray<NSURL *> *out = nil;
        if (url) {
            NSError *cpErr = nil;
            if ([NSFileManager.defaultManager copyItemAtURL:url toURL:dst error:&cpErr]) {
                out = @[ dst ];
            }
        }
        dispatch_async(dispatch_get_main_queue(), ^{ [weakSelf finish:out]; });
    }];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller
    didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    [self finish:urls];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    [self finish:nil];
}

@end

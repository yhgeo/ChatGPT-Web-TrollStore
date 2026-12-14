#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <WebKit/WebKit.h>
#import <PhotosUI/PhotosUI.h>

NS_ASSUME_NONNULL_BEGIN

/// 只负责 WKUIDelegate：JS 弹窗 + <input type=file> 上传
/// 单独放 ObjC 是因为 Xcode 26 的 SDK 把 WKOpenPanelParameters 标成了 iOS 18.4+，
/// Swift 会按 availability 直接编译失败，ObjC 只当警告。
@interface WebUIDelegate : NSObject <WKUIDelegate, UIDocumentPickerDelegate, PHPickerViewControllerDelegate>

+ (instancetype)shared;

@end

NS_ASSUME_NONNULL_END

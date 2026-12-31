// NotiFix.m - chạy trong NotificationService.appex, nạp SAU LEMNotify.dylib
// Build trên macOS có Xcode:
// xcrun -sdk iphoneos clang -arch arm64 -miphoneos-version-min=14.0 -dynamiclib -fobjc-arc \
//   -framework Foundation -framework UserNotifications \
//   -install_name @rpath/NotiFix.dylib NotiFix.m -o NotiFix.dylib

#import <Foundation/Foundation.h>
#import <UserNotifications/UserNotifications.h>
#import <objc/runtime.h>
#import <os/log.h>

#define NFLog(fmt, ...) os_log(OS_LOG_DEFAULT, "[NotiFix] %{public}@", \
    [NSString stringWithFormat:fmt, ##__VA_ARGS__])

typedef void (^NFHandler)(UNNotificationContent *);
static void (*origDidReceive)(id, SEL, UNNotificationRequest *, NFHandler);

// Trống hoặc câu chung chung
static BOOL NFUseless(NSString *s) {
    NSString *t = [[s ?: @"" precomposedStringWithCanonicalMapping] lowercaseString];
    t = [t stringByTrimmingCharactersInSet:
         [NSCharacterSet characterSetWithCharactersInString:@" .!\n\t"]];
    if (t.length == 0) return YES;
    NSArray *generic = @[@"bạn đã nhận được tin nhắn", @"bạn đã nhận được một tin nhắn",
                         @"bạn có tin nhắn mới", @"you received a message",
                         @"you have a new message", @"new message"];
    for (NSString *g in generic)
        if ([t isEqualToString:g.precomposedStringWithCanonicalMapping]) return YES;
    return NO;
}

static void nfDidReceive(id self, SEL _cmd, UNNotificationRequest *request, NFHandler handler) {
    UNNotificationContent *push = request.content;
    // Chỉ ghi tên khóa và độ dài, không ghi nội dung tin nhắn
    NFLog(@"push: title=%lu body=%lu keys=%@", (unsigned long)push.title.length,
          (unsigned long)push.body.length, push.userInfo.allKeys);

    NFHandler wrapped = ^(UNNotificationContent *result) {
        UNMutableNotificationContent *out = [result mutableCopy];
        NFLog(@"ket qua: title=%lu body=%lu generic=%d", (unsigned long)out.title.length,
              (unsigned long)out.body.length, NFUseless(out.body));

        if (out.title.length == 0)
            out.title = push.title.length ? push.title : @"Messenger";
        if (NFUseless(out.body)) {
            if (!NFUseless(push.body)) out.body = push.body;      // lấy lại chữ gốc
            else if (out.body.length == 0 && out.attachments.count == 0)
                out.body = @"Tin nhắn mới";                       // tránh banner trống
        }
        handler(out ?: result);
    };
    origDidReceive(self, _cmd, request, wrapped);
}

__attribute__((constructor)) static void NFInit(void) {
    @autoreleasepool {
        NSDictionary *ext = NSBundle.mainBundle.infoDictionary[@"NSExtension"];
        if (![ext[@"NSExtensionPointIdentifier"]
              isEqual:@"com.apple.usernotifications.service"]) return;

        Class cls = NSClassFromString(ext[@"NSExtensionPrincipalClass"]);
        SEL sel = @selector(didReceiveNotificationRequest:withContentHandler:);
        Method m = class_getInstanceMethod(cls, sel);
        if (!m) { NFLog(@"khong tim thay ham cua %@", cls); return; }

        origDidReceive = (void *)method_getImplementation(m);
        // Thêm vào chính lớp con nếu hàm được kế thừa, nếu không thì thay thế
        class_replaceMethod(cls, sel, (IMP)nfDidReceive, method_getTypeEncoding(m));

        NSURL *group = [NSFileManager.defaultManager
            containerURLForSecurityApplicationGroupIdentifier:@"group.com.facebook.Messenger"];
        NFLog(@"da hook %@, app group=%d", cls, group != nil);
    }
}

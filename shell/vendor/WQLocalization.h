//
//  WQLocalization.h
//  精简版。原文件依赖 .lproj 语言表和一整套运行时切换逻辑，
//  壳不需要本地化——WQLocalized 直接返回 key，WQVerbatim 原样返回。
//
//  WQLaunchServices.m 只用到这两个（第 1540 行：
//  `WQVerbatim(WQLocalized(name))`），其余声明一并保留以免调用方缺符号。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

extern NSString *const WQLanguageDefaultsKey;

NSString *WQLanguageInUse(void);

NSString *WQLocalized(NSString *key);
NSString *_Nullable WQLocalizedNullable(NSString *_Nullable text);
NSString *WQLocalizedFormat(NSString *key, ...) NS_FORMAT_FUNCTION(1, 2);

NSString *_Nullable WQVerbatim(NSString *_Nullable text);
BOOL WQIsVerbatim(NSString *_Nullable text);

NS_ASSUME_NONNULL_END

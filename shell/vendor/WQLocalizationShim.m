//
//  WQLocalizationShim.m
//  WQLocalization.h 的实现。壳不做本地化，所有函数都是恒等映射——
//  英文 key 原样返回，已经本地化的文本原样返回。
//

#import "WQLocalization.h"

NSString *const WQLanguageDefaultsKey = @"WQLanguage";

NSString *WQLanguageInUse(void)
{
    return @"en";
}

NSString *WQLocalized(NSString *key)
{
    return key ?: @"";
}

NSString *WQLocalizedNullable(NSString *text)
{
    return text;
}

NSString *WQLocalizedFormat(NSString *key, ...)
{
    if (!key) return @"";
    va_list ap;
    va_start(ap, key);
    NSString *s = [[NSString alloc] initWithFormat:key arguments:ap];
    va_end(ap);
    return s ?: key;
}

NSString *WQVerbatim(NSString *text)
{
    return text;
}

BOOL WQIsVerbatim(NSString *text)
{
    (void)text;
    return YES;
}

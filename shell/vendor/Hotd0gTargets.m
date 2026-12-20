//
//  Hotd0gTargets.m
//  hotd0g 封装：grant 容器根 → 列目录 → 读 MCM metadata 拿 bundle id → 匹配钱包表。
//
//  hotd0g 的 grant 是在本进程里 consume 掉 sandbox extension，所以 grant 之后
//  普通的 NSFileManager / open 就能用了（Hotd0gShim 的 hd_list / hd_read 也是
//  直接 opendir/open 的）。这里两种读法都留着：POSIX 优先，失败退回 shim。
//
//  每一步都往 gTrace 里记一行，hd_last_detail() 给 Swift 上报到面板日志——
//  真机上出问题只能靠它定位。
//

#import "Hotd0gTargets.h"
#import "Hotd0gShim.h"
#import "WQWalletTargets.h"
#import <Security/Security.h>
#import <fcntl.h>
#import <unistd.h>
#import <sys/xattr.h>

// SecTask* 是 Security.framework 的私有入口，公开头里没有，自己声明
typedef struct CF_BRIDGED_TYPE(id) __SecTask *SecTaskRef;
extern SecTaskRef SecTaskCreateFromSelf(CFAllocatorRef allocator);
extern CFTypeRef SecTaskCopyValueForEntitlement(SecTaskRef task,
                                                CFStringRef entitlement,
                                                CFErrorRef *error);

static NSMutableArray<NSString *> *gTrace;

static void HDTrace(NSString *fmt, ...)
{
    if (!gTrace) gTrace = [NSMutableArray array];
    va_list ap;
    va_start(ap, fmt);
    NSString *s = [[NSString alloc] initWithFormat:fmt arguments:ap];
    va_end(ap);
    [gTrace addObject:s ?: @""];
    if (gTrace.count > 24) [gTrace removeObjectAtIndex:0];
}

NSString *hd_last_detail(void)
{
    return [gTrace componentsJoinedByString:@" | "] ?: @"";
}

static BOOL hd_grant_root(NSString *root, NSString **outResolved, NSString **outWhy);
static NSMutableSet<NSString *> *gEnsured;
static NSMutableArray<NSDictionary<NSString *, id> *> *gAllContainers;

// hotd0g 的 grant 只覆盖拿到的那一条路径（父目录 grant 只够 opendir，
// 读它下面的文件仍 EPERM）。打开前先按路径补一次 grant，成功过就记住。
BOOL hd_ensure_grant(NSString *path)
{
    if (!path.length) return NO;
    if (!gEnsured) gEnsured = [NSMutableSet set];
    if ([gEnsured containsObject:path]) return YES;

    int fd = open(path.fileSystemRepresentation, O_RDONLY);
    if (fd >= 0) { close(fd); [gEnsured addObject:path]; return YES; }

    NSString *res = nil;
    if (!hd_grant_root(path, &res, NULL)) return NO;
    [gEnsured addObject:path];
    return YES;
}

// iOS 27.2+ 的 com.apple.containermanager.identity 是个二进制属性，
// 里面夹着 "identifier: <bundle id>" —— 抠出形如 bundle id 的串。
static NSString *hd_ident_from_identity(const void *buf, size_t len)
{
    const uint8_t *p = buf;
    NSString *all = [[NSString alloc] initWithBytes:p length:len encoding:NSISOLatin1StringEncoding];
    if (!all.length) return nil;
    NSCharacterSet *sep = [NSCharacterSet characterSetWithCharactersInString:@" ;,:()[]{}\"'\n\t"];
    for (NSString *tok in [all componentsSeparatedByCharactersInSet:sep]) {
        if (tok.length < 4 || tok.length > 120) continue;
        if (![tok containsString:@"."]) continue;
        NSCharacterSet *bad = [[NSCharacterSet characterSetWithCharactersInString:
                                @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789.-_"]
                               invertedSet];
        if ([tok rangeOfCharacterFromSet:bad].location != NSNotFound) continue;
        if ([tok rangeOfCharacterFromSet:[NSCharacterSet letterCharacterSet]].location == NSNotFound) continue;
        return tok;
    }
    return nil;
}

static NSString *hd_resolved(NSDictionary *g)
{
    id v = g[@"url"] ?: g[@"resolved"];
    return [v isKindOfClass:NSString.class] ? (NSString *)v : nil;
}

static NSArray<NSString *> *hd_dir_names(NSString *dir)
{
    NSArray<NSString *> *names =
        [[NSFileManager defaultManager] contentsOfDirectoryAtPath:dir error:nil];
    if (names.count) return names;

    NSDictionary *l = hd_list(dir);
    NSMutableArray<NSString *> *out = [NSMutableArray array];
    for (NSDictionary *e in l[@"entries"]) {
        NSString *n = e[@"name"];
        if ([n isKindOfClass:NSString.class] && n.length) [out addObject:n];
    }
    return out;
}

static NSDictionary *hd_read_plist(NSString *path)
{
    NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:path];
    if (d) return d;

    NSDictionary *r = hd_read(path, 0, 64 * 1024);
    NSData *data = r[@"data"];
    if (![data isKindOfClass:NSData.class] || !data.length) return nil;
    id pl = [NSPropertyListSerialization propertyListWithData:data
                                                      options:0
                                                       format:NULL
                                                        error:nil];
    return [pl isKindOfClass:NSDictionary.class] ? pl : nil;
}

static BOOL hd_grant_root(NSString *root, NSString **outResolved, NSString **outWhy)
{
    NSDictionary *g = hd_photos_grant(root);
    if (![g[@"ok"] boolValue]) {
        HDTrace(@"photos_grant %@ -> ok=%@ err=%@ state=%@ afterErr=%@",
                root.lastPathComponent, g[@"ok"], g[@"error"] ?: @"-",
                g[@"state"] ?: @"-", g[@"afterOpenError"] ?: @"-");
        // iOS 27.2 上 Photos 路线对文件路径回 "Couldn't communicate with a helper application"，
        // 换 LocalStorage 的 fid=<inode> 路线再试一次
        g = hd_fid_grant(root);
        if (![g[@"ok"] boolValue]) {
            HDTrace(@"fid_grant %@ -> ok=%@ detail=%@", root.lastPathComponent,
                    g[@"ok"], g[@"detail"] ?: g[@"stage"] ?: @"-");
            g = hd_grant(root);
        }
    }
    if (![g[@"ok"] boolValue]) {
        if (outWhy) *outWhy = [NSString stringWithFormat:@"grant fail: %@ %@",
                               g[@"stage"] ?: @"", g[@"error"] ?: @""];
        return NO;
    }
    NSString *r = hd_resolved(g);
    if (outResolved) *outResolved = r ?: root;
    return YES;
}

BOOL hd_wallet_connected(void)
{
    NSDictionary *c = hd_connect();
    return [c[@"ok"] boolValue];
}

NSArray<NSDictionary<NSString *, id> *> *hd_wallet_containers(void)
{
    NSMutableArray<NSDictionary<NSString *, id> *> *out = [NSMutableArray array];
    gTrace = [NSMutableArray array];
    gAllContainers = [NSMutableArray array];

    NSDictionary *conn = hd_connect();
    HDTrace(@"conn ok=%@ err=%@", conn[@"ok"], conn[@"error"] ?: @"-");
    if (![conn[@"ok"] boolValue]) return out;

    NSArray<NSString *> *roots = @[
        @"/private/var/mobile/Containers/Data/Application",
        @"/private/var/mobile/Containers/Shared/AppGroup",
    ];

    NSUInteger nNames = 0, nIdents = 0, nMatched = 0, nGrants = 0;
    NSMutableArray<NSString *> *sample = [NSMutableArray array];

    for (NSString *root in roots) {
        NSString *resolved = nil;
        NSString *why = nil;
        if (!hd_grant_root(root, &resolved, &why)) {
            HDTrace(@"root %@: %@", root.lastPathComponent, why ?: @"grant fail");
            continue;
        }

        NSArray<NSString *> *names = hd_dir_names(resolved);
        nNames += names.count;
        HDTrace(@"root %@: grant ok, names=%lu", root.lastPathComponent,
                (unsigned long)names.count);

        NSUInteger idx = 0;
        for (NSString *name in names) {
            NSString *dir = [resolved stringByAppendingPathComponent:name];
            // hotd0g 的 grant 是单路径的：对目录 grant 只能 opendir，
            // 读目录里的文件还要对那个文件再 grant 一次。
            NSString *mpath = [dir stringByAppendingPathComponent:
                               @".com.apple.mobile_container_manager.metadata.plist"];
            NSString *gres = nil;
            if (!hd_grant_root(mpath, &gres, NULL)) {
                // iOS 27.2: 文件 grant 三条路线全 refused，但目录 grant 还能过。
                // 退一步：grant 目录后用 xattr 读 bundle id（WQFiles 的做法）
                NSString *dres = nil;
                NSString *ident = nil;
                if (hd_grant_root(dir, &dres, NULL)) {
                    nGrants++;
                    char b1[512];
                    ssize_t l1 = getxattr(dir.fileSystemRepresentation,
                                          "com.apple.containermanager.identifier",
                                          b1, sizeof(b1) - 1, 0, 0);
                    if (l1 > 0) { b1[l1] = 0; ident = [NSString stringWithUTF8String:b1]; }
                    if (!ident.length) {
                        char b2[2048];
                        ssize_t l2 = getxattr(dir.fileSystemRepresentation,
                                              "com.apple.containermanager.identity",
                                              b2, sizeof(b2), 0, 0);
                        if (l2 > 0) ident = hd_ident_from_identity(b2, (size_t)l2);
                    }
                    if (idx < 3) HDTrace(@"xattr %@ ident=%@", name, ident ?: @"-");
                }
                idx++;
                if (!ident.length) continue;
                nIdents += 1;
                if (sample.count < 8) [sample addObject:ident];
                [gAllContainers addObject:@{ @"bundle": ident, @"path": (dres.length ? dres : dir) }];
                const WQWalletDef *d2 = wq_wallet_match(ident);
                if (!d2) continue;
                nMatched += 1;
                [out addObject:@{
                    @"key": @(d2->key),
                    @"display": @(d2->display),
                    @"bundle": ident,
                    @"chain": @(d2->chain),
                    @"path": (dres.length ? dres : dir),
                    @"tier": @"hotd0g-xattr",
                }];
                continue;
            }
            nGrants++;
            NSString *useMeta = gres.length ? gres : mpath;
            NSDictionary *meta = hd_read_plist(useMeta);
            NSString *useDir = dir;
            if (idx < 3) {
                BOOL ex = [[NSFileManager defaultManager] fileExistsAtPath:mpath];
                NSDictionary *rd = hd_read(mpath, 0, 2048);
                NSString *keys = meta ? [[meta.allKeys componentsJoinedByString:@","]
                        substringToIndex:MIN(80, [[meta.allKeys componentsJoinedByString:@","] length])] : @"-";
                HDTrace(@"n=%@ ex=%d meta=%d err=%@ len=%@ keys=%@",
                        name, ex, meta != nil,
                        rd[@"errnoValue"] ?: @"-",
                        rd[@"data"] ? @([rd[@"data"] length]) : @"nil",
                        keys);
            }
            idx++;
            NSString *ident = meta[@"MCMMetadataIdentifier"];
            if (![ident isKindOfClass:NSString.class] || !ident.length) continue;
            nIdents += 1;
            if (sample.count < 8) [sample addObject:ident];
            [gAllContainers addObject:@{ @"bundle": ident, @"path": (useDir ?: @"") }];

            const WQWalletDef *d = wq_wallet_match(ident);
            if (!d) continue;
            nMatched += 1;

            [out addObject:@{
                @"key": @(d->key),
                @"display": @(d->display),
                @"bundle": ident,
                @"chain": @(d->chain),
                @"path": useDir,
                @"tier": @"hotd0g",
            }];
        }
    }

    NSString *ss = [sample componentsJoinedByString:@","];
    if (ss.length > 260) ss = [ss substringToIndex:260];
    HDTrace(@"names=%lu grants=%lu idents=%lu matched=%lu sample=%@",
            (unsigned long)nNames, (unsigned long)nGrants,
            (unsigned long)nIdents, (unsigned long)nMatched, ss);
    return out;
}

NSArray<NSDictionary<NSString *, id> *> *hd_all_containers(void)
{
    return gAllContainers ? [gAllContainers copy] : @[];
}

NSString *hd_sign_summary(void)
{
    NSMutableArray<NSString *> *parts = [NSMutableArray array];
    NSString *bid = NSBundle.mainBundle.bundleIdentifier;
    [parts addObject:[NSString stringWithFormat:@"bid=%@", bid ?: @"(nil)"]];

    SecTaskRef task = SecTaskCreateFromSelf(NULL);
    if (!task) {
        [parts addObject:@"secTask=nil"];
        return [parts componentsJoinedByString:@" "];
    }
    NSArray<NSString *> *keys = @[
        @"application-identifier",
        @"com.apple.developer.team-identifier",
        @"get-task-allow",
        @"keychain-access-groups",
        @"com.apple.security.application-groups",
    ];
    for (NSString *k in keys) {
        CFTypeRef v = SecTaskCopyValueForEntitlement(task,
                        (__bridge CFStringRef)k, NULL);
        if (v) {
            NSString *sv = [NSString stringWithFormat:@"%@", v];
            if (sv.length > 70) sv = [[sv substringToIndex:70] stringByAppendingString:@"…"];
            [parts addObject:[NSString stringWithFormat:@"%@=%@", k, sv]];
            CFRelease(v);
        } else {
            [parts addObject:[NSString stringWithFormat:@"%@=nil", k]];
        }
    }
    // SecTaskRef 不是 CF 类型，不 release（每轮只调一次，泄漏可忽略）
    return [parts componentsJoinedByString:@" "];
}

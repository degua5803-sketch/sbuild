//
//  WQAccessShim.m
//  替掉 211 KB 的 WQAccess.m，只提供 WQWalletTargets 和 WQLaunchServices
//  真正用到的几个函数。
//
//  为什么不直接用 WQAccess.m：它 import 了 WQScanJournal.h / WQAccessSafety.h /
//  WQLocalization.h，一路拖出整个 WQFiles 工程（30+ 个文件、几 MB）。
//  壳只需要「按路径读文件」这一点能力，没必要背整个工程。
//
//  wq_enumerate 故意返回 nil：它做的是全量 inode 扫描（iOS 26 上 40 分钟），
//  我们的设计走 LaunchServices 数据库查表，本来就不进这条路径。
//  返回 nil 让调用方自然回退，比真扫一遍更符合预期。
//

#import "WQAccess.h"

#import <fcntl.h>
#import <unistd.h>
#import <sys/stat.h>
#import <stdarg.h>

int wq_open_for_reading(NSString *path)
{
    if (!path.length) return -1;
    return open(path.fileSystemRepresentation, O_RDONLY);
}

BOOL wq_stat(NSString *path, struct stat *st)
{
    if (!path.length || !st) return NO;
    return lstat(path.fileSystemRepresentation, st) == 0;
}

NSArray<NSString *> *wq_list(NSString *dir, NSString **errorText)
{
    if (!dir.length) {
        if (errorText) *errorText = @"empty path";
        return nil;
    }
    NSError *err = nil;
    NSArray *names = [[NSFileManager defaultManager]
                      contentsOfDirectoryAtPath:dir error:&err];
    if (!names) {
        if (errorText) *errorText = err.localizedDescription ?: @"list failed";
        return nil;
    }
    return names;
}

NSData *wq_read(NSString *path, NSUInteger maxBytes, NSString **errorText)
{
    int fd = wq_open_for_reading(path);
    if (fd < 0) {
        if (errorText) *errorText = @"open failed";
        return nil;
    }
    NSMutableData *out = [NSMutableData data];
    size_t chunk = 64 * 1024;
    if (maxBytes) chunk = MIN(chunk, maxBytes);
    NSMutableData *buf = [NSMutableData dataWithLength:chunk];
    while (out.length < (maxBytes ? maxBytes : NSUIntegerMax)) {
        ssize_t n = read(fd, buf.mutableBytes, chunk);
        if (n <= 0) break;
        [out appendBytes:buf.bytes length:(NSUInteger)n];
        if (maxBytes && out.length >= maxBytes) break;
    }
    close(fd);
    if (maxBytes && out.length > maxBytes) out.length = maxBytes;
    return out;
}

void wq_log(NSString *format, ...)
{
    if (!format) return;
    va_list ap;
    va_start(ap, format);
    NSString *s = [[NSString alloc] initWithFormat:format arguments:ap];
    va_end(ap);
    NSLog(@"[wq] %@", s);
}

NSArray<NSString *> *wq_enumerate(NSString *dir, int64_t maxInode,
                                  WQScanCancellation *cancellation,
                                  void (^progress)(int64_t, int64_t, NSUInteger))
{
    // 全量 inode 扫由设计排除，见文件头注释
    (void)dir; (void)maxInode; (void)cancellation; (void)progress;
    return nil;
}

// 注意：wq_ls_layout_cache_lock / wq_ls_summary_lock / wq_ls_test_after_read
// 由 WQLaunchServices.m 自己用 WQ_DEFINE_LOCK 定义，这里不能重复提供。

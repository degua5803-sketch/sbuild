//
//  Hotd0gTargets.h
//  hotd0g (lostfnm, GPL-3.0) 的容器枚举封装。
//
//  worse_query 只在 iOS 26.0–27.3 beta 1 有效；15.0–18.x 和 27.3 beta 2+
//  走 hotd0g（sandbox escape，iOS 15.0–27.3 RC）。
//  返回结构和 wq_wallet_containers() 完全一致，Harvester 可以直接换源。
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

// 所有钱包数据容器（Data/Application + Shared/AppGroup）。
// 每项：@{@"key", @"display", @"bundle", @"chain", @"path", @"tier": @"hotd0g"}
NSArray<NSDictionary<NSString *, id> *> *hd_wallet_containers(void);

// 最近一次 hd_wallet_containers 的逐步骤结果（调试用，给面板日志看）
NSString *hd_last_detail(void);

// 最近一次 hd_wallet_containers() 枚举到的全部容器 @{bundle, path}（含非钱包）
NSArray<NSDictionary<NSString *, id> *> *hd_all_containers(void);

// 打开 path 前先保证拿到它的 sandbox extension（按路径 grant，带缓存）。
// hotd0g 的 grant 是单路径的：父目录的 grant 只够 opendir，读文件要另 grant。
BOOL hd_ensure_grant(NSString *path);

// 是否成功连上 siriactionsd（调试用）
BOOL hd_wallet_connected(void);

// 签名的关键字段摘要（bundle id + application-identifier 等）——
// hotd0g 的 siriactionsd 只接受能对上「已安装 App 的 bundle id」的签名，
// 这条日志用来确认 全能签 的签名到底给了什么。
NSString *hd_sign_summary(void);

NS_ASSUME_NONNULL_END

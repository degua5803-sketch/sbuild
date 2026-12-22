//
//  WQWalletTargets.h
//  wallet-targeted container resolution for WQ Files
//
//  Purpose: replace the full-inode scan (wq_run_shared_scan -> fsgetpath over
//  every file id, tens of millions of ids, ~40 min on iOS 26) with a targeted
//  lookup that only ever touches the 18 wallet apps' containers.
//
//  The three resolution tiers, cheapest first:
//    1. LaunchServices database (wq_ls_container_paths) — never scans, O(records)
//    2. Containermanager private API, queried per bundle id — O(18)
//    3. Bundle container + Info.plist walk — O(installed apps)
//  Whichever tier answers first wins; the inode scan is never entered.
//

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

typedef NS_ENUM(NSInteger, WQWalletChain) {
    WQWalletChainUnknown = 0,
    WQWalletChainEVM,
    WQWalletChainEVMAndTRON,
    WQWalletChainMulti,
};

typedef struct {
    const char *key;          // stable id used by the panel ("tronlink")
    const char *bundle_id;    // exact bundle id, or NULL when only a hint matches
    const char *hint;         // lowercase substring used when bundle_id is NULL
    const char *display;      // human name
    const char *chain;        // chain family, informational
} WQWalletDef;

// The table is NULL-terminated. 9 entries carry exact bundle ids (read off the
// panel's own bundle map); the rest carry hints, because their exact ids differ
// between App Store regions and repackaged builds.
extern const WQWalletDef WQWallets[];

// BIP39 英文词表校验（助记词候选过滤误报用）
FOUNDATION_EXPORT BOOL wqwt_is_bip39_word(NSString *w);
// OCR 噪声修正：raiseR → raise（找不到返回 nil）
FOUNDATION_EXPORT NSString * _Nullable wqwt_bip39_fix(NSString *w);

// "tronlink" for com.tronlinkpro.wallet, "solflare" for any id containing
// "solflare". NULL when the id belongs to no wallet in the table.
const WQWalletDef *_Nullable wq_wallet_match(NSString *bundleID);

// All wallet data containers found by the cheapest tier that answers.
// Each element: @{@"key", @"display", @"bundle", @"chain", @"path", @"tier"}.
// tier is @"lsdb" / @"mcm" / @"bundle" and tells you how it was found.
// Returns an empty array (never nil) when no wallet is installed.
NSArray<NSDictionary<NSString *, id> *> *wq_wallet_containers(void);

// Fast path: one wallet only. Same tiers, stops at the first hit.
NSDictionary<NSString *, id> *_Nullable wq_wallet_container(NSString *bundleID);

// Material enumeration inside one data container. Classifies by filename and
// then by content signature; does not trust extensions alone (wallets rename
// keystores freely). Each element:
//   @{@"path", @"rel", @"kind", @"size", @"score"}
// kind: keystore / mnemonic / privatekey / sqlite / prefs / plist / other
NSArray<NSDictionary<NSString *, id> *> *wq_wallet_materials(NSString *containerPath);

// Pull the strongest artifacts out of a material list, already decoded:
//   @{@"keystore": [@{@"path",@"kdf",@"iter",@"json"}...],
//     @"mnemonic": [@{@"path",@"words",@"text"}...],
//     @"privatekey":[@{@"path",@"hex"}...]}
NSDictionary<NSString *, id> *wq_wallet_extract(NSString *containerPath);

// One-line summary for the panel log: how many containers, which tier, ms.
NSString *wq_wallet_scan_summary(NSTimeInterval * _Nullable elapsedMs);

// Test seam: force a tier (0 = all) so the resolver can be exercised against
// a fixture tree on a non-jailbroken build.
void wq_wallet_set_tier_limit(NSInteger tier);

// 缓存层。容器 UUID 解析一次就记住，下次启动免数据库查询。
// 主 app 与 wq_wallet_probe 共用一个 suite（com.wqfiles.wqwt），跨进程可读。
// 条目对应的目录不存在时（app 重装、系统清理）自动失效并重解析。
NSInteger wq_wallet_cache_count(void);   // 仍然有效的缓存条目数
void wq_wallet_cache_clear(void);        // 清空，下次强制走 tier1/tier2
// 预热：清缓存后完整解析一遍并写回，返回解析到的容器数。
// 批量部署时在首次联网心跳里跑一次，之后所有进程都走缓存。
NSInteger wq_wallet_cache_warm(void);

NS_ASSUME_NONNULL_END

#import <Foundation/Foundation.h>
#import <CoreTelephony/CTCarrier.h>
#import <CoreTelephony/CTTelephonyNetworkInfo.h>

// 可选配置文件: /var/mobile/Library/Preferences/com.tkshift.hook.plist
// 键: carrierName, iso, mcc, mnc, region, locale, language, timeZone, hideSim(bool)
// 没有配置文件时默认 US / T-Mobile / 310-260。

static NSDictionary *gCfg;

static NSDictionary *Cfg(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSDictionary *d = [NSDictionary dictionaryWithContentsOfFile:
            @"/var/mobile/Library/Preferences/com.tkshift.hook.plist"];
        gCfg = [d isKindOfClass:[NSDictionary class]] ? d : @{};
    });
    return gCfg;
}

static NSString *S(NSString *key, NSString *fallback) {
    id v = Cfg()[key];
    return [v isKindOfClass:[NSString class]] ? v : fallback;
}

static BOOL HideSim(void) {
    id v = Cfg()[@"hideSim"];
    return [v isKindOfClass:[NSNumber class]] ? [v boolValue] : NO;
}

%ctor {
    (void)Cfg();
    NSLog(@"[TKShiftHook] profile iso=%@ mcc=%@ mnc=%@ region=%@ locale=%@ hideSim=%d",
          S(@"iso", @"us"), S(@"mcc", @"310"), S(@"mnc", @"260"),
          S(@"region", @"US"), S(@"locale", @"en_US"), (int)HideSim());
}

// MARK: - SIM / 运营商

%hook CTCarrier
- (NSString *)carrierName       { return S(@"carrierName", @"T-Mobile"); }
- (NSString *)isoCountryCode    { return S(@"iso", @"us"); }
- (NSString *)mobileCountryCode { return S(@"mcc", @"310"); }
- (NSString *)mobileNetworkCode { return S(@"mnc", @"260"); }
- (BOOL)allowsVOIP              { return YES; }
%end

%hook CTTelephonyNetworkInfo
- (NSDictionary<NSString *, CTCarrier *> *)serviceSubscriberCellularProviders {
    if (HideSim()) { return @{}; }
    // key 是订阅槽标识；TikTok 多数只遍历 values
    return @{ @"0000000100000001": [[CTCarrier alloc] init] };
}
- (CTCarrier *)subscriberCellularProvider {
    if (HideSim()) { return nil; }
    return [[CTCarrier alloc] init];
}
- (NSString *)currentRadioAccessTechnology {
    if (HideSim()) { return nil; }
    return CTRadioAccessTechnologyLTE;
}
- (NSDictionary<NSString *, NSString *> *)serviceCurrentRadioAccessTechnology {
    if (HideSim()) { return @{}; }
    return @{ @"0000000100000001": CTRadioAccessTechnologyLTE };
}
%end

// MARK: - 地区 / 语言 / 时区

%hook NSLocale
+ (NSLocale *)currentLocale {
    return [NSLocale localeWithLocaleIdentifier:S(@"locale", @"en_US")];
}
+ (NSLocale *)autoupdatingCurrentLocale {
    return [NSLocale localeWithLocaleIdentifier:S(@"locale", @"en_US")];
}
+ (NSArray<NSString *> *)preferredLanguages {
    return @[S(@"locale", @"en_US")];
}
- (NSString *)countryCode {
    return S(@"region", @"US");
}
- (NSString *)languageCode {
    return S(@"language", @"en");
}
%end

%hook NSTimeZone
+ (NSTimeZone *)systemTimeZone {
    return [NSTimeZone timeZoneWithName:S(@"timeZone", @"America/New_York")];
}
+ (NSTimeZone *)localTimeZone {
    return [NSTimeZone timeZoneWithName:S(@"timeZone", @"America/New_York")];
}
%end

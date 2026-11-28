import { preferences } from '@kit.ArkData';
import { common } from '@kit.AbilityKit';
import {
  ClashConfig,
  DEFAULT_PROXY_SERVER_NAMESERVERS,
  defaultKeepAliveInterval,
  Dns,
  DnsEnhancedMode,
  HARMONY_FAKE_IP_FILTER_DEFAULTS,
  LogLevel,
  ProxyMode,
  Tun,
  TunStack
} from 'proxy_core';

export interface AppSettings {
  currentProfileId: string;
  themeId: string;
  themeMode: 'system' | 'light' | 'dark';
  pureBlack: boolean;
  proxiesViewMode: 'tab' | 'list';
  proxiesSort: 'default' | 'delay' | 'name';
  proxiesCompact: boolean;
  hideTimeoutProxies: boolean;
  onlyProxyTraffic: boolean;
  accessControlEnabled: boolean;
  accessControlMode: 'AcceptSelected' | 'RejectSelected';
  accessControlPackages: string[];
  testUrl: string;
  clashConfigJson: string;
  webdavUrl: string;
  webdavUsername: string;
  webdavPassword: string;
  webdavPath: string;
  lastBackupTime: number;
  lastSubscriptionRefreshTime: number;
  globalCustomRules: string[];
  powerProfileVersion?: number;
}

const PREFS_NAME: string = 'flclash_prefs';
const KEY_SETTINGS: string = 'app_settings_v1';

export class SettingsStore {
  private static cache: AppSettings = SettingsStore.createDefault();

  static createDefault(): AppSettings {
    const cfg = new ClashConfig('clash-verge/v2.5.1');
    cfg['mixed-port'] = 7890;
    cfg['allow-lan'] = true;
    cfg.ipv6 = false;
    cfg.mode = ProxyMode.Rule;
    cfg['log-level'] = LogLevel.Warning;
    cfg['unified-delay'] = true;
    cfg['tcp-concurrent'] = false;
    cfg.overrideDns = false;
    cfg.overrideSniffer = false;
    const tun = new Tun();
    tun.enable = true;
    tun['tun-ip'] = '172.19.0.1/30';
    tun.stack = TunStack.System;
    tun.mtu = 1400;
    cfg.tun = tun;
    const dns = new Dns();
    dns.enable = true;
    dns.ipv6 = false;
    dns['enhanced-mode'] = DnsEnhancedMode.FakeIp;
    cfg.dns = dns;

    return {
      currentProfileId: '',
      themeId: 'indigo',
      themeMode: 'system',
      pureBlack: false,
      proxiesViewMode: 'tab',
      proxiesSort: 'default',
      proxiesCompact: false,
      hideTimeoutProxies: false,
      onlyProxyTraffic: true,
      accessControlEnabled: false,
      accessControlMode: 'RejectSelected',
      accessControlPackages: [],
      testUrl: 'https://www.gstatic.com/generate_204',
      clashConfigJson: JSON.stringify(cfg),
      webdavUrl: '',
      webdavUsername: '',
      webdavPassword: '',
      webdavPath: 'FlClash/flclash-backup.json',
      lastBackupTime: 0,
      lastSubscriptionRefreshTime: 0,
      globalCustomRules: [],
      powerProfileVersion: 1
    };
  }

  static cached(): AppSettings {
    return SettingsStore.cache;
  }

  static async load(context: common.Context): Promise<AppSettings> {
    try {
      const store = await preferences.getPreferences(context, { name: PREFS_NAME });
      const raw = await store.get(KEY_SETTINGS, '') as string;
      if (raw && raw.length > 0) {
        const parsed = JSON.parse(raw) as Partial<AppSettings>;
        const defaults = SettingsStore.createDefault();
        SettingsStore.cache = {
          currentProfileId: parsed.currentProfileId ?? defaults.currentProfileId,
          themeId: parsed.themeId ?? defaults.themeId,
          themeMode: parsed.themeMode ?? defaults.themeMode,
          pureBlack: parsed.pureBlack ?? defaults.pureBlack,
          proxiesViewMode: parsed.proxiesViewMode ?? defaults.proxiesViewMode,
          proxiesSort: parsed.proxiesSort ?? defaults.proxiesSort,
          proxiesCompact: parsed.proxiesCompact ?? defaults.proxiesCompact,
          hideTimeoutProxies: parsed.hideTimeoutProxies ?? defaults.hideTimeoutProxies,
          onlyProxyTraffic: parsed.onlyProxyTraffic ?? defaults.onlyProxyTraffic,
          accessControlEnabled: parsed.accessControlEnabled ?? defaults.accessControlEnabled,
          accessControlMode: parsed.accessControlMode ?? defaults.accessControlMode,
          accessControlPackages: Array.isArray(parsed.accessControlPackages) ? parsed.accessControlPackages : [],
          testUrl: parsed.testUrl ?? defaults.testUrl,
          clashConfigJson: parsed.clashConfigJson ?? defaults.clashConfigJson,
          webdavUrl: parsed.webdavUrl ?? defaults.webdavUrl,
          webdavUsername: parsed.webdavUsername ?? defaults.webdavUsername,
          webdavPassword: parsed.webdavPassword ?? defaults.webdavPassword,
          webdavPath: parsed.webdavPath ?? defaults.webdavPath,
          lastBackupTime: parsed.lastBackupTime ?? defaults.lastBackupTime,
          lastSubscriptionRefreshTime: parsed.lastSubscriptionRefreshTime ?? defaults.lastSubscriptionRefreshTime,
          globalCustomRules: Array.isArray(parsed.globalCustomRules) ? parsed.globalCustomRules : [],
          powerProfileVersion: parsed.powerProfileVersion ?? 0
        };
        if ((SettingsStore.cache.powerProfileVersion ?? 0) < 1) {
          SettingsStore.migratePowerDefaults(SettingsStore.cache);
          await SettingsStore.save(context, SettingsStore.cache);
        }
        return SettingsStore.cache;
      }
    } catch (error) {
      const err = error as Error;
      console.warn(`SettingsStore.load fallback to defaults: ${err.message}`);
    }
    SettingsStore.cache = SettingsStore.createDefault();
    return SettingsStore.cache;
  }

  static async save(context: common.Context, next: AppSettings): Promise<void> {
    SettingsStore.cache = next;
    try {
      const store = await preferences.getPreferences(context, { name: PREFS_NAME });
      await store.put(KEY_SETTINGS, JSON.stringify(next));
      await store.flush();
    } catch (error) {
      const err = error as Error;
      console.error(`SettingsStore.save failed: ${err.message}`);
    }
  }

  static parseClashConfig(settings: AppSettings): ClashConfig {
    const base = new ClashConfig('clash-verge/v2.5.1');
    try {
      const parsed = JSON.parse(settings.clashConfigJson) as ClashConfig;
      base['mixed-port'] = parsed['mixed-port'] ?? 7890;
      base['socks-port'] = parsed['socks-port'];
      base['allow-lan'] = parsed['allow-lan'] ?? true;
      base.ipv6 = parsed.ipv6 ?? false;
      base.mode = parsed.mode ?? ProxyMode.Rule;
      base['log-level'] = parsed['log-level'] ?? LogLevel.Warning;
      base['unified-delay'] = parsed['unified-delay'] ?? true;
      base['tcp-concurrent'] = parsed['tcp-concurrent'] ?? false;
      base['geodata-mode'] = parsed['geodata-mode'];
      base['route-mode'] = parsed['route-mode'];
      base.overrideDns = parsed.overrideDns ?? false;
      base.overrideSniffer = parsed.overrideSniffer ?? false;
      base['only-proxy'] = settings.onlyProxyTraffic;
      base['keep-alive-interval'] = parsed['keep-alive-interval'] ?? defaultKeepAliveInterval;
      if (parsed.tun) {
        base.tun = parsed.tun;
      }
      if (!base.tun) {
        base.tun = new Tun();
      }
      base.tun.enable = true;
      if (!Array.isArray(base.tun['dns-hijack']) || base.tun['dns-hijack'].length === 0) {
        base.tun['dns-hijack'] = ['any:53', 'tcp://any:53'];
      }
      if (parsed.dns) {
        base.dns = parsed.dns;
        if (base.dns['fake-ip-ttl'] === undefined || base.dns['fake-ip-ttl'] <= 1) {
          base.dns['fake-ip-ttl'] = 300;
        }
        if (base.dns['fallback-lazy-query'] === undefined) {
          base.dns['fallback-lazy-query'] = true;
        }
        SettingsStore.mergeFakeIpFilter(base.dns);
      }
      if (parsed.sniffer) {
        base.sniffer = parsed.sniffer;
        if (!base.overrideSniffer) {
          base.sniffer.enable = false;
        }
      }
      if (Array.isArray(parsed['route-address'])) {
        base['route-address'] = parsed['route-address'];
      }
      return base;
    } catch (_) {
      base['only-proxy'] = settings.onlyProxyTraffic;
      return base;
    }
  }

  private static mergeFakeIpFilter(dns: Dns): void {
    if (dns['fake-ip-filter-mode'] === 'whitelist') {
      return;
    }
    const existing = Array.isArray(dns['fake-ip-filter']) ? dns['fake-ip-filter'].slice() : [];
    for (let i = 0; i < HARMONY_FAKE_IP_FILTER_DEFAULTS.length; i++) {
      const pattern = HARMONY_FAKE_IP_FILTER_DEFAULTS[i];
      if (!existing.includes(pattern)) {
        existing.push(pattern);
      }
    }
    dns['fake-ip-filter'] = existing;
  }

  private static migratePowerDefaults(settings: AppSettings): void {
    try {
      const cfg = SettingsStore.parseClashConfig(settings);
      if (cfg.tun && cfg.tun.stack === TunStack.Mixed) {
        cfg.tun.stack = TunStack.System;
      }
      if (cfg['log-level'] === LogLevel.Info) {
        cfg['log-level'] = LogLevel.Warning;
      }
      if ((cfg['keep-alive-interval'] ?? 0) <= 30) {
        cfg['keep-alive-interval'] = defaultKeepAliveInterval;
      }
      if (cfg.dns) {
        cfg.dns['fallback-lazy-query'] = true;
        SettingsStore.mergeFakeIpFilter(cfg.dns);
        if (
          Array.isArray(cfg.dns['proxy-server-nameserver']) &&
          cfg.dns['proxy-server-nameserver'].length === 4 &&
          cfg.dns['proxy-server-nameserver'].includes('https://cloudflare-dns.com/dns-query')
        ) {
          cfg.dns['proxy-server-nameserver'] = DEFAULT_PROXY_SERVER_NAMESERVERS.slice();
        }
      }
      if (cfg.sniffer && !cfg.overrideSniffer) {
        cfg.sniffer.enable = false;
      }
      settings.clashConfigJson = JSON.stringify(cfg);
    } catch (_) {
      // keep existing json if malformed
    }
    settings.powerProfileVersion = 1;
  }
}

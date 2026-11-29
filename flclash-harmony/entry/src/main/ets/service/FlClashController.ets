import { common, Want } from '@kit.AbilityKit';
import { power } from '@kit.BasicServicesKit';
import { vpnExtension } from '@kit.NetworkKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { util } from '@kit.ArkTS';
import { hilog } from '@kit.PerformanceAnalysisKit';
import {
  AccessControl,
  ClashConfig,
  ConfigExtendedParams,
  ConnectionInfo,
  countryNameToCode,
  countryToChinese,
  DiagLog,
  formatErrorMessage,
  getHome,
  getProfilePath,
  IpInfo,
  IpQualityInfo,
  LogInfo,
  Profile,
  ProfileRepo,
  ProfileType,
  Provider,
  ProxyGroup,
  ProxyMode,
  queryCurrentIpInfo,
  queryIpQuality,
  readFile,
  readText,
  SocketProxyService,
  UpdateConfigParams,
  VpnRawOptions,
  writeFile,
  YamlUtils
} from 'proxy_core';
import { AppSettings, SettingsStore } from './SettingsStore';
import { ThemeService } from './ThemeService';
import { BackgroundKeepAlive } from './BackgroundKeepAlive';
import { WidgetSyncService } from './WidgetSyncService';

const DOMAIN: number = 0x0000;
const TAG: string = 'FlClash.Core';

export interface TrafficPoint {
  up: number;
  down: number;
}

interface ParsedSubInput {
  url: string;
  name: string;
}

export interface BackupProfileItem {
  id: string;
  name: string;
  type: ProfileType;
  url: string;
  flag: string;
  customUA: string;
  overrideMode: 'rule' | 'script';
  customRules: string[];
  yamlOverride?: string;
  fixTlsFingerprint?: boolean;
  autoUpdate: boolean;
  lastUpdateDate: number;
  autoUpdateDuration: number;
  proxySelected: Record<string, string>;
  yamlContent: string;
}

export interface BackupPayload {
  version: number;
  app: string;
  exportedAt: number;
  settings: AppSettings;
  profiles: BackupProfileItem[];
}

export interface BackupRestoreSummary {
  profileCount: number;
  restoredActiveId: string;
}

export class FlClashController {
  private static instance: FlClashController | undefined = undefined;

  private context: common.Context | undefined = undefined;
  private profileRepo: ProfileRepo = new ProfileRepo();
  private socketProxy: SocketProxyService = new SocketProxyService();
  private tickerId: number = -1;
  private initialized: boolean = false;
  private bootstrapPromise: Promise<void> | undefined = undefined;
  private ensureReadyPromise: Promise<boolean> | undefined = undefined;
  private vpnReconcilePromise: Promise<void> | undefined = undefined;
  private vpnOpInFlight: boolean = false;
  private recovering: boolean = false;
  private ipCheckInFlight: boolean = false;
  private ipRefreshTimerId: number = -1;
  private autoUpdateTimerId: number = -1;
  private trafficPoints: TrafficPoint[] = [];
  private logStopper: (() => void) | undefined = undefined;
  private isForeground: boolean = true;
  private isDashboardActive: boolean = true;
  private metricsTickCount: number = 0;
  private vpnStartWallMs: number = 0;
  private autoUpdateInFlight: boolean = false;
  private lastAutoUpdateCheckMs: number = 0;

  static get(): FlClashController {
    if (!FlClashController.instance) {
      FlClashController.instance = new FlClashController();
    }
    return FlClashController.instance;
  }

  private constructor() {}

  async bootstrap(context: common.Context): Promise<void> {
    if (this.initialized) {
      return;
    }
    if (this.bootstrapPromise) {
      return await this.bootstrapPromise;
    }
    this.bootstrapPromise = this.doBootstrap(context);
    try {
      await this.bootstrapPromise;
    } finally {
      this.bootstrapPromise = undefined;
    }
  }

  private async doBootstrap(context: common.Context): Promise<void> {
    this.context = context;
    const settings = await SettingsStore.load(context);
    const systemDark = AppStorage.get<boolean>('systemDark') ?? false;
    const isDark = ThemeService.resolveDark(settings.themeMode, systemDark);
    AppStorage.setOrCreate('isDark', isDark);
    AppStorage.setOrCreate('themeId', settings.themeId);
    AppStorage.setOrCreate('themeMode', settings.themeMode);
    AppStorage.setOrCreate('pureBlack', settings.pureBlack);
    ThemeService.applySystemBars(context, ThemeService.getPalette(settings.themeId, isDark, settings.pureBlack), isDark).catch(() => {});
    AppStorage.setOrCreate('appForeground', true);
    AppStorage.setOrCreate('vpnRunning', false);
    AppStorage.setOrCreate('vpnBusy', false);
    AppStorage.setOrCreate('vpnDurationSec', 0);
    AppStorage.setOrCreate('speedUp', 0);
    AppStorage.setOrCreate('speedDown', 0);
    AppStorage.setOrCreate('totalUp', 0);
    AppStorage.setOrCreate('totalDown', 0);
    AppStorage.setOrCreate('connectionCount', 0);
    AppStorage.setOrCreate('outboundIp', '--');
    AppStorage.setOrCreate('outboundCountry', '');
    AppStorage.setOrCreate('outboundCountryCode', '');
    AppStorage.setOrCreate('outboundRegion', '');
    AppStorage.setOrCreate('outboundIsp', '');
    AppStorage.setOrCreate('outboundIpType', '');
    AppStorage.setOrCreate('outboundTrustScore', -1);
    AppStorage.setOrCreate('ipChecking', false);
    AppStorage.setOrCreate('ipError', false);
    AppStorage.setOrCreate('hideIp', false);
    AppStorage.setOrCreate('currentMode', SettingsStore.parseClashConfig(settings).mode ?? ProxyMode.Rule);
    AppStorage.setOrCreate('profilesRevision', 0);
    AppStorage.setOrCreate('proxiesRevision', 0);
    AppStorage.setOrCreate('trafficRevision', 0);
    AppStorage.setOrCreate('proxiesCompact', settings.proxiesCompact);
    AppStorage.setOrCreate('proxyDelayMap', {} as Record<string, number>);
    AppStorage.setOrCreate('proxyDelaysRev', 0);
    AppStorage.setOrCreate('proxySelectedMap', {} as Record<string, string>);
    AppStorage.setOrCreate('proxySelectedRev', 0);
    AppStorage.setOrCreate('activeProxyGroupName', '');
    AppStorage.setOrCreate('activeProfileUpdatedAt', 0);
    AppStorage.setOrCreate('activeProfileIsUrl', false);
    AppStorage.setOrCreate('lastSubscriptionRefreshTime', settings.lastSubscriptionRefreshTime);
    AppStorage.setOrCreate('coreVersion', 'mihomo');

    await this.profileRepo.init(context);
    this.socketProxy.init(context);
    this.socketProxy.onConnectionRefused = () => {
      this.handleConnectionRefused();
    };
    await this.initGeoFiles(context);

    const profiles = await this.profileRepo.queryAll();
    if (settings.currentProfileId.length === 0 && profiles.length > 0) {
      settings.currentProfileId = profiles[0].id;
      await SettingsStore.save(context, settings);
    }
    this.syncActiveProfileName(profiles, settings.currentProfileId);

    this.initialized = true;
    DiagLog.trimIfNeeded(context);

    const extReady = await this.ensureVpnExtensionReady(false);
    const tunnelActive = extReady ? await this.socketProxy.queryTunnelState() : false;
    DiagLog.record(context, 'UI', 'bootstrap', `ext=${extReady} tun=${tunnelActive} ${this.diagSummary()}`);

    if (tunnelActive) {
      AppStorage.setOrCreate('vpnRunning', true);
      const startMs = await this.socketProxy.queryVpnStartTime();
      this.vpnStartWallMs = startMs > 0 ? startMs : Date.now();
      AppStorage.setOrCreate('vpnDurationSec', Math.max(0, Math.floor((Date.now() - this.vpnStartWallMs) / 1000)));
      BackgroundKeepAlive.start().catch(() => {});
      if (this.isForeground && this.isDashboardActive) {
        this.startTicker();
      }
    } else if (extReady) {
      await this.loadActiveProfile(false);
    }

    await this.refreshProxyGroups();
    this.refreshIpInfo(false).catch(() => {});
    try {
      const ver = await this.socketProxy.getVersion();
      if (ver && ver.length > 0) {
        AppStorage.setOrCreate('coreVersion', ver);
      }
    } catch (_) {
      // ignore if core version RPC unsupported
    }
    this.syncWidget(true);
    this.consumePendingWidgetAction().catch(() => {});
    if (this.autoUpdateTimerId >= 0) {
      clearTimeout(this.autoUpdateTimerId);
    }
    this.autoUpdateTimerId = setTimeout(() => {
      this.autoUpdateTimerId = -1;
      this.checkAutoUpdateProfiles().catch(() => {});
    }, 4500);
  }

  dispose(): void {
    this.stopTicker();
    if (this.ipRefreshTimerId >= 0) {
      clearTimeout(this.ipRefreshTimerId);
      this.ipRefreshTimerId = -1;
    }
    if (this.autoUpdateTimerId >= 0) {
      clearTimeout(this.autoUpdateTimerId);
      this.autoUpdateTimerId = -1;
    }
    if (this.logStopper) {
      try {
        this.logStopper();
      } catch (_) {}
      this.logStopper = undefined;
    }
  }

  private effectiveCustomRules(profile?: Profile): string[] {
    const globalRules = SettingsStore.cached().globalCustomRules ?? [];
    const localRules = profile && Array.isArray(profile.customRules) ? profile.customRules : [];
    const merged: string[] = [];
    for (let i = 0; i < globalRules.length; i++) {
      const r = globalRules[i].trim();
      if (r.length > 0 && !merged.includes(r)) {
        merged.push(r);
      }
    }
    for (let i = 0; i < localRules.length; i++) {
      const r = localRules[i].trim();
      if (r.length > 0 && !merged.includes(r)) {
        merged.push(r);
      }
    }
    return merged;
  }

  syncWidget(persist: boolean = true): void {
    if (!this.context) {
      return;
    }
    WidgetSyncService.syncForms(this.context, persist).catch(() => {});
  }

  async consumePendingWidgetAction(): Promise<void> {
    if (!this.initialized) {
      return;
    }
    const action = AppStorage.get<string>('pendingWidgetAction') ?? '';
    if (action.length === 0) {
      return;
    }
    AppStorage.setOrCreate('pendingWidgetAction', '');
    if (action === 'toggleVpn') {
      try {
        await this.toggleVpn();
      } catch (error) {
        hilog.warn(DOMAIN, TAG, 'widget toggleVpn skipped: %{public}s', formatErrorMessage(error as Object, ''));
      }
    }
  }

  private async initGeoFiles(context: common.Context): Promise<void> {
    const home = await getHome(context);
    const files: string[] = ['geoip.metadb', 'GeoIP.dat', 'GeoSite.dat', 'ASN.mmdb'];
    for (let i = 0; i < files.length; i++) {
      const fileName = files[i];
      const destPath = `${home}/${fileName}`;
      const srcPath = `${context.resourceDir}/${fileName}`;
      try {
        if (!await fs.access(destPath, fs.AccessModeType.EXIST) && await fs.access(srcPath, fs.AccessModeType.EXIST)) {
          await fs.copyFile(srcPath, destPath);
        }
      } catch (error) {
        const msg = formatErrorMessage(error as Object, '拷贝 Geo 文件失败');
        hilog.warn(DOMAIN, TAG, 'initGeoFiles skip %{public}s: %{public}s', fileName, msg);
      }
    }
  }

  private syncActiveProfileName(profiles: Profile[], currentId: string): void {
    let activeName = '';
    let activeUpdatedAt = 0;
    let activeIsUrl = false;
    let latestUrlUpdatedAt = 0;
    for (let i = 0; i < profiles.length; i++) {
      const p = profiles[i];
      if (p.id === currentId) {
        activeName = p.name ?? '未命名配置';
        activeUpdatedAt = p.lastUpdateDate ?? 0;
        activeIsUrl = p.type === ProfileType.Url;
      }
      if (p.type === ProfileType.Url && (p.lastUpdateDate ?? 0) > latestUrlUpdatedAt) {
        latestUrlUpdatedAt = p.lastUpdateDate;
      }
    }
    AppStorage.setOrCreate('activeProfileId', currentId);
    AppStorage.setOrCreate('activeProfileName', activeName);
    AppStorage.setOrCreate('activeProfileUpdatedAt', activeUpdatedAt);
    AppStorage.setOrCreate('activeProfileIsUrl', activeIsUrl);
    const savedRefresh = SettingsStore.cached().lastSubscriptionRefreshTime;
    const effectiveRefresh = savedRefresh > 0 ? savedRefresh : (latestUrlUpdatedAt > 0 ? latestUrlUpdatedAt : activeUpdatedAt);
    if (effectiveRefresh > 0) {
      AppStorage.setOrCreate('lastSubscriptionRefreshTime', effectiveRefresh);
    }
  }

  private async recordSubscriptionRefreshTime(ts: number): Promise<void> {
    const safeTs = ts > 0 ? ts : Date.now();
    AppStorage.setOrCreate('lastSubscriptionRefreshTime', safeTs);
    if (!this.context) {
      return;
    }
    const settings = SettingsStore.cached();
    settings.lastSubscriptionRefreshTime = safeTs;
    await SettingsStore.save(this.context, settings);
  }

  private diagSummary(): string {
    const settings = SettingsStore.cached();
    const cfg = SettingsStore.parseClashConfig(settings);
    const stack = cfg.tun?.stack ?? 'unknown';
    const mode = cfg.mode ?? ProxyMode.Rule;
    const groups = this.getCachedProxyGroups();
    const mainGroup = groups.length > 0 ? `${groups[0].name}=${groups[0].now}` : 'group=none';
    return `stack=${stack} dnsOv=${cfg.overrideDns} sniffOv=${cfg.overrideSniffer} mode=${mode} ${mainGroup}`;
  }

  private async handleConnectionRefused(): Promise<void> {
    if (this.recovering || !this.context) {
      return;
    }
    this.recovering = true;
    try {
      const uiThinksRunning = AppStorage.get<boolean>('vpnRunning') ?? false;
      DiagLog.record(this.context, 'UI', 'conn_refused', `vpnRunning=${uiThinksRunning}`);
      if (uiThinksRunning) {
        await this.reconcileVpnState('conn_refused');
      } else {
        const ready = await this.ensureVpnExtensionReady(false);
        if (ready) {
          await this.loadActiveProfile(false);
        }
      }
    } finally {
      this.recovering = false;
    }
  }

  private async reconcileVpnState(reason: string): Promise<void> {
    if (!this.context || this.vpnOpInFlight) {
      return;
    }
    if (this.vpnReconcilePromise) {
      return await this.vpnReconcilePromise;
    }
    const task = this.doReconcileVpnState(reason);
    this.vpnReconcilePromise = task;
    try {
      await task;
    } finally {
      this.vpnReconcilePromise = undefined;
    }
  }

  private async doReconcileVpnState(reason: string): Promise<void> {
    if (!this.context || !(AppStorage.get<boolean>('vpnRunning') ?? false)) {
      return;
    }
    let ready = await this.ensureVpnExtensionReady(false);
    const tunnelAlive = ready ? await this.socketProxy.queryTunnelState() : false;
    if (tunnelAlive) {
      return;
    }
    if (ready && !await this.socketProxy.isSocketReady()) {
      ready = false;
    }
    DiagLog.record(this.context, 'UI', 'tunnel_lost', `reason=${reason} extReady=${ready} ${this.diagSummary()}`);
    if (this.vpnOpInFlight) {
      return;
    }
    this.vpnOpInFlight = true;
    AppStorage.setOrCreate('vpnBusy', true);
    try {
      if (!ready) {
        ready = await this.ensureVpnExtensionReady(true);
      }
      if (!ready) {
        throw new Error('VPN 扩展拉起失败');
      }
      await this.loadActiveProfile(false);
      await this.pushVpnOptions();
      let ok = await this.socketProxy.startClash();
      if (!ok) {
        ok = await this.socketProxy.startClash();
      }
      if (!ok) {
        throw new Error('VPN 隧道恢复失败');
      }
      const startMs = await this.socketProxy.queryVpnStartTime();
      this.vpnStartWallMs = startMs > 0 ? startMs : Date.now();
      BackgroundKeepAlive.start().catch(() => {});
      DiagLog.record(this.context, 'UI', 'tunnel_recovered', `reason=${reason}`);
      this.syncWidget(true);
      this.refreshProxyGroups().catch(() => {});
      this.scheduleIpRefresh(1000, true);
    } catch (err) {
      const msg = formatErrorMessage(err as Object, '恢复失败');
      AppStorage.setOrCreate('vpnRunning', false);
      this.stopTicker();
      await BackgroundKeepAlive.stop();
      this.vpnStartWallMs = 0;
      AppStorage.setOrCreate('vpnDurationSec', 0);
      this.syncWidget(true);
      DiagLog.record(this.context, 'UI', 'tunnel_recover_fail', `reason=${reason} err=${msg}`);
    } finally {
      this.vpnOpInFlight = false;
      AppStorage.setOrCreate('vpnBusy', false);
    }
  }

  async ensureVpnExtensionReady(restart: boolean): Promise<boolean> {
    if (!this.context) {
      return false;
    }
    if (!restart && await this.socketProxy.isSocketReady()) {
      return true;
    }
    if (!restart && this.ensureReadyPromise) {
      return await this.ensureReadyPromise;
    }
    const task = this.doEnsureVpnExtensionReady(restart);
    if (!restart) {
      this.ensureReadyPromise = task;
    }
    try {
      return await task;
    } finally {
      if (!restart) {
        this.ensureReadyPromise = undefined;
      }
    }
  }

  private async doEnsureVpnExtensionReady(restart: boolean): Promise<boolean> {
    if (!this.context) {
      return false;
    }
    const requestId = Date.now();
    const vpnWant: Want = {
      deviceId: '',
      bundleName: this.context.applicationInfo.name,
      abilityName: 'ClashVpnAbility',
      parameters: {
        requestId: requestId
      }
    };
    if (restart) {
      try {
        await vpnExtension.stopVpnExtensionAbility(vpnWant);
      } catch (_) {
        // ignore if not started
      }
    }
    try {
      await vpnExtension.startVpnExtensionAbility(vpnWant);
    } catch (error) {
      const msg = formatErrorMessage(error as Object, '启动 VPN 扩展失败');
      hilog.error(DOMAIN, TAG, 'startVpnExtensionAbility error: %{public}s', msg);
    }
    for (let i = 0; i < 16; i++) {
      await this.sleep(250);
      if (await this.socketProxy.isSocketReady()) {
        return true;
      }
    }
    hilog.error(DOMAIN, TAG, 'ensureVpnExtensionReady timed out (restart=%{public}s)', String(restart));
    return false;
  }

  private sleep(ms: number): Promise<void> {
    return new Promise<void>((resolve) => {
      setTimeout(resolve, ms);
    });
  }

  async toggleVpn(): Promise<void> {
    if (this.vpnOpInFlight) {
      return;
    }
    const running = AppStorage.get<boolean>('vpnRunning') ?? false;
    if (running) {
      await this.stopVpn();
    } else {
      await this.startVpn();
    }
  }

  async startVpn(): Promise<boolean> {
    if (!this.context || this.vpnOpInFlight) {
      return false;
    }
    const settings = SettingsStore.cached();
    if (settings.currentProfileId.length === 0) {
      throw new Error('请先在“配置”页添加并激活一个订阅');
    }
    this.vpnOpInFlight = true;
    AppStorage.setOrCreate('vpnBusy', true);
    try {
      const ready = await this.ensureVpnExtensionReady(false);
      if (!ready) {
        throw new Error('VPN 后台扩展启动失败');
      }
      await this.loadActiveProfile(false);
      await this.pushVpnOptions();
      let ok = await this.socketProxy.startClash();
      if (!ok) {
        ok = await this.socketProxy.startClash();
      }
      if (!ok) {
        throw new Error('VPN 隧道拉起失败，请确认已授权 VPN 权限');
      }
      AppStorage.setOrCreate('vpnRunning', true);
      AppStorage.setOrCreate('vpnDurationSec', 0);
      this.vpnStartWallMs = Date.now();
      AppStorage.setOrCreate('outboundIpType', '');
      AppStorage.setOrCreate('outboundTrustScore', -1);
      AppStorage.setOrCreate('ipError', false);
      this.trafficPoints = [];
      this.metricsTickCount = 0;
      BackgroundKeepAlive.start().catch(() => {});
      DiagLog.record(this.context, 'UI', 'startVpn', this.diagSummary());
      if (this.isForeground && this.isDashboardActive) {
        this.startTicker();
      }
      this.syncWidget(true);
      this.refreshProxyGroups().catch(() => {});
      this.scheduleIpRefresh(1500, true);
      return true;
    } finally {
      this.vpnOpInFlight = false;
      AppStorage.setOrCreate('vpnBusy', false);
    }
  }

  async stopVpn(): Promise<void> {
    if (this.vpnOpInFlight) {
      return;
    }
    this.vpnOpInFlight = true;
    AppStorage.setOrCreate('vpnBusy', true);
    try {
      this.stopTicker();
      try {
        await this.socketProxy.stopClash();
      } catch (_) {
        // ignore if already stopped
      }
      await BackgroundKeepAlive.stop();
      DiagLog.record(this.context, 'UI', 'stopVpn', 'user_stop');
      this.metricsTickCount = 0;
      AppStorage.setOrCreate('vpnRunning', false);
      AppStorage.setOrCreate('speedUp', 0);
      AppStorage.setOrCreate('speedDown', 0);
      AppStorage.setOrCreate('vpnDurationSec', 0);
      this.vpnStartWallMs = 0;
      AppStorage.setOrCreate('connectionCount', 0);
      AppStorage.setOrCreate('outboundIp', '--');
      AppStorage.setOrCreate('outboundCountry', '');
      AppStorage.setOrCreate('outboundCountryCode', '');
      AppStorage.setOrCreate('outboundRegion', '');
      AppStorage.setOrCreate('outboundIsp', '');
      AppStorage.setOrCreate('outboundIpType', '');
      AppStorage.setOrCreate('outboundTrustScore', -1);
      AppStorage.setOrCreate('ipError', false);
      this.trafficPoints = [];
      AppStorage.setOrCreate('trafficRevision', Date.now());
      this.syncWidget(true);
      this.scheduleIpRefresh(500, true);
    } finally {
      this.vpnOpInFlight = false;
      AppStorage.setOrCreate('vpnBusy', false);
    }
  }

  async restartVpnIfRunning(): Promise<void> {
    const running = AppStorage.get<boolean>('vpnRunning') ?? false;
    if (!running) {
      await this.loadActiveProfile(true);
      return;
    }
    await this.stopVpn();
    await this.startVpn();
  }

  private scheduleIpRefresh(delayMs: number, flush: boolean): void {
    if (this.ipRefreshTimerId >= 0) {
      clearTimeout(this.ipRefreshTimerId);
      this.ipRefreshTimerId = -1;
    }
    this.ipRefreshTimerId = setTimeout(() => {
      this.ipRefreshTimerId = -1;
      this.refreshIpInfo(flush).catch(() => {});
    }, delayMs);
  }

  setAppForeground(foreground: boolean): void {
    if (this.isForeground === foreground) {
      return;
    }
    this.isForeground = foreground;
    AppStorage.setOrCreate('appForeground', foreground);
    const running = AppStorage.get<boolean>('vpnRunning') ?? false;
    if (!foreground) {
      this.stopTicker();
      if (running) {
        this.syncWidget(false);
      }
      return;
    }
    if (running) {
      if (this.vpnStartWallMs > 0) {
        const elapsed = Math.max(0, Math.floor((Date.now() - this.vpnStartWallMs) / 1000));
        AppStorage.setOrCreate('vpnDurationSec', elapsed);
      }
      if (this.isDashboardActive) {
        this.tickMetrics().catch(() => {});
        this.startTicker();
      }
      this.reconcileVpnState('foreground').catch(() => {});
    }
    this.checkAutoUpdateProfiles().catch(() => {});
  }

  setDashboardActive(active: boolean): void {
    if (this.isDashboardActive === active) {
      return;
    }
    this.isDashboardActive = active;
    const running = AppStorage.get<boolean>('vpnRunning') ?? false;
    if (!active) {
      this.stopTicker();
      return;
    }
    if (running && this.isForeground) {
      this.tickMetrics().catch(() => {});
      this.startTicker();
    }
  }

  private resolveMetricsIntervalMs(): number {
    try {
      const mode = power.getPowerMode();
      if (
        mode === power.DevicePowerMode.MODE_POWER_SAVE ||
        mode === power.DevicePowerMode.MODE_EXTREME_POWER_SAVE
      ) {
        return 3500;
      }
    } catch (_) {
      // fallback to normal interval
    }
    return 2000;
  }

  private startTicker(): void {
    if (!this.isForeground || !this.isDashboardActive) {
      return;
    }
    this.stopTicker();
    const intervalMs = this.resolveMetricsIntervalMs();
    this.tickerId = setInterval(() => {
      this.tickMetrics();
    }, intervalMs);
  }

  private stopTicker(): void {
    if (this.tickerId >= 0) {
      clearInterval(this.tickerId);
      this.tickerId = -1;
    }
  }

  private async tickMetrics(): Promise<void> {
    const running = AppStorage.get<boolean>('vpnRunning') ?? false;
    if (!running || !this.isForeground || !this.isDashboardActive) {
      return;
    }
    let currentSec = 0;
    if (this.vpnStartWallMs > 0) {
      currentSec = Math.max(0, Math.floor((Date.now() - this.vpnStartWallMs) / 1000));
    } else {
      currentSec = (AppStorage.get<number>('vpnDurationSec') ?? 0) + 2;
    }
    AppStorage.setOrCreate('vpnDurationSec', currentSec);
    const includeConns = this.metricsTickCount % 5 === 0;
    this.metricsTickCount++;
    try {
      const snapshot = await this.socketProxy.queryMetricsSnapshot(includeConns);
      AppStorage.setOrCreate('speedUp', snapshot.up);
      AppStorage.setOrCreate('speedDown', snapshot.down);
      AppStorage.setOrCreate('totalUp', snapshot.totalUp);
      AppStorage.setOrCreate('totalDown', snapshot.totalDown);
      this.trafficPoints.push({ up: snapshot.up, down: snapshot.down });
      if (this.trafficPoints.length > 30) {
        this.trafficPoints.shift();
      }
      AppStorage.setOrCreate('trafficRevision', Date.now());
      if (snapshot.connectionCount !== undefined) {
        AppStorage.setOrCreate('connectionCount', snapshot.connectionCount);
      }
      if (snapshot.tunnelRunning === false && (AppStorage.get<boolean>('vpnRunning') ?? false)) {
        this.reconcileVpnState('metrics_mismatch').catch(() => {});
      }
    } catch (_) {
      // ignore transient socket errors during shutdown
    }
  }

  getTrafficHistory(): TrafficPoint[] {
    return this.trafficPoints.slice();
  }

  async refreshIpInfo(flush: boolean = false): Promise<IpInfo | undefined> {
    if (this.ipCheckInFlight) {
      return undefined;
    }
    this.ipCheckInFlight = true;
    AppStorage.setOrCreate('ipChecking', true);
    AppStorage.setOrCreate('ipError', false);
    try {
      const clashCfg = SettingsStore.parseClashConfig(SettingsStore.cached());
      const vpnRunning = AppStorage.get<boolean>('vpnRunning') ?? false;
      const preferProxyExit = vpnRunning;
      let info: IpInfo | null = null;
      const socketReady = await this.socketProxy.isSocketReady();
      if (socketReady && (flush || preferProxyExit)) {
        info = await this.socketProxy.checkIpInfo(preferProxyExit ? false : clashCfg.ipv6, preferProxyExit);
      } else {
        const direct = await queryCurrentIpInfo(preferProxyExit ? false : clashCfg.ipv6, preferProxyExit);
        if (direct) {
          const item = new IpInfo();
          item.ip = direct.ip;
          item.country = direct.country;
          item.countryCode = direct.countryCode;
          item.region = direct.region;
          item.isp = direct.isp;
          item.ipv6 = direct.ipv6;
          info = item;
        }
      }

      if (!info || !info.ip || info.ip === 'Unknown' || info.ip === '--') {
        AppStorage.setOrCreate('ipError', true);
        AppStorage.setOrCreate('outboundIp', '--');
        AppStorage.setOrCreate('outboundCountry', '');
        AppStorage.setOrCreate('outboundCountryCode', '');
        AppStorage.setOrCreate('outboundRegion', '');
        AppStorage.setOrCreate('outboundIsp', '');
        AppStorage.setOrCreate('outboundIpType', '');
        AppStorage.setOrCreate('outboundTrustScore', -1);
        hilog.warn(DOMAIN, TAG, 'refreshIpInfo failed: no IP resolved');
        DiagLog.record(this.context, 'UI', 'ip_fail', `proxy=${vpnRunning} ${this.diagSummary()}`);
        return undefined;
      }

      const rawCountry = info.country ?? '';
      const rawCode = info.countryCode ?? '';
      const code = rawCode.length === 2 ? rawCode.toUpperCase() : countryNameToCode(rawCountry);
      const zhCountry = countryToChinese(rawCountry || code);
      AppStorage.setOrCreate('outboundIp', info.ip);
      AppStorage.setOrCreate('outboundCountry', zhCountry);
      AppStorage.setOrCreate('outboundCountryCode', code);
      AppStorage.setOrCreate('outboundRegion', info.region ?? '');
      AppStorage.setOrCreate('outboundIsp', info.isp ?? '');
      AppStorage.setOrCreate('outboundIpType', '');
      AppStorage.setOrCreate('outboundTrustScore', -1);
      AppStorage.setOrCreate('ipError', false);
      hilog.warn(DOMAIN, TAG, 'refreshIpInfo OK proxy=%{public}s ip=%{public}s country=%{public}s code=%{public}s',
        String(vpnRunning), info.ip, zhCountry, code);
      DiagLog.record(this.context, 'UI', 'ip_ok', `proxy=${vpnRunning} ip=${info.ip} cc=${code} ${this.diagSummary()}`);

      const resolvedIp = info.ip;
      queryIpQuality(resolvedIp, clashCfg.ipv6).then((quality: IpQualityInfo | null) => {
        if (!quality || AppStorage.get<string>('outboundIp') !== resolvedIp) {
          return;
        }
        let typeLabel = '';
        if (quality.isResidential) {
          typeLabel = '住宅家宽';
        } else if (quality.isMobile) {
          typeLabel = '移动网络';
        } else if (quality.isDatacenter) {
          typeLabel = '机房 IP';
        } else if (quality.companyType === 'business') {
          typeLabel = '商业宽带';
        } else if (quality.companyType === 'isp') {
          typeLabel = '运营商 IP';
        }
        if (typeLabel.length > 0) {
          AppStorage.setOrCreate('outboundIpType', typeLabel);
        }
        if (quality.trustScore >= 0) {
          AppStorage.setOrCreate('outboundTrustScore', Math.round(quality.trustScore));
        }
        const curIsp = AppStorage.get<string>('outboundIsp') ?? '';
        if (curIsp.length === 0) {
          const asnPart = quality.asn > 0 ? `AS${quality.asn} ` : '';
          const orgPart = quality.asOrganization || quality.companyName;
          if (orgPart.length > 0) {
            AppStorage.setOrCreate('outboundIsp', `${asnPart}${orgPart}`.trim());
          }
        }
        const curRegion = AppStorage.get<string>('outboundRegion') ?? '';
        if (curRegion.length === 0) {
          const parts: string[] = [];
          if (quality.region && quality.region.length > 0) parts.push(quality.region);
          if (quality.city && quality.city.length > 0 && quality.city !== quality.region) parts.push(quality.city);
          if (parts.length > 0) {
            AppStorage.setOrCreate('outboundRegion', parts.join(' · '));
          }
        }
      }).catch(() => {});

      return info;
    } catch (error) {
      const msg = formatErrorMessage(error as Object, 'IP 检测异常');
      hilog.warn(DOMAIN, TAG, 'refreshIpInfo exception: %{public}s', msg);
      AppStorage.setOrCreate('ipError', true);
      return undefined;
    } finally {
      this.ipCheckInFlight = false;
      AppStorage.setOrCreate('ipChecking', false);
    }
  }

  async loadActiveProfile(patch: boolean): Promise<void> {
    if (!this.context) {
      return;
    }
    const settings = SettingsStore.cached();
    if (settings.currentProfileId.length === 0) {
      return;
    }
    if (!await this.socketProxy.isSocketReady()) {
      return;
    }
    const profile = await this.profileRepo.query(settings.currentProfileId);
    if (profile) {
      profile.loadContext(this.context);
      await profile.ensureProvidersLazy();
    }
    const clashConfig = SettingsStore.parseClashConfig(settings);
    const selectedMap: Record<string, string> = profile ? profile.getSelectedMap() : {};
    const extParams: ConfigExtendedParams = {
      'is-patch': patch,
      'is-compatible': true,
      'selected-map': selectedMap,
      'override-dns': clashConfig.overrideDns,
      'test-url': settings.testUrl
    };
    const updateParams: UpdateConfigParams = {
      'profile-id': settings.currentProfileId,
      config: clashConfig,
      params: extParams
    };
    const errMsg = await this.socketProxy.loadConfig(updateParams);
    if (errMsg && errMsg.length > 0) {
      throw new Error(errMsg);
    }
    AppStorage.setOrCreate('currentMode', clashConfig.mode ?? ProxyMode.Rule);
  }

  async pushVpnOptions(): Promise<void> {
    if (!this.context) {
      return;
    }
    const settings = SettingsStore.cached();
    const clashConfig = SettingsStore.parseClashConfig(settings);
    const selfPkg = this.context.applicationInfo.name;
    let acceptList: string[] = [];
    let rejectList: string[] = [];
    let acMode: string = 'RejectSelected';

    if (settings.accessControlEnabled) {
      acMode = settings.accessControlMode;
      if (acMode === 'AcceptSelected') {
        acceptList = settings.accessControlPackages.slice();
        if (!acceptList.includes(selfPkg)) {
          acceptList.push(selfPkg);
        }
      } else {
        rejectList = settings.accessControlPackages.filter((pkg: string) => pkg !== selfPkg);
      }
    }

    const ac: AccessControl = {
      mode: acMode,
      acceptList: acceptList,
      rejectList: rejectList
    };
    const options: VpnRawOptions = {
      tunIp: clashConfig.tun?.['tun-ip'] ?? '172.19.0.1/30',
      ipv6: clashConfig.ipv6 ?? false,
      routeAddress: clashConfig['route-address'] ?? [],
      mtu: clashConfig.tun?.mtu ?? 1400,
      accessControl: ac
    };
    await this.socketProxy.setOptionStates(options);
  }

  async setOutboundMode(mode: ProxyMode): Promise<void> {
    if (!this.context) {
      return;
    }
    const settings = SettingsStore.cached();
    const clashConfig = SettingsStore.parseClashConfig(settings);
    clashConfig.mode = mode;
    settings.clashConfigJson = JSON.stringify(clashConfig);
    await SettingsStore.save(this.context, settings);
    AppStorage.setOrCreate('currentMode', mode);
    DiagLog.record(this.context, 'UI', 'set_mode', `mode=${mode}`);
    this.syncWidget(true);
    if (await this.socketProxy.isSocketReady()) {
      await this.loadActiveProfile(true);
      await this.refreshProxyGroups();
    }
    if (AppStorage.get<boolean>('vpnRunning') ?? false) {
      this.scheduleIpRefresh(400, true);
    }
  }

  async refreshProxyGroups(autoRecover: boolean = false): Promise<ProxyGroup[]> {
    let ready = await this.socketProxy.isSocketReady();
    if (!ready && autoRecover) {
      ready = await this.ensureVpnExtensionReady(false);
    }
    if (!ready) {
      if (autoRecover) {
        throw new Error('代理核心未就绪，请重试');
      }
      AppStorage.setOrCreate('proxiesRevision', Date.now());
      return [];
    }
    const settings = SettingsStore.cached();
    const mode = SettingsStore.parseClashConfig(settings).mode ?? ProxyMode.Rule;
    try {
      let groups = await this.socketProxy.queryProxyGroups(mode);
      if (groups.length === 0 && autoRecover && settings.currentProfileId.length > 0) {
        await this.loadActiveProfile(false);
        groups = await this.socketProxy.queryProxyGroups(mode);
      }
      const selMap: Record<string, string> = {};
      for (let i = 0; i < groups.length; i++) {
        selMap[groups[i].name] = groups[i].now ?? '';
      }
      AppStorage.setOrCreate('proxySelectedMap', selMap);
      const prevSelRev = AppStorage.get<number>('proxySelectedRev') ?? 0;
      AppStorage.setOrCreate('proxySelectedRev', prevSelRev + 1);
      AppStorage.setOrCreate('cachedProxyGroups', groups);
      AppStorage.setOrCreate('proxiesRevision', Date.now());
      return groups;
    } catch (error) {
      if (autoRecover) {
        throw new Error(formatErrorMessage(error as Object, '获取策略组失败'));
      }
      return [];
    }
  }

  getCachedProxyGroups(): ProxyGroup[] {
    return AppStorage.get<ProxyGroup[]>('cachedProxyGroups') ?? [];
  }

  async selectProxy(groupName: string, proxyName: string): Promise<void> {
    const ready = await this.ensureVpnExtensionReady(false);
    if (!ready) {
      throw new Error('代理核心未就绪，请重试');
    }
    const errMsg = await this.socketProxy.changeProxy(groupName, proxyName);
    if (errMsg && errMsg.trim().length > 0) {
      throw new Error(errMsg);
    }
    const settings = SettingsStore.cached();
    if (settings.currentProfileId.length > 0) {
      const profile = await this.profileRepo.query(settings.currentProfileId);
      if (profile) {
        profile.proxySelected.set(groupName, proxyName);
        await this.profileRepo.addOrUpdate(profile);
      }
    }
    if (AppStorage.get<boolean>('vpnRunning') ?? false) {
      this.socketProxy.clearConnections().catch(() => {});
      this.scheduleIpRefresh(1000, true);
    }
    DiagLog.record(this.context, 'UI', 'select_proxy', `${groupName}->${proxyName}`);
    await this.refreshProxyGroups();
  }

  async testSingleDelay(proxyName: string): Promise<number> {
    const delay = await this.socketProxy.healthCheck(proxyName);
    return delay;
  }

  async testGroupDelays(names: string[], onProgress?: (partial: Map<string, number>) => void): Promise<Map<string, number>> {
    const settings = SettingsStore.cached();
    const result = new Map<string, number>();
    const batchSize = 12;
    for (let i = 0; i < names.length; i += batchSize) {
      const slice = names.slice(i, i + batchSize);
      let sliceMap = new Map<string, number>();
      try {
        sliceMap = await this.socketProxy.healthCheckBatch(slice, 4000, settings.testUrl);
      } catch (_) {
        const chunkSize = 6;
        for (let j = 0; j < slice.length; j += chunkSize) {
          const sub = slice.slice(j, j + chunkSize);
          const promises = sub.map(async (name: string) => {
            try {
              const d = await this.socketProxy.healthCheck(name);
              sliceMap.set(name, d);
            } catch (_) {
              sliceMap.set(name, -1);
            }
          });
          await Promise.all(promises);
        }
      }
      sliceMap.forEach((val: number, k: string) => {
        result.set(k, val);
      });
      if (onProgress) {
        onProgress(sliceMap);
      }
    }
    return result;
  }

  async listProfiles(): Promise<Profile[]> {
    const list = await this.profileRepo.queryAll();
    const settings = SettingsStore.cached();
    this.syncActiveProfileName(list, settings.currentProfileId);
    return list;
  }

  async addProfileByContent(name: string, rawContent: string): Promise<void> {
    if (!this.context) {
      return;
    }
    const trimmed = rawContent.trim();
    if (trimmed.length === 0) {
      throw new Error('配置内容为空');
    }
    const convertedYaml = YamlUtils.convertUniversalToClashYaml(trimmed);
    const finalYaml = convertedYaml ? convertedYaml : trimmed;
    const isValidClashText = finalYaml.includes('proxies:') || finalYaml.includes('proxy-groups:') || finalYaml.includes('proxy-providers:');
    if (!isValidClashText) {
      throw new Error('未能识别为有效的 Clash YAML 或节点链接');
    }

    let ready = await this.ensureVpnExtensionReady(false);
    if (!ready) {
      hilog.warn(DOMAIN, TAG, 'addProfileByContent retry restarting VPN extension for validator');
      ready = await this.ensureVpnExtensionReady(true);
    }
    if (!ready) {
      throw new Error('配置校验核心未就绪，请重试或重启应用');
    }

    const clashConfig = SettingsStore.parseClashConfig(SettingsStore.cached());
    const profile = new Profile(ProfileType.File, '');
    profile.loadContext(this.context, clashConfig['global-ua']);
    const explicitName = name.trim();
    profile.name = explicitName.length > 0 ? explicitName : '粘贴导入配置';
    try {
      await profile.save(finalYaml, async (cfgPath: string) => {
        return await this.socketProxy.vailConfig(cfgPath);
      }, this.effectiveCustomRules(profile));
      const exists = await profile.check();
      if (!exists) {
        throw new Error('配置文件写入失败，请检查存储空间');
      }
      await this.profileRepo.addOrUpdate(profile);
      const settings = SettingsStore.cached();
      if (settings.currentProfileId.length === 0) {
        settings.currentProfileId = profile.id;
        await SettingsStore.save(this.context, settings);
        await this.loadActiveProfile(false);
        await this.refreshProxyGroups();
      }
      AppStorage.setOrCreate('profilesRevision', Date.now());
      hilog.info(DOMAIN, TAG, 'addProfileByContent success id=%{public}s name=%{public}s', profile.id, profile.name ?? '');
    } catch (error) {
      const msg = formatErrorMessage(error as Object, '配置内容导入失败');
      hilog.error(DOMAIN, TAG, 'addProfileByContent failed: %{public}s', msg);
      throw new Error(msg);
    }
  }

  async addProfileByUrl(name: string, rawUrl: string): Promise<void> {
    if (!this.context) {
      return;
    }
    const parsed = this.extractSubscriptionInfo(rawUrl);
    if (parsed.url.length === 0) {
      const trimmed = rawUrl.trim();
      const converted = trimmed.length > 0 ? YamlUtils.convertUniversalToClashYaml(trimmed) : null;
      const looksLikeYaml = trimmed.includes('proxies:') || trimmed.includes('proxy-groups:') || trimmed.includes('proxy-providers:');
      if (converted || looksLikeYaml) {
        await this.addProfileByContent(name, rawUrl);
        return;
      }
      throw new Error('请输入有效的订阅链接 (http/https/clash://)，或直接粘贴 YAML / 节点链接');
    }
    hilog.info(DOMAIN, TAG, 'addProfileByUrl start url=%{public}s', parsed.url);
    let ready = await this.ensureVpnExtensionReady(false);
    if (!ready) {
      hilog.warn(DOMAIN, TAG, 'addProfileByUrl retry restarting VPN extension for validator');
      ready = await this.ensureVpnExtensionReady(true);
    }
    if (!ready) {
      throw new Error('配置校验核心未就绪，请重试或重启应用');
    }
    const clashConfig = SettingsStore.parseClashConfig(SettingsStore.cached());
    const profile = new Profile(ProfileType.Url, parsed.url);
    profile.loadContext(this.context, clashConfig['global-ua']);
    const explicitName = name.trim();
    if (explicitName.length > 0) {
      profile.name = explicitName;
    } else if (parsed.name.length > 0) {
      profile.name = parsed.name;
    }
    try {
      await profile.checkAndUpdate(this.socketProxy, this.effectiveCustomRules(profile));
      const exists = await profile.check();
      if (!exists) {
        throw new Error('订阅文件写入失败，请检查存储空间');
      }
      await this.profileRepo.addOrUpdate(profile);
      await this.recordSubscriptionRefreshTime(profile.lastUpdateDate);
      const settings = SettingsStore.cached();
      if (settings.currentProfileId.length === 0) {
        settings.currentProfileId = profile.id;
        await SettingsStore.save(this.context, settings);
        await this.loadActiveProfile(false);
        await this.refreshProxyGroups();
      }
      await this.listProfiles();
      AppStorage.setOrCreate('profilesRevision', Date.now());
      hilog.info(DOMAIN, TAG, 'addProfileByUrl success id=%{public}s name=%{public}s', profile.id, profile.name ?? '');
    } catch (error) {
      const msg = formatErrorMessage(error as Object, '订阅导入失败');
      hilog.error(DOMAIN, TAG, 'addProfileByUrl failed: %{public}s', msg);
      throw new Error(msg);
    }
  }

  async addProfileByFile(name: string, fileUri: string): Promise<void> {
    if (!this.context) {
      return;
    }
    await this.ensureVpnExtensionReady(false);
    const profile = new Profile(ProfileType.File, fileUri);
    profile.loadContext(this.context);
    const cleanName = name.trim();
    profile.name = cleanName.length > 0 ? cleanName : '本地配置';
    await profile.saveByUri(fileUri, this.effectiveCustomRules(profile));
    const exists = await profile.check();
    if (!exists) {
      throw new Error('本地配置文件导入失败');
    }
    await this.profileRepo.addOrUpdate(profile);
    const settings = SettingsStore.cached();
    if (settings.currentProfileId.length === 0) {
      settings.currentProfileId = profile.id;
      await SettingsStore.save(this.context, settings);
      await this.loadActiveProfile(false);
      await this.refreshProxyGroups();
    }
    AppStorage.setOrCreate('profilesRevision', Date.now());
  }

  async updateProfile(id: string): Promise<void> {
    if (!this.context) {
      return;
    }
    await this.ensureVpnExtensionReady(false);
    const profile = await this.profileRepo.query(id);
    if (!profile) {
      throw new Error('配置不存在');
    }
    const clashConfig = SettingsStore.parseClashConfig(SettingsStore.cached());
    profile.loadContext(this.context, clashConfig['global-ua']);
    await profile.update(this.socketProxy, this.effectiveCustomRules(profile));
    await this.profileRepo.addOrUpdate(profile);
    await this.recordSubscriptionRefreshTime(profile.lastUpdateDate);
    if (SettingsStore.cached().currentProfileId === id) {
      await this.loadActiveProfile(false);
      await this.refreshProxyGroups();
    }
    await this.listProfiles();
    DiagLog.record(this.context, 'UI', 'update_profile', `id=${id} active=${SettingsStore.cached().currentProfileId === id}`);
    AppStorage.setOrCreate('profilesRevision', Date.now());
  }

  async activateProfile(id: string): Promise<void> {
    if (!this.context) {
      return;
    }
    const settings = SettingsStore.cached();
    settings.currentProfileId = id;
    await SettingsStore.save(this.context, settings);
    await this.ensureVpnExtensionReady(false);
    await this.loadActiveProfile(false);
    await this.refreshProxyGroups();
    if (AppStorage.get<boolean>('vpnRunning') ?? false) {
      this.socketProxy.clearConnections().catch(() => {});
      this.scheduleIpRefresh(1000, true);
    }
    AppStorage.setOrCreate('profilesRevision', Date.now());
    this.syncWidget(true);
  }

  async deleteProfile(id: string): Promise<void> {
    if (!this.context) {
      return;
    }
    const profile = await this.profileRepo.query(id);
    if (profile) {
      profile.loadContext(this.context);
      await profile.delete();
    }
    await this.profileRepo.delete(id);
    const settings = SettingsStore.cached();
    if (settings.currentProfileId === id) {
      const remaining = await this.profileRepo.queryAll();
      settings.currentProfileId = remaining.length > 0 ? remaining[0].id : '';
      await SettingsStore.save(this.context, settings);
      this.syncActiveProfileName(remaining, settings.currentProfileId);
      if (settings.currentProfileId.length > 0) {
        await this.loadActiveProfile(false);
      }
      await this.refreshProxyGroups();
      this.syncWidget(true);
    } else {
      await this.listProfiles();
    }
    AppStorage.setOrCreate('profilesRevision', Date.now());
  }

  async readProfileYaml(id: string): Promise<string> {
    if (!this.context) {
      return '';
    }
    const path = await getProfilePath(this.context, id);
    return await readText(path);
  }

  async saveProfileYaml(id: string, yamlContent: string): Promise<void> {
    if (!this.context) {
      return;
    }
    await this.ensureVpnExtensionReady(false);
    const profile = await this.profileRepo.query(id);
    if (!profile) {
      throw new Error('配置不存在');
    }
    profile.loadContext(this.context);
    await profile.save(yamlContent, async (cfgPath: string) => {
      return await this.socketProxy.vailConfig(cfgPath);
    });
    await this.profileRepo.addOrUpdate(profile);
    if (SettingsStore.cached().currentProfileId === id) {
      await this.loadActiveProfile(false);
      await this.refreshProxyGroups();
    }
    AppStorage.setOrCreate('profilesRevision', Date.now());
  }

  async getProfileDetail(id: string): Promise<Profile | null> {
    if (!this.context || id.length === 0) {
      return null;
    }
    return await this.profileRepo.query(id);
  }

  async saveProfileConfigAndRules(
    id: string,
    name: string,
    autoUpdate: boolean,
    autoUpdateDuration: number,
    fixTlsFingerprint: boolean,
    customRules: string[],
    deletedRules: string[],
    yamlOverride: string
  ): Promise<void> {
    if (!this.context) {
      return;
    }
    await this.ensureVpnExtensionReady(false);
    const profile = await this.profileRepo.query(id);
    if (!profile) {
      throw new Error('配置不存在');
    }
    const cleanName = name.trim();
    if (cleanName.length > 0) {
      profile.name = cleanName;
    }
    profile.autoUpdate = autoUpdate;
    profile.autoUpdateDuration = autoUpdateDuration >= 30 * 60 * 1000 ? autoUpdateDuration : 24 * 60 * 60 * 1000;
    profile.fixTlsFingerprint = fixTlsFingerprint;
    profile.customRules = customRules.slice();
    profile.yamlOverride = yamlOverride;
    profile.loadContext(this.context);

    const yamlPath = await getProfilePath(this.context, id);
    const currentYaml = await readText(yamlPath);
    if (currentYaml.length > 0) {
      await profile.save(currentYaml, async (cfgPath: string) => {
        return await this.socketProxy.vailConfig(cfgPath);
      }, this.effectiveCustomRules(profile), deletedRules);
    }
    await this.profileRepo.addOrUpdate(profile);
    const all = await this.profileRepo.queryAll();
    const settings = SettingsStore.cached();
    this.syncActiveProfileName(all, settings.currentProfileId);
    if (settings.currentProfileId === id) {
      await this.loadActiveProfile(false);
      await this.refreshProxyGroups();
    }
    AppStorage.setOrCreate('profilesRevision', Date.now());
    this.syncWidget(true);
  }

  async saveGlobalCustomRules(nextRules: string[]): Promise<void> {
    if (!this.context) {
      return;
    }
    const settings = SettingsStore.cached();
    const prevRules = Array.isArray(settings.globalCustomRules) ? settings.globalCustomRules.slice() : [];
    const cleanedNext: string[] = [];
    for (let i = 0; i < nextRules.length; i++) {
      const r = nextRules[i].trim();
      if (r.length > 0 && !cleanedNext.includes(r)) {
        cleanedNext.push(r);
      }
    }
    const removed = prevRules.filter((r: string) => !cleanedNext.includes(r));
    settings.globalCustomRules = cleanedNext;
    await SettingsStore.save(this.context, settings);

    const all = await this.profileRepo.queryAll();
    for (let i = 0; i < all.length; i++) {
      const p = all[i];
      p.loadContext(this.context);
      await p.forceRewriteRules(this.effectiveCustomRules(p), removed);
    }
    if (await this.socketProxy.isSocketReady()) {
      await this.loadActiveProfile(false);
      await this.refreshProxyGroups();
    }
    AppStorage.setOrCreate('profilesRevision', Date.now());
  }

  async checkAutoUpdateProfiles(): Promise<number> {
    if (!this.context || this.autoUpdateInFlight) {
      return 0;
    }
    const now = Date.now();
    if (now - this.lastAutoUpdateCheckMs < 5 * 60 * 1000) {
      return 0;
    }
    this.lastAutoUpdateCheckMs = now;
    this.autoUpdateInFlight = true;
    try {
      const all = await this.profileRepo.queryAll();
      const due = all.filter((p: Profile) => {
        if (p.type !== ProfileType.Url || !p.autoUpdate || !p.url || p.url.length === 0) {
          return false;
        }
        const interval = p.autoUpdateDuration >= 30 * 60 * 1000 ? p.autoUpdateDuration : 24 * 60 * 60 * 1000;
        return now - p.lastUpdateDate >= interval;
      });
      if (due.length === 0) {
        return 0;
      }
      const ready = await this.ensureVpnExtensionReady(false);
      if (!ready) {
        return 0;
      }
      const settings = SettingsStore.cached();
      const clashConfig = SettingsStore.parseClashConfig(settings);
      let updatedCount = 0;
      let activeUpdated = false;
      for (let i = 0; i < due.length; i++) {
        const p = due[i];
        try {
          p.loadContext(this.context, clashConfig['global-ua']);
          await p.update(this.socketProxy, this.effectiveCustomRules(p));
          await this.profileRepo.addOrUpdate(p);
          updatedCount++;
          if (p.id === settings.currentProfileId) {
            activeUpdated = true;
          }
        } catch (err) {
          hilog.warn(DOMAIN, TAG, 'autoUpdate skip %{public}s: %{public}s', p.name ?? p.id, formatErrorMessage(err as Object, ''));
        }
      }
      if (updatedCount > 0) {
        await this.recordSubscriptionRefreshTime(Date.now());
        if (activeUpdated) {
          await this.loadActiveProfile(false);
          await this.refreshProxyGroups();
        }
        await this.listProfiles();
        AppStorage.setOrCreate('profilesRevision', Date.now());
      }
      return updatedCount;
    } finally {
      this.autoUpdateInFlight = false;
    }
  }

  async exportBackupJson(): Promise<string> {
    if (!this.context) {
      throw new Error('应用尚未初始化');
    }
    const profiles = await this.profileRepo.queryAll();
    const items: BackupProfileItem[] = [];
    for (let i = 0; i < profiles.length; i++) {
      const p = profiles[i];
      const yamlPath = await getProfilePath(this.context, p.id);
      const yamlContent = await readText(yamlPath);
      items.push({
        id: p.id,
        name: p.name ?? '未命名配置',
        type: p.type,
        url: p.url ?? '',
        flag: p.flag ?? '',
        customUA: p.customUA ?? '',
        overrideMode: p.overrideMode ?? 'rule',
        customRules: Array.isArray(p.customRules) ? p.customRules.slice() : [],
        yamlOverride: p.yamlOverride ?? '',
        fixTlsFingerprint: p.fixTlsFingerprint,
        autoUpdate: p.autoUpdate,
        lastUpdateDate: p.lastUpdateDate,
        autoUpdateDuration: p.autoUpdateDuration,
        proxySelected: p.getSelectedMap(),
        yamlContent: yamlContent
      });
    }
    const payload: BackupPayload = {
      version: 1,
      app: 'FlClash-HarmonyOS',
      exportedAt: Date.now(),
      settings: SettingsStore.cached(),
      profiles: items
    };
    return JSON.stringify(payload, null, 2);
  }

  async importBackupJson(rawJson: string, replaceExisting: boolean): Promise<BackupRestoreSummary> {
    if (!this.context) {
      throw new Error('应用尚未初始化');
    }
    let parsed: BackupPayload;
    try {
      parsed = JSON.parse(rawJson) as BackupPayload;
    } catch (_) {
      throw new Error('备份文件不是有效的 JSON 格式');
    }
    if (!parsed || !Array.isArray(parsed.profiles) || !parsed.settings) {
      throw new Error('备份文件结构无效，缺少配置数据');
    }
    if (replaceExisting) {
      await this.profileRepo.ClearAll(this.context);
    }

    const encoder = new util.TextEncoder();
    for (let i = 0; i < parsed.profiles.length; i++) {
      const item = parsed.profiles[i];
      if (!item || !item.id || item.id.length === 0) {
        continue;
      }
      const p = new Profile(item.type ?? ProfileType.Url, item.url ?? '');
      p.id = item.id;
      p.name = item.name ?? '未命名配置';
      p.flag = item.flag ?? '';
      p.customUA = item.customUA ?? '';
      p.overrideMode = item.overrideMode === 'script' ? 'script' : 'rule';
      p.customRules = Array.isArray(item.customRules) ? item.customRules.slice() : [];
      p.yamlOverride = item.yamlOverride ?? '';
      p.fixTlsFingerprint = item.fixTlsFingerprint !== undefined ? item.fixTlsFingerprint : true;
      p.autoUpdate = item.autoUpdate !== undefined ? item.autoUpdate : true;
      p.lastUpdateDate = item.lastUpdateDate ?? Date.now();
      const incDur = item.autoUpdateDuration ?? 24 * 60 * 60 * 1000;
      p.autoUpdateDuration = incDur >= 30 * 60 * 1000 ? incDur : 24 * 60 * 60 * 1000;
      p.proxySelected = new Map<string, string>();
      if (item.proxySelected) {
        const keys = Object.keys(item.proxySelected);
        for (let k = 0; k < keys.length; k++) {
          const g = keys[k];
          p.proxySelected.set(g, item.proxySelected[g]);
        }
      }
      p.loadContext(this.context);
      await this.profileRepo.addOrUpdate(p);
      if (p.customRules.length > 0) {
        await this.profileRepo.updateCustomRules(p.id, p.customRules);
      }
      if (item.yamlContent && item.yamlContent.length > 0) {
        const yamlPath = await getProfilePath(this.context, p.id);
        const bytes = encoder.encodeInto(item.yamlContent);
        writeFile(yamlPath, bytes);
      }
    }

    const currentSettings = SettingsStore.cached();
    const defaults = SettingsStore.createDefault();
    const inc = parsed.settings;
    const allProfiles = await this.profileRepo.queryAll();
    let targetActiveId = inc.currentProfileId ?? currentSettings.currentProfileId;
    const hasTarget = allProfiles.some((item: Profile) => item.id === targetActiveId);
    if (!hasTarget) {
      targetActiveId = allProfiles.length > 0 ? allProfiles[0].id : '';
    }
    const mergedSettings: AppSettings = {
      currentProfileId: targetActiveId,
      themeId: inc.themeId ?? defaults.themeId,
      themeMode: inc.themeMode ?? defaults.themeMode,
      pureBlack: inc.pureBlack ?? defaults.pureBlack,
      proxiesViewMode: inc.proxiesViewMode ?? defaults.proxiesViewMode,
      proxiesSort: inc.proxiesSort ?? defaults.proxiesSort,
      proxiesCompact: inc.proxiesCompact ?? defaults.proxiesCompact,
      hideTimeoutProxies: inc.hideTimeoutProxies ?? defaults.hideTimeoutProxies,
      onlyProxyTraffic: inc.onlyProxyTraffic ?? defaults.onlyProxyTraffic,
      accessControlEnabled: inc.accessControlEnabled ?? defaults.accessControlEnabled,
      accessControlMode: inc.accessControlMode ?? defaults.accessControlMode,
      accessControlPackages: Array.isArray(inc.accessControlPackages) ? inc.accessControlPackages : [],
      testUrl: inc.testUrl ?? defaults.testUrl,
      clashConfigJson: inc.clashConfigJson ?? defaults.clashConfigJson,
      webdavUrl: (inc.webdavUrl && inc.webdavUrl.length > 0) ? inc.webdavUrl : currentSettings.webdavUrl,
      webdavUsername: (inc.webdavUsername && inc.webdavUsername.length > 0) ? inc.webdavUsername : currentSettings.webdavUsername,
      webdavPassword: (inc.webdavPassword && inc.webdavPassword.length > 0) ? inc.webdavPassword : currentSettings.webdavPassword,
      webdavPath: (inc.webdavPath && inc.webdavPath.length > 0) ? inc.webdavPath : currentSettings.webdavPath,
      lastBackupTime: Date.now(),
      lastSubscriptionRefreshTime: inc.lastSubscriptionRefreshTime ?? currentSettings.lastSubscriptionRefreshTime,
      globalCustomRules: Array.isArray(inc.globalCustomRules) ? inc.globalCustomRules : currentSettings.globalCustomRules.slice()
    };
    await SettingsStore.save(this.context, mergedSettings);
    AppStorage.setOrCreate('lastSubscriptionRefreshTime', mergedSettings.lastSubscriptionRefreshTime);
    AppStorage.setOrCreate('themeId', mergedSettings.themeId);
    AppStorage.setOrCreate('themeMode', mergedSettings.themeMode);
    AppStorage.setOrCreate('pureBlack', mergedSettings.pureBlack);
    AppStorage.setOrCreate('proxiesCompact', mergedSettings.proxiesCompact);
    const systemDark = AppStorage.get<boolean>('systemDark') ?? false;
    const isDark = ThemeService.resolveDark(mergedSettings.themeMode, systemDark);
    AppStorage.setOrCreate('isDark', isDark);
    ThemeService.applySystemBars(this.context, ThemeService.getPalette(mergedSettings.themeId, isDark, mergedSettings.pureBlack), isDark);
    this.syncActiveProfileName(allProfiles, targetActiveId);
    AppStorage.setOrCreate('profilesRevision', Date.now());
    this.syncWidget(true);

    if (await this.socketProxy.isSocketReady()) {
      await this.loadActiveProfile(false);
      await this.refreshProxyGroups();
    }
    return {
      profileCount: parsed.profiles.length,
      restoredActiveId: targetActiveId
    };
  }

  private safeDecodeUri(value: string): string {
    try {
      return decodeURIComponent(value);
    } catch (_) {
      return value;
    }
  }

  private decodeSubLink(b64Part: string): string {
    try {
      const norm = b64Part.trim().replace(/\s+/g, '').replace(/-/g, '+').replace(/_/g, '/');
      if (norm.length === 0) {
        return '';
      }
      const pad = norm.length % 4 === 0 ? '' : '='.repeat(4 - (norm.length % 4));
      const helper = new util.Base64Helper();
      const bytes = helper.decodeSync(norm + pad);
      return util.TextDecoder.create('utf-8', { ignoreBOM: true }).decodeToString(bytes).trim();
    } catch (_) {
      return '';
    }
  }

  private extractSubscriptionInfo(input: string): ParsedSubInput {
    const trimmed = input.trim();
    if (trimmed.length === 0) {
      return { url: '', name: '' };
    }
    const lower = trimmed.toLowerCase();
    if (lower.startsWith('http://') || lower.startsWith('https://')) {
      const firstToken = trimmed.split(/\s+/)[0] ?? trimmed;
      return { url: firstToken, name: '' };
    }
    if (lower.startsWith('sub://')) {
      const rest = trimmed.substring(6).split('#')[0] ?? '';
      const decoded = this.decodeSubLink(rest);
      if (decoded.toLowerCase().startsWith('http://') || decoded.toLowerCase().startsWith('https://')) {
        return { url: decoded, name: '' };
      }
    }
    const urlMatch = trimmed.match(/(?:^|[?&])url=([^&]+)/i);
    if (urlMatch && urlMatch[1]) {
      const decodedUrl = this.safeDecodeUri(urlMatch[1].trim());
      let extractedName = '';
      const nameMatch = trimmed.match(/[?&]name=([^&]+)/i);
      if (nameMatch && nameMatch[1]) {
        extractedName = this.safeDecodeUri(nameMatch[1].trim());
      }
      if (decodedUrl.toLowerCase().startsWith('http://') || decodedUrl.toLowerCase().startsWith('https://')) {
        return { url: decodedUrl, name: extractedName };
      }
    }
    const match = trimmed.match(/https?:\/\/[^\s"'<>\]\)）}]+/i);
    if (match && match[0]) {
      return { url: match[0], name: '' };
    }
    return { url: '', name: '' };
  }

  async getConnections(): Promise<ConnectionInfo[]> {
    if (!await this.socketProxy.isSocketReady()) {
      return [];
    }
    return await this.socketProxy.queryConnections();
  }

  async closeConnection(id: string): Promise<void> {
    await this.socketProxy.closeConnection(id);
  }

  async clearConnections(): Promise<void> {
    await this.socketProxy.clearConnections();
  }

  async getRequests(): Promise<ConnectionInfo[]> {
    if (!await this.socketProxy.isSocketReady()) {
      return [];
    }
    return await this.socketProxy.getRequestList();
  }

  async clearRequests(): Promise<void> {
    await this.socketProxy.clearRequestList();
  }

  async getProviders(): Promise<Provider[]> {
    if (!await this.socketProxy.isSocketReady()) {
      return [];
    }
    return await this.socketProxy.queryProviders();
  }

  async updateProvider(provider: Provider): Promise<string> {
    return await this.socketProxy.updateProvider(provider);
  }

  async updateGeoData(geoName: string, geoType: string): Promise<string> {
    return await this.socketProxy.updateGeoData(geoName, geoType);
  }

  async startLogs(callback: (info: LogInfo) => void): Promise<void> {
    this.stopLogs();
    if (!await this.socketProxy.isSocketReady()) {
      return;
    }
    this.logStopper = await this.socketProxy.setLogObserver(callback);
  }

  stopLogs(): void {
    if (this.logStopper) {
      this.logStopper();
      this.logStopper = undefined;
    }
  }
}

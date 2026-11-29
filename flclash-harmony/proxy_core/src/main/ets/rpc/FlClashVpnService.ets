import { vpnExtension, socket } from '@kit.NetworkKit';
import {
  startTun, stopTun, setFdMap, getVpnOptions, startLog, stopLog, getProxies, getTraffic,
  getTotalTraffic,
  getExternalProviders,
  asyncTestDelay,
  updateConfig,
  initClash,
  changeProxy,
  forceGc,
  updateExternalProvider,
  getCountryCode,
  updateGeoData,
  sideLoadExternalProvider,
  getConnections,
  closeConnections,
  closeConnection,
  validateConfig,
  getRequestList,
  clearRequestList,
  startListener,
  stopListener,
  updateDns
} from 'libflclash.so';
import { Address, AddressWithPrefix, CommonVpnService, cidrToRoute, VpnConfig } from './CommonVpnService';
import { JSON, util } from '@kit.ArkTS';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { RpcRequest } from './RpcRequest';
import { ClashRpcType, HealthCheckBatchParams, MetricsSnapshot, VpnRawOptions } from './IClashManager';
import { ConnectionInfo, LogInfo, Proxy, Provider, ProxyGroup, ProxyMode, ProxyType, Traffic } from '../models/Common';
import { getHome } from '../appPath';
import { ClashConfig, Tun, UpdateConfigParams } from '../models/ClashConfig';
import { readText } from '../fileUtils';
import { DiagLog } from '../utils/DiagLog';

const DOMAIN: number = 0x0000;
const TAG: string = 'FlClash.VpnSvc';

export interface AccessControl {
  mode: string;
  acceptList: string[];
  rejectList: string[];
  isFilterSystemApp: boolean;
}

export interface VpnOptions {
  enable: boolean;
  port: number;
  ipv4Address: string;
  ipv6Address: string;
  ipv6?: boolean;
  accessControl: AccessControl;
  systemProxy: boolean;
  allowBypass: boolean;
  routeAddress: string[];
  bypassDomain: string[];
  dnsServerAddress: string;
  mtu?: number;
}

interface ChangeProxyPayload {
  'group-name': string;
  'proxy-name': string;
}

interface DelayTestPayload {
  'proxy-name': string;
  timeout: number;
  'test-url'?: string;
}

interface DelayInfoItem {
  name: string;
  value: number;
}

interface TrafficInfoJson {
  up?: number;
  down?: number;
}

interface ConnectionsCountJson {
  connections?: Object[];
}

function formatErr(e: Object): string {
  const bErr = e as BusinessError;
  if (bErr && bErr.code !== undefined) {
    return `${bErr.message ?? 'error'} (code=${bErr.code})`;
  }
  if (e instanceof Error) {
    return e.message;
  }
  try {
    return JSON.stringify(e);
  } catch (_) {
    return String(e);
  }
}

export class FlClashVpnService extends CommonVpnService {
  vpnConnection: vpnExtension.VpnConnection | undefined;
  public configPath: string = "";
  protectSocketPath: string = "";
  private textDecoder: util.TextDecoder = util.TextDecoder.create('utf-8');
  private cachedRawOptions: VpnRawOptions | undefined = undefined;
  private logClientId: number = -1;
  private isStopped: boolean = false;
  private tunnelRunning: boolean = false;
  private vpnStartTimeMs: number = 0;
  private protectLogCount: number = 0;
  private protectFailCount: number = 0;

  override async onRemoteMessageRequest(
    client: socket.LocalSocketConnection,
    message: socket.LocalSocketMessageInfo
  ): Promise<void> {
    let request = JSON.parse(this.textDecoder.decodeToString(new Uint8Array(message.message))) as RpcRequest;
    let code = request.method;
    let params = request.params;
    try {
      let result = await this.onRemoteMessage(code, params);
      await this.sendClient(client, JSON.stringify({ result: result, error: undefined }));
    } catch (e) {
      const errMsg = formatErr(e as Object);
      hilog.error(DOMAIN, TAG, 'local rpc %{public}d error: %{public}s', code, errMsg);
      await this.sendClient(client, JSON.stringify({ error: errMsg }));
    }
  }

  override async onTcpMessageRequest(client: socket.TCPSocketConnection, request: RpcRequest): Promise<void> {
    const code = request.method;
    const params = request.params ?? [];
    if (code === ClashRpcType.setLogObserver) {
      this.attachLogStream(client);
      return;
    }
    try {
      const result = await this.onRemoteMessage(code, params);
      await this.sendTcpClient(client, JSON.stringify({ result: result, error: undefined }));
    } catch (e) {
      const errMsg = formatErr(e as Object);
      hilog.error(DOMAIN, TAG, 'tcp rpc %{public}d error: %{public}s', code, errMsg);
      try {
        await this.sendTcpClient(client, JSON.stringify({ error: errMsg }));
      } catch (_) {}
    }
  }

  override onTcpClientClosed(clientId: number): void {
    if (this.logClientId === clientId) {
      this.logClientId = -1;
      try {
        stopLog();
      } catch (_) {}
    }
  }

  private attachLogStream(client: socket.TCPSocketConnection): void {
    if (this.logClientId >= 0) {
      try {
        stopLog();
      } catch (_) {}
    }
    this.logClientId = client.clientId;
    startLog((_tag: string, value: string) => {
      if (this.logClientId !== client.clientId) {
        return;
      }
      if (!value || value.length === 0) {
        return;
      }
      this.sendTcpClient(client, JSON.stringify({ result: value, error: '' })).catch(() => {
        if (this.logClientId === client.clientId) {
          this.logClientId = -1;
          try {
            stopLog();
          } catch (_) {}
        }
      });
    });
  }

  private async runHealthCheckBatch(paramsJson: string): Promise<string> {
    let parsed: HealthCheckBatchParams;
    try {
      parsed = JSON.parse(paramsJson) as HealthCheckBatchParams;
    } catch (_) {
      return '[]';
    }
    const names = Array.isArray(parsed['proxy-names']) ? parsed['proxy-names'] : [];
    if (names.length === 0) {
      return '[]';
    }
    const timeout = parsed.timeout > 0 ? parsed.timeout : 4000;
    const testUrl = parsed['test-url'] ?? '';
    const results: DelayInfoItem[] = [];
    const chunkSize = 20;
    for (let i = 0; i < names.length; i += chunkSize) {
      const slice = names.slice(i, i + chunkSize);
      const tasks = slice.map(async (proxyName: string): Promise<DelayInfoItem> => {
        try {
          const payload: DelayTestPayload = {
            'proxy-name': proxyName,
            timeout: timeout,
            'test-url': testUrl
          };
          const raw = await asyncTestDelay(JSON.stringify(payload));
          if (raw && raw.length > 0) {
            const item = JSON.parse(raw) as DelayInfoItem;
            return { name: item.name ?? proxyName, value: item.value ?? -1 };
          }
        } catch (_) {}
        return { name: proxyName, value: -1 };
      });
      const done = await Promise.all(tasks);
      for (let j = 0; j < done.length; j++) {
        results.push(done[j]);
      }
    }
    return JSON.stringify(results);
  }

  async onRemoteMessage(code: number, data: (string | number | boolean)[]): Promise<string | number | boolean> {
    switch (code) {
      case ClashRpcType.startClash: {
        startListener();
        return await this.startVpn();
      }
      case ClashRpcType.stopClash: {
        this.stopVpn();
        stopListener();
        return true;
      }
      case ClashRpcType.validConfig: {
        const cfgPath = String(data[0] ?? '');
        const content = await readText(cfgPath);
        if (content.length === 0) {
          return '配置文件内容为空';
        }
        return await validateConfig(content);
      }
      case ClashRpcType.load: {
        const res = await updateConfig(String(data[0] ?? ''));
        hilog.warn(DOMAIN, TAG, 'loadConfig result=%{public}s', res || 'OK');
        DiagLog.record(this.context, 'VPN', 'loadConfig', res || 'OK');
        return res;
      }
      case ClashRpcType.queryProxyGroup: {
        return getProxies();
      }
      case ClashRpcType.changeProxy: {
        const groupName = String(data[0] ?? '');
        const proxyName = String(data[1] ?? '');
        const payload: ChangeProxyPayload = {
          'group-name': groupName,
          'proxy-name': proxyName
        };
        const res = await changeProxy(JSON.stringify(payload));
        hilog.warn(DOMAIN, TAG, 'changeProxy %{public}s -> %{public}s result=%{public}s',
          groupName, proxyName, res || 'OK');
        DiagLog.record(this.context, 'VPN', 'changeProxy', `${groupName}->${proxyName}:${res || 'OK'}`);
        return res;
      }
      case ClashRpcType.healthCheck: {
        const payload: DelayTestPayload = {
          'proxy-name': String(data[0] ?? ''),
          timeout: Number(data[1] ?? 3000)
        };
        return await asyncTestDelay(JSON.stringify(payload));
      }
      case ClashRpcType.healthCheckBatch: {
        return await this.runHealthCheckBatch(String(data[0] ?? '{}'));
      }
      case ClashRpcType.queryTrafficNow: {
        return getTraffic();
      }
      case ClashRpcType.queryTrafficTotal: {
        return getTotalTraffic();
      }
      case ClashRpcType.queryConnections: {
        return await getConnections();
      }
      case ClashRpcType.closeConnection: {
        return closeConnection(String(data[0] ?? ''));
      }
      case ClashRpcType.clearConnections: {
        return closeConnections();
      }
      case ClashRpcType.getRequestList: {
        return getRequestList();
      }
      case ClashRpcType.clearRequestList: {
        return clearRequestList();
      }
      case ClashRpcType.queryProviders: {
        return getExternalProviders();
      }
      case ClashRpcType.updateProvider: {
        return await updateExternalProvider(String(data[0] ?? ''));
      }
      case ClashRpcType.uploadProvider: {
        const providerName = String(data[0] ?? '');
        const filePath = String(data[1] ?? '');
        const content = await readText(filePath);
        return await sideLoadExternalProvider(providerName, content);
      }
      case ClashRpcType.updateGeoData: {
        return await updateGeoData(String(data[0] ?? ''), String(data[1] ?? ''));
      }
      case ClashRpcType.getCountryCode: {
        return await getCountryCode(String(data[0] ?? ''));
      }
      case ClashRpcType.setOptionState: {
        try {
          this.cachedRawOptions = JSON.parse(String(data[0] ?? '{}')) as VpnRawOptions;
        } catch (_) {
          this.cachedRawOptions = undefined;
        }
        return '';
      }
      case ClashRpcType.vpnOptions: {
        return this.cachedRawOptions ? JSON.stringify(this.toVpnOptions(this.cachedRawOptions)) : getVpnOptions();
      }
      case ClashRpcType.SetSystemDns: {
        await updateDns(String(data[0] ?? ''));
        return '';
      }
      case ClashRpcType.reset: {
        forceGc();
        return true;
      }
      case ClashRpcType.GetVersion: {
        return 'mihomo';
      }
      case ClashRpcType.GetMetricsSnapshot: {
        const includeConnections = Boolean(data[0] ?? false);
        let nowUp = 0;
        let nowDown = 0;
        let totUp = 0;
        let totDown = 0;
        try {
          const nowJson = JSON.parse(getTraffic()) as TrafficInfoJson;
          nowUp = nowJson.up ?? 0;
          nowDown = nowJson.down ?? 0;
        } catch (_) {}
        try {
          const totJson = JSON.parse(getTotalTraffic()) as TrafficInfoJson;
          totUp = totJson.up ?? 0;
          totDown = totJson.down ?? 0;
        } catch (_) {}
        const snapshot: MetricsSnapshot = {
          up: nowUp,
          down: nowDown,
          totalUp: totUp,
          totalDown: totDown,
          tunnelRunning: this.tunnelRunning && !this.isStopped && this.vpnConnection !== undefined
        };
        if (includeConnections) {
          try {
            const connsRaw = await getConnections();
            const parsed = JSON.parse(connsRaw) as ConnectionsCountJson;
            snapshot.connectionCount = Array.isArray(parsed.connections) ? parsed.connections.length : 0;
          } catch (_) {
            snapshot.connectionCount = 0;
          }
        }
        return JSON.stringify(snapshot);
      }
      case ClashRpcType.queryTunnelState: {
        return this.tunnelRunning && !this.isStopped && this.vpnConnection !== undefined;
      }
      case ClashRpcType.GetVpnRunTime: {
        return (this.tunnelRunning && !this.isStopped && this.vpnConnection !== undefined) ? this.vpnStartTimeMs : 0;
      }
      case ClashRpcType.VpnConfigInited: {
        return 'true';
      }
      case ClashRpcType.downloadConfig: {
        throw new Error('use_http_fallback');
      }
      default: {
        return "不支持当前操作";
      }
    }
  }

  private toVpnOptions(raw: VpnRawOptions): VpnOptions {
    return {
      enable: true,
      port: 7890,
      ipv4Address: raw.tunIp && raw.tunIp.length > 0 ? raw.tunIp : '172.19.0.1/30',
      ipv6Address: 'fdfe:dcba:9876::1/126',
      ipv6: raw.ipv6,
      accessControl: {
        mode: raw.accessControl?.mode ?? 'RejectSelected',
        acceptList: raw.accessControl?.acceptList ?? [],
        rejectList: raw.accessControl?.rejectList ?? [],
        isFilterSystemApp: false
      },
      systemProxy: false,
      allowBypass: false,
      routeAddress: raw.routeAddress ?? [],
      bypassDomain: [],
      dnsServerAddress: '172.19.0.2',
      mtu: raw.mtu ?? 1400
    };
  }

  ParseConfig(): VpnConfig {
    let vpnConfig = new VpnConfig();
    let option: VpnOptions = this.cachedRawOptions
      ? this.toVpnOptions(this.cachedRawOptions)
      : (JSON.parse(getVpnOptions()) as VpnOptions);
    if (!option.ipv4Address || option.ipv4Address == '') {
      option.ipv4Address = '172.19.0.1/30';
    }
    const vpnIpv6Enabled = option.ipv6 !== false;
    if (option.ipv6Address == undefined || option.ipv6Address == "") {
      option.ipv6Address = "fdfe:dcba:9876::1/126";
    }
    if (option.routeAddress == undefined) {
      option.routeAddress = [];
    }
    if (option.ipv4Address != "") {
      const ips = option.ipv4Address.split("/");
      const prefixLength = ips.length > 1 ? parseInt(ips[1]) : 30;
      vpnConfig.addresses[0] = new AddressWithPrefix(new Address(ips[0], 1), prefixLength);
      vpnConfig.isIPv4Accepted = true;
    }
    if (vpnIpv6Enabled && option.ipv6Address != "") {
      const ips = option.ipv6Address.split("/");
      const prefixLength = ips.length > 1 ? parseInt(ips[1]) : 126;
      vpnConfig.addresses.push(new AddressWithPrefix(new Address(ips[0], 2), prefixLength));
      vpnConfig.isIPv6Accepted = true;
    }
    const routeAddresses: string[] = [];
    const addRouteAddress = (cidr: string) => {
      if (cidr != "" && !routeAddresses.includes(cidr)) {
        routeAddresses.push(cidr);
      }
    };
    option.routeAddress?.forEach(addRouteAddress);
    if (option.ipv4Address != "") {
      addRouteAddress("0.0.0.0/0");
    }
    if (vpnIpv6Enabled && option.ipv6Address != "") {
      addRouteAddress("::/0");
    }
    routeAddresses.forEach((cidr) => {
      const route = cidrToRoute(cidr);
      if (route != null) {
        vpnConfig.routes.push(route);
      }
    });
    if (option.accessControl?.mode) {
      if (option.accessControl?.mode == "AcceptSelected") {
        vpnConfig.trustedApplications = option.accessControl?.acceptList;
      } else {
        vpnConfig.blockedApplications = option.accessControl?.rejectList;
      }
    }
    if (option.dnsServerAddress && option.dnsServerAddress != "") {
      vpnConfig.dnsAddresses = [option.dnsServerAddress];
    } else {
      vpnConfig.dnsAddresses = ["172.19.0.2"];
    }
    vpnConfig.mtu = (option.mtu && option.mtu >= 1280 && option.mtu <= 65535) ? option.mtu : 1400;
    hilog.warn(DOMAIN, TAG,
      'ParseConfig mtu=%{public}d ipv6=%{public}s routes=%{public}d blocked=%{public}s trusted=%{public}s dns=%{public}s',
      vpnConfig.mtu,
      String(vpnIpv6Enabled),
      vpnConfig.routes.length,
      JSON.stringify(vpnConfig.blockedApplications),
      JSON.stringify(vpnConfig.trustedApplications),
      JSON.stringify(vpnConfig.dnsAddresses));
    return vpnConfig;
  }

  override async startVpn(): Promise<boolean> {
    this.isStopped = false;
    this.tunnelRunning = false;
    this.vpnStartTimeMs = 0;
    this.protectLogCount = 0;
    this.protectFailCount = 0;
    if (this.vpnConnection) {
      this.vpnConnection.destroy();
      this.vpnConnection = undefined;
      await new Promise<void>((resolve) => {
        setTimeout(resolve, 500);
      });
    }
    if (this.isStopped) {
      return false;
    }
    let config = this.ParseConfig();
    let tunFd = -1;
    try {
      tunFd = await super.getTunFd(config);
      if (this.isStopped) {
        super.stopVpn();
        return false;
      }
      hilog.warn(DOMAIN, TAG, 'startVpn tunFd=%{public}d', tunFd);
      if (tunFd > -1) {
        this.startClash(tunFd);
        this.tunnelRunning = true;
        this.vpnStartTimeMs = Date.now();
        DiagLog.record(this.context, 'VPN', 'startVpn_ok', `fd=${tunFd} mtu=${config.mtu} ipv6=${config.isIPv6Accepted}`);
      } else {
        DiagLog.record(this.context, 'VPN', 'startVpn_fail', `fd=${tunFd}`);
      }
      return tunFd > -1;
    } catch (error) {
      const msg = formatErr(error as Object);
      hilog.error(DOMAIN, TAG, 'startVpn error: %{public}s', msg);
      DiagLog.record(this.context, 'VPN', 'startVpn_err', msg);
      return false;
    }
  }

  startClash(tunFd: number) {
    hilog.warn(DOMAIN, TAG, 'startTun direct N-API tunFd=%{public}d', tunFd);
    startTun(tunFd, (id: number, fd: number) => {
      if (this.isStopped) {
        return;
      }
      if (this.protectLogCount < 5) {
        this.protectLogCount++;
        hilog.warn(DOMAIN, TAG, 'protect cb #%{public}d id=%{public}s fd=%{public}s',
          this.protectLogCount, String(id), String(fd));
      }
      if (typeof fd !== 'number' || fd <= 0) {
        hilog.error(DOMAIN, TAG, 'protect cb invalid fd=%{public}s id=%{public}s', String(fd), String(id));
        return;
      }
      this.protectWithRetry(fd, 3).then(() => {
        if (!this.isStopped) {
          setFdMap(id);
        }
      }).catch((protectErr: Error) => {
        hilog.error(DOMAIN, TAG, 'protect failed fd=%{public}d id=%{public}d err=%{public}s', fd, id, protectErr.message);
        if (this.protectFailCount < 5) {
          this.protectFailCount++;
          DiagLog.record(this.context, 'VPN', 'protect_fail', `fd=${fd} err=${protectErr.message}`);
        }
      });
    });
  }

  stopVpn() {
    this.tunnelRunning = false;
    this.vpnStartTimeMs = 0;
    if (this.isStopped) return;
    this.isStopped = true;
    try {
      stopTun();
    } catch (_) {}
    super.stopVpn();
    DiagLog.record(this.context, 'VPN', 'stopVpn', 'stopped');
  }

  private async protectWithRetry(fd: number, retries: number): Promise<void> {
    let lastErr: Error | undefined = undefined;
    for (let i = 0; i < retries; i++) {
      try {
        await this.protect(fd);
        return;
      } catch (e) {
        lastErr = e instanceof Error ? e : new Error(formatErr(e as Object));
        await new Promise<void>((resolve) => {
          setTimeout(resolve, 100);
        });
      }
    }
    throw lastErr ?? new Error('protect failed');
  }

  override async init(): Promise<void> {
    const home = await getHome(this.context);
    initClash(home, "1.0.0");
    hilog.info(DOMAIN, TAG, 'initClash OK home=%{public}s', home);
  }
}

export interface Fd {
  id: number;
  value: number;
}

export function ParseProxyGroup(mode: ProxyMode, result: string): ProxyGroup[] {
  if (result == null || result.length === 0)
    return [];
  const map = JSON.parse(result) as Record<string, Record<string, string | string[] | boolean | number | undefined>>;
  const global = map[ProxyMode.Global];
  let groupNames: string[] = (global?.["all"] as string[] | undefined) ?? [];
  if (mode == ProxyMode.Global) {
    groupNames = ["GLOBAL", ...groupNames];
  } else if (mode == ProxyMode.Rule) {
    // keep groupNames as is
  } else {
    groupNames = [];
  }
  groupNames = groupNames.filter(e => {
    const proxy = map[e];
    if (!proxy)
      return false;
    return ["Selector", "URLTest", "Fallback", "LoadBalance", "Relay"].indexOf(proxy["type"] as string) > -1;
  });
  const groupsRaw: (ProxyGroup | null)[] = groupNames.map((groupName) => {
    const group = map[groupName];
    if (!group) {
      return null;
    }
    const rawAll = group["all"];
    const allNames: string[] = Array.isArray(rawAll) ? rawAll as string[] : [];
    const proxies: Proxy[] = [];
    for (const n of allNames) {
      const rawProxy = map[n];
      if (!rawProxy) {
        continue;
      }
      const proxyName = (rawProxy["name"] as string | undefined) ?? n;
      const proxyType = (rawProxy["type"] as string | undefined) ?? "Reject";
      proxies.push({
        name: proxyName,
        type: proxyType as ProxyType,
        display: (rawProxy["display"] as string | undefined) ?? "",
        id: rawProxy["id"] as string | undefined,
        g: rawProxy["g"] as string | undefined,
        icon: rawProxy["icon"] as string | undefined,
        latency: rawProxy["latency"] as number | undefined,
      });
    }
    return {
      name: (group["name"] as string) ?? "",
      now: (group["now"] as string) ?? "",
      type: (group["type"] as ProxyType) ?? ProxyType.Reject,
      display: (group["display"] as string) ?? "",
      hidden: group["hidden"] == true,
      icon: group["icon"] as string | undefined,
      proxies: proxies
    } as ProxyGroup;
  });
  const parsed = groupsRaw.filter(g => g != null) as ProxyGroup[];
  const visible = parsed.filter(g => !g.hidden);
  return visible.length > 0 ? visible : parsed;
}

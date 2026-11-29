import { socket, vpnExtension } from '@kit.NetworkKit';
import { RpcResult } from './RpcRequest';
import { JSON, util } from '@kit.ArkTS';
import { common } from '@kit.AbilityKit';
import { ClashRpcType, IClashManager, VpnRawOptions, HealthCheckBatchParams, MetricsSnapshot } from './IClashManager';
import {
  ConnectionInfo,
  IpInfo,
  LogInfo,
  Provider,
  ProxyGroup,
  ProxyMode,
  Traffic
} from '../models/Common';
import fs from "@ohos.file.fs";
import { fileIo, fileUri } from "@kit.CoreFileKit";
import { UpdateConfigParams } from '../models/ClashConfig';
import { queryCurrentIpInfo, flushHttpConnections } from '../Request';
import { ParseProxyGroup, VpnOptions } from './FlClashVpnService';
import { VpnConfig } from './CommonVpnService';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0000;
const TAG: string = 'FlClash.RPC';

interface DelayInfo {
  name: string;
  value: number;
}
interface Snapshot {
  connections: ConnectionInfo[];
}
interface TrafficInfo {
  up: number;
  down: number;
}

function formatErr(e: Object): string {
  const bErr = e as BusinessError;
  if (bErr && bErr.code !== undefined) {
    return `${bErr.message ?? 'error'} (code=${bErr.code})`;
  }
  if (e instanceof Error) {
    return e.message;
  }
  return String(e);
}

@ObservedV2
export class SocketProxyService implements IClashManager {
  context?: common.Context;
  active: boolean = false;
  @Trace offlineTime: number[] = [];
  private cachedIpcPort: number = 0;
  private lastSocketAliveMs: number = 0;
  private rpcSocket: socket.TCPSocket | undefined = undefined;
  private rpcSocketPort: number = 0;
  private rpcTail: Promise<void> = Promise.resolve();
  onConnectionRefused?: () => void;

  init(context: common.Context) {
    this.context = context;
    this.cachedIpcPort = 0;
    this.closePersistentRpcSocket();
  }

  private closePersistentRpcSocket(): void {
    const sock = this.rpcSocket;
    this.rpcSocket = undefined;
    this.rpcSocketPort = 0;
    if (sock) {
      try { sock.off('message'); } catch (_) {}
      try { sock.off('error'); } catch (_) {}
      try { sock.off('close'); } catch (_) {}
      try { sock.close(); } catch (_) {}
    }
  }

  private invalidateIpcPort(): void {
    this.cachedIpcPort = 0;
    this.lastSocketAliveMs = 0;
    this.closePersistentRpcSocket();
  }

  private notifyConnectionRefused(e: Error): void {
    const msg = e?.message ?? String(e);
    if (msg.includes('Connection refused') || msg.includes('VPN服务未启动') || msg.includes('2301111')) {
      this.invalidateIpcPort();
      this.onConnectionRefused?.();
    }
  }

  private async readIpcPort(forceRefresh: boolean = false): Promise<number> {
    if (!forceRefresh && this.cachedIpcPort > 0) {
      return this.cachedIpcPort;
    }
    const baseDir = this.context?.filesDir ?? '';
    if (baseDir.length === 0) {
      this.cachedIpcPort = 0;
      return 0;
    }
    const portPath = baseDir + '/vpn_ipc_port.txt';
    try {
      if (!await fileIo.access(portPath)) {
        this.cachedIpcPort = 0;
        return 0;
      }
      const raw = (await fs.readText(portPath)).trim();
      const port = parseInt(raw, 10);
      if (Number.isFinite(port) && port > 0 && port <= 65535) {
        this.cachedIpcPort = port;
        return port;
      }
      this.cachedIpcPort = 0;
      return 0;
    } catch (_) {
      this.cachedIpcPort = 0;
      return 0;
    }
  }

  async setLogObserver(observer: (message: LogInfo) => void): Promise<() => void> {
    return this.callbackRequest(ClashRpcType.setLogObserver, [], (message) => {
      if (message != "") {
        observer(JSON.parse(message) as LogInfo);
      }
    });
  }

  async registerMessage(observer: (message: string) => void): Promise<() => void> {
    return this.callbackRequest(ClashRpcType.registerOnMessage, [], observer);
  }

  async loadConfig(config: UpdateConfigParams): Promise<string> {
    config['profile-id'] = config['profile-id'] + "/config";
    let result = await this.sendMessageRequest(ClashRpcType.load, [JSON.stringify(config)]);
    return result as string;
  }

  async vailConfig(filepath: string) {
    let result = await this.sendMessageRequest(ClashRpcType.validConfig, [filepath]);
    return result as string;
  }

  async downloadConfig(url: string, agent: string, filePath: string) {
    let result = await this.sendMessageRequest(ClashRpcType.downloadConfig, [url, agent, filePath]);
    return result as string;
  }

  async setNetIpMacInfo() {
    return "";
  }

  async setSystemDns(dns: string) {
    try {
      await this.sendMessageRequest(ClashRpcType.SetSystemDns, [dns]);
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'setSystemDns skipped: %{public}s', formatErr(e as Object));
    }
  }

  async queryTrafficTotal(onlyProxy: boolean): Promise<Traffic> {
    let result = await this.sendMessageRequest(ClashRpcType.queryTrafficTotal, [onlyProxy]);
    const json = JSON.parse(result as string) as TrafficInfo;
    return new Traffic(json.up, json.down);
  }

  async queryTrafficNow(onlyProxy: boolean): Promise<Traffic> {
    let result = await this.sendMessageRequest(ClashRpcType.queryTrafficNow, [onlyProxy]);
    const json = JSON.parse(result as string) as TrafficInfo;
    return new Traffic(json.up, json.down);
  }

  async queryMetricsSnapshot(includeConnections: boolean): Promise<MetricsSnapshot> {
    const result = await this.sendMessageRequest(ClashRpcType.GetMetricsSnapshot, [includeConnections]);
    return JSON.parse(result as string) as MetricsSnapshot;
  }

  async getVersion(): Promise<string> {
    let result = await this.sendMessageRequest(ClashRpcType.GetVersion, []);
    return result as string;
  }

  async isSocketReady(): Promise<boolean> {
    const port = await this.readIpcPort();
    if (port <= 0) {
      this.lastSocketAliveMs = 0;
      return false;
    }
    if (
      (this.rpcSocket && this.rpcSocketPort === port && Date.now() - this.lastSocketAliveMs < 5000) ||
      Date.now() - this.lastSocketAliveMs < 3000
    ) {
      return true;
    }
    const client = socket.constructTCPSocketInstance();
    try {
      await client.connect({
        address: { address: '127.0.0.1', port: port, family: 1 },
        timeout: 1000
      });
      try { client.close(); } catch (_) {}
      this.lastSocketAliveMs = Date.now();
      return true;
    } catch (_) {
      try { client.close(); } catch (_) {}
      this.lastSocketAliveMs = 0;
      return false;
    }
  }

  async checkIpInfo(enableIpv6: boolean = true, preferProxyExit: boolean = false): Promise<IpInfo> {
    this.setNetIpMacInfo();
    await flushHttpConnections(preferProxyExit);

    let ipInfo = await queryCurrentIpInfo(enableIpv6, preferProxyExit);
    if (ipInfo) {
      hilog.info(DOMAIN, TAG, 'checkIpInfo IP=%{public}s Country=%{public}s Code=%{public}s', ipInfo.ip, ipInfo.country, ipInfo.countryCode ?? '');
      return {
        ip: ipInfo.ip,
        country: ipInfo.country,
        countryCode: ipInfo.countryCode,
        region: ipInfo.region,
        isp: ipInfo.isp,
        ipv6: ipInfo.ipv6
      } as IpInfo;
    }

    hilog.warn(DOMAIN, TAG, 'checkIpInfo first attempt failed, retrying once (proxyExit=%{public}s)', String(preferProxyExit));
    await new Promise<void>((r: Function) => { setTimeout(r, 800); });
    ipInfo = await queryCurrentIpInfo(enableIpv6, preferProxyExit);
    if (ipInfo) {
      return {
        ip: ipInfo.ip,
        country: ipInfo.country,
        countryCode: ipInfo.countryCode,
        region: ipInfo.region,
        isp: ipInfo.isp,
        ipv6: ipInfo.ipv6
      } as IpInfo;
    }

    return {
      ip: 'Unknown',
      country: ''
    } as IpInfo;
  }

  async queryConnections(): Promise<ConnectionInfo[]> {
    let result = await this.sendMessageRequest(ClashRpcType.queryConnections);
    const json = JSON.parse(result as string) as Snapshot;
    return json.connections ?? [];
  }

  async getRequestList(): Promise<ConnectionInfo[]> {
    let result = await this.sendMessageRequest(ClashRpcType.getRequestList);
    return JSON.parse(result as string) as ConnectionInfo[];
  }

  async clearRequestList(): Promise<boolean> {
    await this.sendMessageRequest(ClashRpcType.clearRequestList);
    return true;
  }

  async closeConnection(id: string): Promise<string> {
    let result = await this.sendMessageRequest(ClashRpcType.closeConnection, [id]);
    return result as string;
  }

  async clearConnections(): Promise<ConnectionInfo[]> {
    let result = await this.sendMessageRequest(ClashRpcType.clearConnections);
    const json = JSON.parse(result as string) as ConnectionInfo[];
    return json;
  }

  async queryProxyGroups(model: ProxyMode): Promise<ProxyGroup[]> {
    let result = await this.sendMessageRequest(ClashRpcType.queryProxyGroup, [model]);
    return ParseProxyGroup(model, result as string);
  }

  async queryProviders(): Promise<Provider[]> {
    let result = await this.sendMessageRequest(ClashRpcType.queryProviders);
    return JSON.parse(result as string) as Provider[];
  }

  async getVpnOptions(): Promise<VpnOptions> {
    let result = await this.sendMessageRequest(ClashRpcType.vpnOptions);
    return JSON.parse(result as string) as VpnOptions;
  }

  async setOptionStates(options: VpnRawOptions): Promise<string> {
    let result = await this.sendMessageRequest(ClashRpcType.setOptionState, [JSON.stringify(options)]);
    return result as string;
  }

  async updateProvider(provider: Provider): Promise<string> {
    return (await this.sendMessageRequest(ClashRpcType.updateProvider, [provider.name])) as string;
  }

  async upLoadProvider(provider: Provider, uri: string): Promise<string> {
    const temp = `${this.context?.filesDir}/temp_provider_${Date.now()}_${Math.floor(Math.random() * 10000)}`;
    await fs.copy(uri, fileUri.getUriFromPath(temp));
    try {
      return (await this.sendMessageRequest(ClashRpcType.uploadProvider, [provider.name, temp])) as string;
    } finally {
      try {
        if (await fs.access(temp)) {
          await fs.unlink(temp);
        }
      } catch (_) {}
    }
  }

  async updateGeoData(geoName: string, geoType: string): Promise<string> {
    return await (this.sendMessageRequest(ClashRpcType.updateGeoData, [geoName, geoType])) as string;
  }

  async changeProxy(group: string, name: string): Promise<string> {
    let result = await this.sendMessageRequest(ClashRpcType.changeProxy, [group, name]);
    return result as string;
  }

  async healthCheck(proxyName: string): Promise<number> {
    let result = await this.sendMessageRequest(ClashRpcType.healthCheck, [proxyName, 3000]);
    let info = JSON.parse(result as string) as DelayInfo;
    return info.value;
  }

  async healthCheckAll(): Promise<void> {
    await this.sendMessageRequest(ClashRpcType.healthCheckAll, []);
  }

  async healthCheckBatch(names: string[], timeout: number, testUrl?: string): Promise<Map<string, number>> {
    const params: HealthCheckBatchParams = {
      "proxy-names": names,
      timeout: timeout,
      "test-url": testUrl ?? ""
    };
    let result = await this.sendMessageRequest(ClashRpcType.healthCheckBatch, [JSON.stringify(params)]);
    const list = JSON.parse(result as string) as DelayInfo[];
    const map = new Map<string, number>();
    for (const item of list) {
      map.set(item.name, item.value);
    }
    return map;
  }

  async startClash(): Promise<boolean> {
    let json = await this.sendMessageRequest(ClashRpcType.startClash, []);
    return json as boolean;
  }

  async queryTunnelState(): Promise<boolean> {
    try {
      const result = await this.sendMessageRequest(ClashRpcType.queryTunnelState, []);
      return result === true || result === 'true';
    } catch (_) {
      return false;
    }
  }

  async queryVpnStartTime(): Promise<number> {
    try {
      const result = await this.sendMessageRequest(ClashRpcType.GetVpnRunTime, []);
      const num = Number(result ?? 0);
      return Number.isFinite(num) && num > 0 ? num : 0;
    } catch (_) {
      return 0;
    }
  }

  async getRuntime(): Promise<number> {
    let result = await this.sendMessageRequest(ClashRpcType.GetVpnRunTime);
    return result as number;
  }

  async vpnConfigIsLoad(): Promise<boolean> {
    try {
      let result = await this.sendMessageRequest(ClashRpcType.VpnConfigInited);
      return result == "true";
    } catch (_) {
      return false;
    }
  }

  vpnConnection: vpnExtension.VpnConnection | undefined;
  async getTunFd(config: VpnConfig): Promise<number> {
    let tunFd = -1;
    try {
      this.vpnConnection = vpnExtension.createVpnConnection(this.context as common.VpnExtensionContext);
      tunFd = await this.vpnConnection.create(config);
      return tunFd;
    } catch (error) {
      hilog.error(DOMAIN, TAG, 'getTunFd error: %{public}s', formatErr(error as Object));
      this.vpnConnection?.destroy();
      return -1;
    }
  }

  async stopClash(): Promise<boolean> {
    let json = await this.sendMessageRequest(ClashRpcType.stopClash, []);
    return json as boolean;
  }

  async reset(): Promise<boolean> {
    let json = await this.sendMessageRequest(ClashRpcType.reset, []);
    return json as boolean;
  }

  async ParseMessage(
    messageBuffer: string,
    resolve: (s: string | number | boolean | undefined) => void,
    reject: (err: Error) => void
  ) {
    try {
      let json = JSON.parse(messageBuffer) as RpcResult;
      if (!json.error || json.error == "") {
        resolve(json.result);
      } else {
        hilog.warn(DOMAIN, TAG, 'ParseMessage RPC error: %{public}s', String(json.error));
        reject(new Error(String(json.error)));
      }
    } catch (e) {
      const msg = formatErr(e as Object);
      hilog.error(DOMAIN, TAG, 'ParseMessage JSON decode error: %{public}s', msg);
      reject(new Error("JSON解码失败: " + msg));
    }
  }

  async sendMessageRequest(
    method: number,
    params: (string | number | boolean)[] = []
  ): Promise<string | number | boolean | undefined> {
    if (
      method === ClashRpcType.healthCheckBatch ||
      method === ClashRpcType.load ||
      method === ClashRpcType.updateProvider ||
      method === ClashRpcType.updateGeoData ||
      method === ClashRpcType.validConfig
    ) {
      return this.sendOneShotRequest(method, params);
    }
    const prev = this.rpcTail;
    let release: () => void = () => {};
    this.rpcTail = new Promise<void>((resolve) => {
      release = resolve;
    });
    await prev;
    try {
      return await this.sendPersistentRequest(method, params);
    } finally {
      release();
    }
  }

  private async ensurePersistentRpcSocket(): Promise<socket.TCPSocket> {
    let port = await this.readIpcPort();
    if (port <= 0) {
      throw new Error('VPN服务未启动');
    }
    if (this.rpcSocket && this.rpcSocketPort === port) {
      return this.rpcSocket;
    }
    this.closePersistentRpcSocket();

    const client = socket.constructTCPSocketInstance();
    try {
      await tryConnectTcp(client, port, 3, 250);
    } catch (connErr) {
      try { client.close(); } catch (_) {}
      this.invalidateIpcPort();
      const freshPort = await this.readIpcPort(true);
      if (freshPort > 0 && freshPort !== port) {
        port = freshPort;
        const retryClient = socket.constructTCPSocketInstance();
        try {
          await tryConnectTcp(retryClient, port, 2, 200);
          this.rpcSocket = retryClient;
          this.rpcSocketPort = port;
          this.active = true;
          this.lastSocketAliveMs = Date.now();
          return retryClient;
        } catch (_) {
          try { retryClient.close(); } catch (_) {}
          this.invalidateIpcPort();
        }
      }
      this.active = false;
      const msg = formatErr(connErr as Object);
      const err = new Error(`核心连接失败: ${msg}`);
      this.notifyConnectionRefused(err);
      throw err;
    }
    this.rpcSocket = client;
    this.rpcSocketPort = port;
    this.active = true;
    this.lastSocketAliveMs = Date.now();
    return client;
  }

  private async sendPersistentRequest(
    method: number,
    params: (string | number | boolean)[]
  ): Promise<string | number | boolean | undefined> {
    for (let attempt = 0; attempt < 2; attempt++) {
      const client = await this.ensurePersistentRpcSocket();
      try {
        return await this.exchangeOnSocket(client, method, params, 12000);
      } catch (e) {
        this.closePersistentRpcSocket();
        const errObj = e instanceof Error ? e : new Error(formatErr(e as Object));
        const msg = errObj.message;
        if (attempt === 0 && (msg.includes('RPC 通信错误') || msg.includes('RPC 发送失败') || msg.includes('连接已断开'))) {
          continue;
        }
        throw errObj;
      }
    }
    throw new Error(`RPC 请求失败 (method=${method})`);
  }

  private exchangeOnSocket(
    client: socket.TCPSocket,
    method: number,
    params: (string | number | boolean)[],
    rpcTimeout: number
  ): Promise<string | number | boolean | undefined> {
    return new Promise((resolve, reject) => {
      const decoder = util.TextDecoder.create('utf-8');
      let fullMessage = '';
      let settled = false;
      let timeoutId: number | undefined;

      const cleanup = () => {
        if (timeoutId !== undefined) {
          clearTimeout(timeoutId);
          timeoutId = undefined;
        }
        try { client.off('message'); } catch (_) {}
        try { client.off('error'); } catch (_) {}
        try { client.off('close'); } catch (_) {}
      };

      const finishError = (err: Error) => {
        if (settled) return;
        settled = true;
        cleanup();
        reject(err);
      };

      client.on('message', (value: socket.SocketMessageInfo) => {
        if (settled) return;
        const chunk = decoder.decodeToString(new Uint8Array(value.message), { stream: true });
        fullMessage += chunk;
        const eofIdx = fullMessage.indexOf('EOF');
        if (eofIdx >= 0) {
          const payload = fullMessage.substring(0, eofIdx);
          this.lastSocketAliveMs = Date.now();
          settled = true;
          cleanup();
          this.ParseMessage(payload, resolve, reject);
        }
      });

      timeoutId = setTimeout(() => {
        hilog.warn(DOMAIN, TAG, 'RPC method=%{public}d timeout (%{public}dms)', method, rpcTimeout);
        this.closePersistentRpcSocket();
        finishError(new Error(`RPC 请求超时 (method=${method})`));
      }, rpcTimeout);

      client.on('error', (err: BusinessError) => {
        this.invalidateIpcPort();
        const msg = formatErr(err as Object);
        hilog.error(DOMAIN, TAG, 'RPC method=%{public}d socket error: %{public}s', method, msg);
        finishError(new Error(`RPC 通信错误: ${msg}`));
      });

      client.on('close', () => {
        this.closePersistentRpcSocket();
        finishError(new Error(`RPC 连接已断开 (method=${method})`));
      });

      client.send({ data: JSON.stringify({ method, params }) + '\n', encoding: 'utf-8' }).catch((sendErr: BusinessError) => {
        this.invalidateIpcPort();
        const msg = formatErr(sendErr as Object);
        hilog.error(DOMAIN, TAG, 'RPC method=%{public}d send failed: %{public}s', method, msg);
        finishError(new Error(`RPC 发送失败: ${msg}`));
      });
    });
  }

  private async sendOneShotRequest(
    method: number,
    params: (string | number | boolean)[] = []
  ): Promise<string | number | boolean | undefined> {
    const port = await this.readIpcPort();
    if (port <= 0) {
      hilog.warn(DOMAIN, TAG, 'RPC method=%{public}d IPC port not ready', method);
      throw new Error("VPN服务未启动");
    }

    return new Promise((resolve, reject) => {
      const client: socket.TCPSocket = socket.constructTCPSocketInstance();
      const decoder = util.TextDecoder.create('utf-8');
      let fullMessage = '';
      let settled = false;
      let timeoutId: number | undefined;

      const cleanup = () => {
        if (timeoutId !== undefined) {
          clearTimeout(timeoutId);
          timeoutId = undefined;
        }
        try { client.off('message'); } catch (_) {}
        try { client.off('error'); } catch (_) {}
        try { client.close(); } catch (_) {}
      };

      const finishError = (err: Error) => {
        if (settled) return;
        settled = true;
        cleanup();
        reject(err);
      };

      client.on('message', (value: socket.SocketMessageInfo) => {
        if (settled) return;
        const chunk = decoder.decodeToString(new Uint8Array(value.message), { stream: true });
        fullMessage += chunk;
        const eofIdx = fullMessage.indexOf('EOF');
        if (eofIdx >= 0) {
          const payload = fullMessage.substring(0, eofIdx);
          this.lastSocketAliveMs = Date.now();
          settled = true;
          cleanup();
          this.ParseMessage(payload, resolve, reject);
        }
      });

      const rpcTimeout = (method === ClashRpcType.healthCheckBatch || method === ClashRpcType.load) ? 30000 : 12000;
      timeoutId = setTimeout(() => {
        hilog.warn(DOMAIN, TAG, 'RPC method=%{public}d timeout (%{public}dms)', method, rpcTimeout);
        finishError(new Error(`RPC 请求超时 (method=${method})`));
      }, rpcTimeout);

      let phase: 'connect' | 'active' = 'connect';
      client.on('error', (err: BusinessError) => {
        if (phase === 'connect') {
          return;
        }
        this.invalidateIpcPort();
        const msg = formatErr(err as Object);
        hilog.error(DOMAIN, TAG, 'RPC method=%{public}d socket error: %{public}s', method, msg);
        finishError(new Error(`RPC 通信错误: ${msg}`));
      });

      const sendRequest = () => {
        if (settled) return;
        phase = 'active';
        this.active = true;
        client.send({ data: JSON.stringify({ method, params }) + '\n', encoding: 'utf-8' }).catch((sendErr: BusinessError) => {
          this.invalidateIpcPort();
          const msg = formatErr(sendErr as Object);
          hilog.error(DOMAIN, TAG, 'RPC method=%{public}d send failed: %{public}s', method, msg);
          finishError(new Error(`RPC 发送失败: ${msg}`));
        });
      };

      tryConnectTcp(client, port, 3, 300).then(() => {
        sendRequest();
      }).catch(async (connErr: Object) => {
        this.invalidateIpcPort();
        const freshPort = await this.readIpcPort(true);
        if (freshPort > 0 && freshPort !== port && !settled) {
          try {
            await tryConnectTcp(client, freshPort, 2, 200);
            sendRequest();
            return;
          } catch (_) {
            this.invalidateIpcPort();
          }
        }
        this.active = false;
        const msg = formatErr(connErr);
        const err = new Error(`核心连接失败: ${msg}`);
        hilog.error(DOMAIN, TAG, 'RPC method=%{public}d connect port=%{public}d failed: %{public}s', method, port, msg);
        this.notifyConnectionRefused(err);
        finishError(err);
      });
    });
  }

  async callbackRequest(
    method: number,
    params: (string | number | boolean)[] = [],
    callBack: (message: string) => void
  ): Promise<() => void> {
    const port = await this.readIpcPort();
    if (port <= 0) {
      throw new Error("VPN服务未启动");
    }

    return new Promise((resolve, reject) => {
      const tcp: socket.TCPSocket = socket.constructTCPSocketInstance();
      const decoder = util.TextDecoder.create('utf-8');
      let pending = '';
      let opened = false;

      tcp.on('message', (value: socket.SocketMessageInfo) => {
        pending += decoder.decodeToString(new Uint8Array(value.message), { stream: true });
        let eofIdx = pending.indexOf('EOF');
        while (eofIdx >= 0) {
          const element = pending.substring(0, eofIdx);
          pending = pending.substring(eofIdx + 3);
          if (element.length > 0) {
            try {
              const json = JSON.parse(element) as RpcResult;
              if (json.result !== undefined) {
                callBack(String(json.result));
              }
            } catch (e) {
              hilog.error(DOMAIN, TAG, 'callbackRequest parse error: %{public}s', formatErr(e as Object));
            }
          }
          eofIdx = pending.indexOf('EOF');
        }
      });

      tcp.on('error', (e: BusinessError) => {
        const msg = formatErr(e as Object);
        hilog.error(DOMAIN, TAG, 'callbackRequest socket error: %{public}s', msg);
        try { tcp.off('message'); } catch (_) {}
        try { tcp.off('error'); } catch (_) {}
        try { tcp.close(); } catch (_) {}
        if (!opened) {
          reject(new Error(msg));
        }
      });

      tryConnectTcp(tcp, port, 3, 300).then(() => {
        opened = true;
        tcp.send({ data: JSON.stringify({ method, params }) + '\n', encoding: 'utf-8' }).catch(() => {});
        resolve(() => {
          try { tcp.off('message'); } catch (_) {}
          try { tcp.off('error'); } catch (_) {}
          try { tcp.close(); } catch (_) {}
        });
      }).catch((e: Object) => {
        this.invalidateIpcPort();
        const msg = formatErr(e);
        const err = new Error(`日志通道连接失败: ${msg}`);
        hilog.error(DOMAIN, TAG, 'callbackRequest connect error: %{public}s', msg);
        this.notifyConnectionRefused(err);
        reject(err);
      });
    });
  }
}

async function tryConnectTcp(
  client: socket.TCPSocket,
  port: number,
  retries: number,
  delayMs: number
): Promise<void> {
  for (let attempt = 1; attempt <= retries; attempt++) {
    try {
      await client.connect({
        address: { address: '127.0.0.1', port: port, family: 1 },
        timeout: 1500
      });
      return;
    } catch (e) {
      if (attempt < retries) {
        await new Promise<void>((r: Function) => { setTimeout(r, delayMs); });
      } else {
        throw new Error(formatErr(e as Object));
      }
    }
  }
}

export default new SocketProxyService();

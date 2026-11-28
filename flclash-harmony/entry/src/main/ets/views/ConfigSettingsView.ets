import { common } from '@kit.AbilityKit';
import { Dns, DnsEnhancedMode, LogLevel, RouteMode, Tun, TunStack } from 'proxy_core';
import { DesignTokens, SubPageHeader } from '../components/DesignComponents';
import { FlClashController } from '../service/FlClashController';
import { SettingsStore } from '../service/SettingsStore';
import { ThemePalette, ThemeService } from '../service/ThemeService';

@Component
export struct ConfigSettingsView {
  onBack: () => void = () => {};

  @StorageProp('themeId') themeId: string = 'indigo';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('pureBlack') pureBlack: boolean = false;

  @State mixedPort: string = '7890';
  @State allowLan: boolean = true;
  @State ipv6: boolean = true;
  @State unifiedDelay: boolean = true;
  @State tcpConcurrent: boolean = false;
  @State logLevel: LogLevel = LogLevel.Warning;
  @State tunStack: TunStack = TunStack.System;
  @State tunMtu: string = '1400';
  @State bypassPrivate: boolean = true;
  @State overrideDns: boolean = false;
  @State dnsEnhancedMode: DnsEnhancedMode = DnsEnhancedMode.FakeIp;
  @State dnsNameservers: string = 'https://doh.pub/dns-query,https://dns.alidns.com/dns-query';
  @State overrideSniffer: boolean = false;
  @State testUrl: string = 'https://www.gstatic.com/generate_204';
  @State saving: boolean = false;

  private controller: FlClashController = FlClashController.get();

  aboutToAppear(): void {
    const s = SettingsStore.cached();
    const cfg = SettingsStore.parseClashConfig(s);
    this.mixedPort = `${cfg['mixed-port'] ?? 7890}`;
    this.allowLan = cfg['allow-lan'];
    this.ipv6 = cfg.ipv6;
    this.unifiedDelay = cfg['unified-delay'] ?? true;
    this.tcpConcurrent = cfg['tcp-concurrent'] ?? false;
    this.logLevel = cfg['log-level'] ?? LogLevel.Warning;
    this.tunStack = cfg.tun?.stack ?? TunStack.System;
    this.tunMtu = `${cfg.tun?.mtu ?? 1400}`;
    this.bypassPrivate = (cfg['route-mode'] ?? RouteMode.Config) === RouteMode.BypassPrivate;
    this.overrideDns = cfg.overrideDns;
    this.dnsEnhancedMode = cfg.dns?.['enhanced-mode'] ?? DnsEnhancedMode.FakeIp;
    if (cfg.dns?.nameserver && cfg.dns.nameserver.length > 0) {
      this.dnsNameservers = cfg.dns.nameserver.join(',');
    }
    this.overrideSniffer = cfg.overrideSniffer;
    this.testUrl = s.testUrl;
  }

  private palette(): ThemePalette {
    return ThemeService.getPalette(this.themeId, this.isDark, this.pureBlack);
  }

  private async handleSave(): Promise<void> {
    if (this.saving) {
      return;
    }
    this.saving = true;
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      const s = SettingsStore.cached();
      const cfg = SettingsStore.parseClashConfig(s);
      const parsedPort = parseInt(this.mixedPort, 10);
      if (Number.isNaN(parsedPort) || parsedPort < 1 || parsedPort > 65535) {
        this.toast('混合代理端口须为 1-65535 之间的整数');
        return;
      }
      cfg['mixed-port'] = parsedPort;
      cfg['allow-lan'] = this.allowLan;
      cfg.ipv6 = this.ipv6;
      cfg['unified-delay'] = this.unifiedDelay;
      cfg['tcp-concurrent'] = this.tcpConcurrent;
      cfg['log-level'] = this.logLevel;
      cfg['route-mode'] = this.bypassPrivate ? RouteMode.BypassPrivate : RouteMode.Config;
      cfg.overrideDns = this.overrideDns;
      cfg.overrideSniffer = this.overrideSniffer;
      if (cfg.sniffer) {
        cfg.sniffer.enable = this.overrideSniffer;
      }

      const parsedMtu = parseInt(this.tunMtu, 10);
      if (Number.isNaN(parsedMtu) || parsedMtu < 1280 || parsedMtu > 65535) {
        this.toast('TUN MTU 须为 1280-65535 之间的整数');
        return;
      }
      const tun = cfg.tun ?? new Tun();
      tun.enable = true;
      tun.stack = this.tunStack;
      tun.mtu = parsedMtu;
      cfg.tun = tun;

      const dns = cfg.dns ?? new Dns();
      dns.enable = true;
      dns.ipv6 = this.ipv6;
      dns['enhanced-mode'] = this.dnsEnhancedMode;
      const nsList = this.dnsNameservers.split(',').map((item: string) => item.trim()).filter((item: string) => item.length > 0);
      if (nsList.length > 0) {
        dns.nameserver = nsList;
      }
      cfg.dns = dns;

      s.testUrl = this.testUrl.trim().length > 0 ? this.testUrl.trim() : 'https://www.gstatic.com/generate_204';
      s.clashConfigJson = JSON.stringify(cfg);
      await SettingsStore.save(context, s);
      await this.controller.restartVpnIfRunning();
      this.toast('配置已保存并应用');
    } catch (error) {
      const err = error as Error;
      this.toast(`保存失败: ${err.message}`);
    } finally {
      this.saving = false;
    }
  }

  private toast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2000 });
    } catch (_) {
      // ignore
    }
  }

  @Builder
  SwitchRow(label: string, desc: string, isOn: boolean, onChange: (val: boolean) => void) {
    Row({ space: 10 }) {
      Column({ space: 2 }) {
        Text(label)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textPrimary)
        Text(desc)
          .fontSize(11)
          .fontColor(this.palette().textSecondary)
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      Toggle({ type: ToggleType.Switch, isOn: isOn })
        .selectedColor(this.palette().primary)
        .onChange(onChange)
    }
    .width('100%')
  }

  @Builder
  HeaderTrailing() {
    Button({ type: ButtonType.Capsule }) {
      Row({ space: 4 }) {
        if (this.saving) {
          LoadingProgress().width(14).height(14).color(this.palette().onPrimary)
        } else {
          SymbolGlyph($r('sys.symbol.checkmark'))
            .fontSize(14)
            .fontColor([this.palette().onPrimary])
        }
        Text(this.saving ? '应用中' : '保存')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().onPrimary)
      }
      .padding({ left: 14, right: 14, top: 7, bottom: 7 })
    }
    .constraintSize({ minHeight: 36 })
    .backgroundColor(this.palette().primary)
    .onClick(() => {
      this.handleSave();
    })
  }

  build() {
    Column({ space: 10 }) {
      SubPageHeader({
        title: '基本与网络配置',
        primaryColor: this.palette().primary,
        textPrimaryColor: this.palette().textPrimary,
        chipBgColor: this.palette().chipBg,
        onBack: this.onBack,
        trailing: () => {
          this.HeaderTrailing();
        }
      })

      Scroll() {
        Column({ space: 14 }) {
          Column({ space: 12 }) {
            Text('常规与内核')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().primary)
              .width('100%')

            Row({ space: 10 }) {
              Text('混合代理端口')
                .fontSize(14)
                .fontColor(this.palette().textPrimary)
                .layoutWeight(1)
              TextInput({ text: this.mixedPort })
                .width(100)
                .constraintSize({ minHeight: 38 })
                .fontSize(14)
                .type(InputType.Number)
                .fontColor(this.palette().textPrimary)
                .backgroundColor(this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_SM)
                .onChange((v: string) => { this.mixedPort = v; })
            }
            .width('100%')

            Row({ space: 10 }) {
              Text('测速 URL')
                .fontSize(14)
                .fontColor(this.palette().textPrimary)
              TextInput({ text: this.testUrl })
                .layoutWeight(1)
                .constraintSize({ minHeight: 38 })
                .fontSize(12)
                .fontColor(this.palette().textPrimary)
                .backgroundColor(this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_SM)
                .onChange((v: string) => { this.testUrl = v; })
            }
            .width('100%')

            this.SwitchRow('允许局域网连接', '允许同局域网其他设备通过本机端口代理', this.allowLan, (v: boolean) => { this.allowLan = v; })
            this.SwitchRow('IPv6', '启用 IPv6 路由与 AAAA 解析', this.ipv6, (v: boolean) => { this.ipv6 = v; })
            this.SwitchRow('统一延迟', '去除握手阶段误差以反映真实延迟', this.unifiedDelay, (v: boolean) => { this.unifiedDelay = v; })
            this.SwitchRow('TCP 并发', '同时尝试所有解析到的 IP 并取最快连接', this.tcpConcurrent, (v: boolean) => { this.tcpConcurrent = v; })

            Row({ space: 8 }) {
              Text('日志级别')
                .fontSize(14)
                .fontColor(this.palette().textPrimary)
              Blank()
              ForEach([LogLevel.Info, LogLevel.Warning, LogLevel.Error, LogLevel.Debug], (lv: LogLevel) => {
                Text(lv)
                  .fontSize(11)
                  .fontColor(this.logLevel === lv ? this.palette().onPrimary : this.palette().textPrimary)
                  .backgroundColor(this.logLevel === lv ? this.palette().primary : this.palette().chipBg)
                  .borderRadius(DesignTokens.RADIUS_SM)
                  .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                  .onClick(() => { this.logLevel = lv; })
              }, (lv: LogLevel) => lv)
            }
            .width('100%')
          }
          .width('100%')
          .padding(16)
          .borderRadius(DesignTokens.RADIUS_XL)
          .backgroundColor(this.palette().cardBg)
          .border({ width: 1, color: this.palette().divider })

          Column({ space: 12 }) {
            Text('TUN 虚拟网卡')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().primary)
              .width('100%')

            Row({ space: 8 }) {
              Text('TUN 协议栈')
                .fontSize(14)
                .fontColor(this.palette().textPrimary)
              Blank()
              ForEach([TunStack.Mixed, TunStack.Gvisor, TunStack.System], (st: TunStack) => {
                Text(st)
                  .fontSize(12)
                  .fontColor(this.tunStack === st ? this.palette().onPrimary : this.palette().textPrimary)
                  .backgroundColor(this.tunStack === st ? this.palette().primary : this.palette().chipBg)
                  .borderRadius(DesignTokens.RADIUS_SM)
                  .padding({ left: 10, right: 10, top: 5, bottom: 5 })
                  .onClick(() => { this.tunStack = st; })
              }, (st: TunStack) => st)
            }
            .width('100%')

            Row({ space: 10 }) {
              Text('TUN MTU (1280-65535)')
                .fontSize(14)
                .fontColor(this.palette().textPrimary)
                .layoutWeight(1)
              TextInput({ text: this.tunMtu })
                .width(100)
                .constraintSize({ minHeight: 38 })
                .fontSize(14)
                .type(InputType.Number)
                .fontColor(this.palette().textPrimary)
                .backgroundColor(this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_SM)
                .onChange((v: string) => { this.tunMtu = v; })
            }
            .width('100%')

            this.SwitchRow('绕过私有网段', '路由表跳过内网/保留 IP 段', this.bypassPrivate, (v: boolean) => { this.bypassPrivate = v; })
          }
          .width('100%')
          .padding(16)
          .borderRadius(DesignTokens.RADIUS_XL)
          .backgroundColor(this.palette().cardBg)
          .border({ width: 1, color: this.palette().divider })

          Column({ space: 12 }) {
            Text('DNS 与嗅探覆写')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().primary)
              .width('100%')

            this.SwitchRow('覆写 DNS', '忽略订阅自带 DNS，使用下方自定义配置', this.overrideDns, (v: boolean) => { this.overrideDns = v; })

            if (this.overrideDns) {
              Row({ space: 8 }) {
                Text('DNS 模式')
                  .fontSize(14)
                  .fontColor(this.palette().textPrimary)
                Blank()
                ForEach([DnsEnhancedMode.FakeIp, DnsEnhancedMode.Mapping, DnsEnhancedMode.None], (em: DnsEnhancedMode) => {
                  Text(em)
                    .fontSize(11)
                    .fontColor(this.dnsEnhancedMode === em ? this.palette().onPrimary : this.palette().textPrimary)
                    .backgroundColor(this.dnsEnhancedMode === em ? this.palette().primary : this.palette().chipBg)
                    .borderRadius(DesignTokens.RADIUS_SM)
                    .padding({ left: 9, right: 9, top: 5, bottom: 5 })
                    .onClick(() => { this.dnsEnhancedMode = em; })
                }, (em: DnsEnhancedMode) => em)
              }
              .width('100%')

              Text('Nameserver（逗号分隔）')
                .fontSize(12)
                .fontColor(this.palette().textSecondary)
                .width('100%')
              TextInput({ text: this.dnsNameservers })
                .constraintSize({ minHeight: 42 })
                .fontSize(12)
                .fontColor(this.palette().textPrimary)
                .backgroundColor(this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_SM)
                .onChange((v: string) => { this.dnsNameservers = v; })
            }

            this.SwitchRow('覆写域名嗅探 (Sniffer)', '对 TLS/HTTP/QUIC 流量进行域名嗅探还原', this.overrideSniffer, (v: boolean) => { this.overrideSniffer = v; })
          }
          .width('100%')
          .padding(16)
          .borderRadius(DesignTokens.RADIUS_XL)
          .backgroundColor(this.palette().cardBg)
          .border({ width: 1, color: this.palette().divider })
        }
        .width('100%')
        .constraintSize({ maxWidth: 680 })
        .padding({ left: 16, right: 16, bottom: 28 })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
      .align(Alignment.Top)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().pageBg)
  }
}

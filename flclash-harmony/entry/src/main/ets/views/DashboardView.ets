import { common } from '@kit.AbilityKit';
import { curves } from '@kit.ArkUI';
import { formatErrorMessage, ProxyGroup, ProxyMode } from 'proxy_core';
import { FlClashController, TrafficPoint } from '../service/FlClashController';
import { SettingsStore } from '../service/SettingsStore';
import { ThemePalette, ThemeService } from '../service/ThemeService';
import { DesignTokens } from '../components/DesignComponents';
import { TrafficCurveChart } from '../components/TrafficCurveChart';
import { formatBytes, formatDateTimeWithSeconds, formatDuration, formatSpeed } from '../utils/FormatUtils';

interface ModeTabItem {
  mode: ProxyMode;
  label: string;
  desc: string;
}

@Component
struct VpnPulseDot {
  @Prop @Watch('syncPulse') vpnRunning: boolean = false;
  @Prop @Watch('syncPulse') vpnBusy: boolean = false;
  @Prop activeColor: string = '#10B981';
  @Prop busyColor: string = '#D97706';
  @Prop idleColor: string = '#64748B';

  @StorageProp('appForeground') @Watch('syncPulse') appForeground: boolean = true;
  @State pulseScale: number = 1;
  @State pulseOpacity: number = 0;
  private isVisible: boolean = true;
  private pulsing: boolean = false;

  aboutToAppear(): void {
    this.syncPulse();
  }

  aboutToDisappear(): void {
    this.stopPulse();
  }

  private stopPulse(): void {
    if (!this.pulsing) {
      return;
    }
    this.pulsing = false;
    try {
      this.getUIContext().animateTo({ duration: 150, iterations: 1, curve: Curve.EaseOut }, () => {
        this.pulseScale = 1;
        this.pulseOpacity = 0;
      });
    } catch (_) {
      this.pulseScale = 1;
      this.pulseOpacity = 0;
    }
  }

  syncPulse(): void {
    const shouldPulse = this.vpnBusy && this.isVisible && this.appForeground;
    if (!shouldPulse) {
      this.stopPulse();
      return;
    }
    if (this.pulsing) {
      return;
    }
    this.pulsing = true;
    this.pulseScale = 1;
    this.pulseOpacity = 0.55;
    try {
      this.getUIContext().animateTo({
        duration: 900,
        iterations: 3,
        playMode: PlayMode.Alternate,
        curve: Curve.EaseInOut,
        onFinish: () => {
          this.pulsing = false;
          this.pulseScale = 1;
          this.pulseOpacity = 0;
        }
      }, () => {
        this.pulseScale = 1.85;
        this.pulseOpacity = 0;
      });
    } catch (_) {
      this.pulsing = false;
    }
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.vpnRunning || this.vpnBusy) {
        Circle({ width: 10, height: 10 })
          .fill(this.vpnBusy ? this.busyColor : this.activeColor)
          .scale({ x: this.pulseScale, y: this.pulseScale })
          .opacity(this.pulseOpacity)
      }
      Circle({ width: 10, height: 10 })
        .fill(this.vpnBusy ? this.busyColor : (this.vpnRunning ? this.activeColor : this.idleColor))
    }
    .width(18)
    .height(18)
    .renderGroup(true)
    .onVisibleAreaChange([0.0, 0.1], (visible: boolean, ratio: number) => {
      const next = visible && ratio > 0;
      if (next !== this.isVisible) {
        this.isVisible = next;
        this.syncPulse();
      }
    })
  }
}

@Component
struct VpnDurationText {
  @Prop vpnRunning: boolean = false;
  @Prop textColor: string = '#64748B';
  @StorageProp('vpnDurationSec') vpnDurationSec: number = 0;

  build() {
    Text(this.vpnRunning ? formatDuration(this.vpnDurationSec) : '00:00:00')
      .fontSize(15)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.textColor)
  }
}

@Component
struct HeroConnSubText {
  @Prop coreVersion: string = 'mihomo';
  @Prop textColor: string = '#64748B';
  @StorageProp('connectionCount') connectionCount: number = 0;

  build() {
    Text(`内核 ${this.coreVersion} · 活跃连接 ${this.connectionCount}`)
      .fontSize(13)
      .fontColor(this.textColor)
      .opacity(0.9)
  }
}

@Component
struct QuickConnCountText {
  @Prop textColor: string = '#181B20';
  @StorageProp('connectionCount') connectionCount: number = 0;

  build() {
    Text(`${this.connectionCount}`)
      .fontSize(20)
      .fontWeight(FontWeight.Bold)
      .fontColor(this.textColor)
  }
}

@Component
struct LiveTrafficCard {
  @Prop primaryColor: string = '#6750A4';
  @Prop successColor: string = '#10B981';
  @Prop textPrimaryColor: string = '#181B20';
  @Prop textSecondaryColor: string = '#64748B';
  @Prop surfaceVariantColor: string = '#EAEFF7';
  @Prop cardBgColor: string = '#FFFFFF';
  @Prop dividerColor: string = '#E2E8F0';
  @Prop vpnRunning: boolean = false;

  @StorageProp('speedUp') speedUp: number = 0;
  @StorageProp('speedDown') speedDown: number = 0;
  @StorageProp('totalUp') totalUp: number = 0;
  @StorageProp('totalDown') totalDown: number = 0;
  @StorageProp('trafficRevision') @Watch('onTrafficTick') trafficRevision: number = 0;

  @State peakDown: number = 0;
  @State peakUp: number = 0;
  private controller: FlClashController = FlClashController.get();

  aboutToAppear(): void {
    this.onTrafficTick();
  }

  onTrafficTick(): void {
    const history: TrafficPoint[] = this.controller.getTrafficHistory();
    let maxDown = 0;
    let maxUp = 0;
    for (let i = 0; i < history.length; i++) {
      if (history[i].down > maxDown) {
        maxDown = history[i].down;
      }
      if (history[i].up > maxUp) {
        maxUp = history[i].up;
      }
    }
    this.peakDown = maxDown;
    this.peakUp = maxUp;
  }

  build() {
    Column({ space: 12 }) {
      Row() {
        Text('实时流量')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.textSecondaryColor)
        Blank()
        Text(`总计 ↑${formatBytes(this.totalUp)}  ↓${formatBytes(this.totalDown)}`)
          .fontSize(12)
          .fontColor(this.textSecondaryColor)
      }
      .width('100%')

      Row({ space: 12 }) {
        Column({ space: 3 }) {
          Row({ space: 6 }) {
            Circle({ width: 7, height: 7 })
              .fill(this.primaryColor)
            Text('下载')
              .fontSize(12)
              .fontColor(this.textSecondaryColor)
          }
          Text(formatSpeed(this.speedDown))
            .fontSize(19)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.primaryColor)
            .maxLines(1)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)

        Column({ space: 3 }) {
          Row({ space: 6 }) {
            Circle({ width: 7, height: 7 })
              .fill(this.successColor)
            Text('上传')
              .fontSize(12)
              .fontColor(this.textSecondaryColor)
          }
          Text(formatSpeed(this.speedUp))
            .fontSize(19)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.textPrimaryColor)
            .maxLines(1)
        }
        .layoutWeight(1)
        .alignItems(HorizontalAlign.Start)
      }
      .width('100%')

      Column() {
        TrafficCurveChart({
          primaryColor: this.primaryColor,
          uploadColor: this.successColor,
          gridColor: this.dividerColor,
          labelColor: this.textSecondaryColor,
          vpnRunning: this.vpnRunning
        })
      }
      .width('100%')
      .height(114)
      .padding({ left: 8, right: 8, top: 6, bottom: 4 })
      .borderRadius(DesignTokens.RADIUS_MD)
      .backgroundColor(this.surfaceVariantColor)

      Row() {
        Text(this.vpnRunning ? '最近 30 秒速度曲线' : '启动代理后实时绘制流量曲线')
          .fontSize(11)
          .fontColor(this.textSecondaryColor)
        Blank()
        Text(`峰值 ↓${formatSpeed(this.peakDown)}  ↑${formatSpeed(this.peakUp)}`)
          .fontSize(11)
          .fontColor(this.textSecondaryColor)
      }
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .borderRadius(DesignTokens.RADIUS_XL)
    .backgroundColor(this.cardBgColor)
    .border({ width: 1, color: this.dividerColor })
  }
}

@Component
export struct DashboardView {
  @Prop isWide: boolean = false;
  onJumpToTab: (index: number) => void = () => {};
  onOpenPage: (pageName: string) => void = () => {};

  @StorageProp('themeId') themeId: string = 'indigo';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('pureBlack') pureBlack: boolean = false;
  @StorageProp('vpnRunning') vpnRunning: boolean = false;
  @StorageProp('vpnBusy') vpnBusy: boolean = false;
  @StorageProp('outboundIp') outboundIp: string = '--';
  @StorageProp('outboundCountry') outboundCountry: string = '';
  @StorageProp('outboundCountryCode') outboundCountryCode: string = '';
  @StorageProp('outboundRegion') outboundRegion: string = '';
  @StorageProp('outboundIsp') outboundIsp: string = '';
  @StorageProp('outboundIpType') outboundIpType: string = '';
  @StorageProp('outboundTrustScore') outboundTrustScore: number = -1;
  @StorageProp('ipChecking') ipChecking: boolean = false;
  @StorageProp('ipError') ipError: boolean = false;
  @StorageProp('coreVersion') coreVersion: string = 'mihomo';
  @StorageProp('activeProfileName') activeProfileName: string = '';
  @StorageProp('activeProfileUpdatedAt') activeProfileUpdatedAt: number = 0;
  @StorageProp('lastSubscriptionRefreshTime') lastSubscriptionRefreshTime: number = 0;
  @StorageProp('currentMode') currentMode: ProxyMode = ProxyMode.Rule;
  @StorageProp('proxiesRevision') @Watch('onProxiesChanged') proxiesRevision: number = 0;
  @StorageLink('hideIp') hideIp: boolean = false;

  @State mainGroupName: string = '';
  @State mainGroupNow: string = '';
  @State ipv6Enabled: boolean = true;
  @State onlyProxyTraffic: boolean = true;
  @State quickPressed: number = -1;
  @State heroBtnPressed: boolean = false;
  @State profileStripPressed: boolean = false;
  @State logBtnPressed: boolean = false;

  private controller: FlClashController = FlClashController.get();

  aboutToAppear(): void {
    this.syncLocalSettings();
    this.onProxiesChanged();
    if (this.outboundIp === '--' && !this.ipChecking) {
      this.handleRefreshIp(false);
    }
  }

  private syncLocalSettings(): void {
    const settings = SettingsStore.cached();
    const cfg = SettingsStore.parseClashConfig(settings);
    this.ipv6Enabled = cfg.ipv6;
    this.onlyProxyTraffic = settings.onlyProxyTraffic;
  }

  private resolveChainNow(groups: ProxyGroup[], startGroup: ProxyGroup): string {
    let current = startGroup.now;
    for (let depth = 0; depth < 4 && current.length > 0; depth++) {
      let nextGroup: ProxyGroup | undefined = undefined;
      for (let i = 0; i < groups.length; i++) {
        if (groups[i].name === current) {
          nextGroup = groups[i];
          break;
        }
      }
      if (!nextGroup || nextGroup.now.length === 0 || nextGroup.now === current) {
        break;
      }
      current = nextGroup.now;
    }
    return current;
  }

  onProxiesChanged(): void {
    const groups: ProxyGroup[] = this.controller.getCachedProxyGroups();
    if (groups.length > 0) {
      this.mainGroupName = groups[0].name;
      this.mainGroupNow = this.resolveChainNow(groups, groups[0]);
    } else {
      this.mainGroupName = '';
      this.mainGroupNow = '';
    }
  }

  private palette(): ThemePalette {
    return ThemeService.getPalette(this.themeId, this.isDark, this.pureBlack);
  }

  private modeItems(): ModeTabItem[] {
    return [
      { mode: ProxyMode.Rule, label: '规则', desc: '按分流规则' },
      { mode: ProxyMode.Global, label: '全局', desc: '全部走代理' },
      { mode: ProxyMode.Direct, label: '直连', desc: '全部直连' }
    ];
  }

  private async handleToggleVpn(): Promise<void> {
    if (this.vpnBusy) {
      return;
    }
    try {
      await this.controller.toggleVpn();
    } catch (error) {
      this.toast(formatErrorMessage(error as Object, 'VPN 切换失败'));
    }
  }

  private async handleSwitchMode(mode: ProxyMode): Promise<void> {
    const prevMode = this.currentMode;
    this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.78) }, () => {
      AppStorage.setOrCreate('currentMode', mode);
    });
    try {
      await this.controller.setOutboundMode(mode);
    } catch (error) {
      this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.78) }, () => {
        AppStorage.setOrCreate('currentMode', prevMode);
      });
      this.toast(formatErrorMessage(error as Object, '切换代理模式失败'));
    }
  }

  private async handleToggleIpv6(isOn: boolean): Promise<void> {
    const prev = this.ipv6Enabled;
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      const settings = SettingsStore.cached();
      const cfg = SettingsStore.parseClashConfig(settings);
      cfg.ipv6 = isOn;
      if (cfg.dns) {
        cfg.dns.ipv6 = isOn;
      }
      settings.clashConfigJson = JSON.stringify(cfg);
      this.ipv6Enabled = isOn;
      await SettingsStore.save(context, settings);
      await this.controller.restartVpnIfRunning();
    } catch (error) {
      this.ipv6Enabled = prev;
      this.toast(formatErrorMessage(error as Object, '切换 IPv6 失败'));
    }
  }

  private async handleToggleOnlyProxy(isOn: boolean): Promise<void> {
    const prev = this.onlyProxyTraffic;
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      const settings = SettingsStore.cached();
      settings.onlyProxyTraffic = isOn;
      this.onlyProxyTraffic = isOn;
      await SettingsStore.save(context, settings);
    } catch (error) {
      this.onlyProxyTraffic = prev;
      this.toast(formatErrorMessage(error as Object, '保存设置失败'));
    }
  }

  private async handleRefreshIp(flush: boolean = true): Promise<void> {
    if (this.ipChecking) {
      return;
    }
    try {
      await this.controller.refreshIpInfo(flush);
    } catch (error) {
      this.toast(formatErrorMessage(error as Object, 'IP 刷新失败'));
    }
  }

  private locationSubtitle(): string {
    if (this.ipError) {
      return '请检查网络连接后点击刷新';
    }
    const parts: string[] = [];
    if (this.outboundCountry.length > 0) {
      parts.push(this.outboundCountry);
    }
    if (this.outboundRegion.length > 0) {
      parts.push(this.outboundRegion);
    }
    if (parts.length > 0) {
      return parts.join(' · ');
    }
    return this.ipChecking ? '正在探测出口国家与地区...' : '未知地区';
  }

  private ipHeadline(): string {
    if (this.hideIp) {
      return '•••.•••.•••.•••';
    }
    if (this.outboundIp !== '--' && this.outboundIp.length > 0) {
      return this.outboundIp;
    }
    if (this.ipChecking) {
      return '正在检测...';
    }
    if (this.ipError) {
      return '检测失败';
    }
    return '--';
  }

  private latestSubRefreshMs(): number {
    return this.activeProfileUpdatedAt > 0 ? this.activeProfileUpdatedAt : this.lastSubscriptionRefreshTime;
  }

  private toast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2200 });
    } catch (_) {
      // ignore
    }
  }

  @Builder
  HeroStatusCard(p: ThemePalette) {
    Column({ space: 14 }) {
      Row() {
        Row({ space: 7 }) {
          VpnPulseDot({
            vpnRunning: this.vpnRunning,
            vpnBusy: this.vpnBusy,
            activeColor: p.success,
            busyColor: p.warning,
            idleColor: p.textSecondary
          })
          Text(this.vpnBusy ? '切换中...' : (this.vpnRunning ? '代理运行中' : '未连接'))
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.vpnRunning ? p.onPrimaryContainer : p.textPrimary)
        }
        .backgroundColor(this.vpnRunning ? p.surfaceBg : p.chipBg)
        .borderRadius(DesignTokens.RADIUS_PILL)
        .padding({ left: 10, right: 12, top: 5, bottom: 5 })

        Blank()

        VpnDurationText({
          vpnRunning: this.vpnRunning,
          textColor: this.vpnRunning ? p.onPrimaryContainer : p.textSecondary
        })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row({ space: 12 }) {
        Stack({ alignContent: Alignment.Center }) {
          SymbolGlyph(this.vpnRunning ? $r('sys.symbol.checkmark_shield_fill') : $r('sys.symbol.folder_fill'))
            .fontSize(20)
            .fontColor([p.primary])
        }
        .width(42)
        .height(42)
        .borderRadius(DesignTokens.RADIUS_MD)
        .backgroundColor(this.vpnRunning ? p.primaryContainer : p.cardBg)

        Column({ space: 4 }) {
          Text(this.activeProfileName.length > 0 ? this.activeProfileName : '尚未选择订阅配置')
            .fontSize(18)
            .fontWeight(FontWeight.Bold)
            .fontColor(p.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
          HeroConnSubText({
            coreVersion: this.coreVersion,
            textColor: p.textSecondary
          })
          Row({ space: 6 }) {
            SymbolGlyph($r('sys.symbol.clock'))
              .fontSize(14)
              .fontColor([p.primary])
            Text(this.latestSubRefreshMs() > 0
              ? `订阅刷新 ${formatDateTimeWithSeconds(this.latestSubRefreshMs())}`
              : '订阅刷新 暂无记录')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(p.textPrimary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        SymbolGlyph($r('sys.symbol.chevron_right'))
          .fontSize(15)
          .fontColor([p.textSecondary])
      }
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })
      .borderRadius(DesignTokens.RADIUS_LG)
      .backgroundColor(this.vpnRunning ? p.surfaceBg : p.surfaceVariant)
      .scale({ x: this.profileStripPressed ? 0.98 : 1, y: this.profileStripPressed ? 0.98 : 1 })
      .animation({ duration: 130, curve: Curve.FastOutSlowIn })
      .onTouch((ev: TouchEvent) => {
        if (ev.type === TouchType.Down) {
          this.profileStripPressed = true;
        } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
          this.profileStripPressed = false;
        }
      })
      .onClick(() => {
        this.onJumpToTab(2);
      })

      Button({ type: ButtonType.Capsule }) {
        Row({ space: 8 }) {
          if (this.vpnBusy) {
            LoadingProgress()
              .width(18)
              .height(18)
              .color(this.vpnRunning ? p.primary : p.onPrimary)
          } else {
            SymbolGlyph($r('sys.symbol.power_circle_fill'))
              .fontSize(18)
              .fontColor([this.vpnRunning ? p.primary : p.onPrimary])
          }
          Text(this.vpnBusy ? '正在切换...' : (this.vpnRunning ? '停止代理' : '启动代理'))
            .fontSize(15)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.vpnRunning ? p.primary : p.onPrimary)
        }
        .justifyContent(FlexAlign.Center)
        .width('100%')
      }
      .width('100%')
      .constraintSize({ minHeight: 48 })
      .backgroundColor(this.vpnRunning ? p.surfaceBg : p.primary)
      .shadow(this.vpnRunning
        ? { radius: 0, color: '#00000000' }
        : { radius: 10, color: '#22000000', offsetY: 3 })
      .scale({ x: this.heroBtnPressed ? 0.96 : 1, y: this.heroBtnPressed ? 0.96 : 1 })
      .animation({ duration: 130, curve: Curve.FastOutSlowIn })
      .onTouch((ev: TouchEvent) => {
        if (ev.type === TouchType.Down) {
          this.heroBtnPressed = true;
        } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
          this.heroBtnPressed = false;
        }
      })
      .onClick(() => {
        this.handleToggleVpn();
      })
    }
    .width('100%')
    .padding(16)
    .borderRadius(DesignTokens.RADIUS_XL)
    .backgroundColor(this.vpnRunning ? p.primaryContainer : p.cardBg)
    .border({ width: 1, color: this.vpnRunning ? p.primary : p.divider })
    .animation({ duration: 240, curve: Curve.FastOutSlowIn })
  }

  @Builder
  OutboundNetworkCard(p: ThemePalette) {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Text('出口网络')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(p.textSecondary)

        Text(this.vpnRunning ? '代理出口' : '直连网络')
          .fontSize(11)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.vpnRunning ? p.success : p.textSecondary)
          .backgroundColor(p.chipBg)
          .borderRadius(DesignTokens.RADIUS_SM)
          .padding({ left: 8, right: 8, top: 3, bottom: 3 })

        Blank()

        Row({ space: 4 }) {
          SymbolGlyph(this.hideIp ? $r('sys.symbol.eye') : $r('sys.symbol.eye_slash'))
            .fontSize(13)
            .fontColor([p.textSecondary])
          Text(this.hideIp ? '显示' : '隐藏')
            .fontSize(11)
            .fontColor(p.textSecondary)
        }
        .constraintSize({ minHeight: 32 })
        .backgroundColor(p.chipBg)
        .borderRadius(DesignTokens.RADIUS_PILL)
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .onClick(() => {
          this.hideIp = !this.hideIp;
        })

        Row({ space: 4 }) {
          SymbolGlyph($r('sys.symbol.arrow_clockwise'))
            .fontSize(13)
            .fontColor([this.ipChecking ? p.textSecondary : p.primary])
          Text(this.ipChecking ? '检测中' : '刷新')
            .fontSize(11)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.ipChecking ? p.textSecondary : p.primary)
        }
        .constraintSize({ minHeight: 32 })
        .backgroundColor(p.chipBg)
        .borderRadius(DesignTokens.RADIUS_PILL)
        .padding({ left: 10, right: 10, top: 6, bottom: 6 })
        .onClick(() => {
          this.handleRefreshIp(true);
        })
      }
      .width('100%')

      Row({ space: 12 }) {
        Column() {
          if (this.ipChecking) {
            LoadingProgress()
              .width(24)
              .height(24)
              .color(p.primary)
          } else {
            Text(this.outboundCountryCode.length > 0 ? this.outboundCountryCode : (this.ipError ? '!' : 'IP'))
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(this.ipError ? p.danger : p.primary)
          }
        }
        .width(48)
        .height(48)
        .borderRadius(DesignTokens.RADIUS_MD)
        .backgroundColor(p.chipBg)
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
        .onClick(() => {
          this.handleRefreshIp(true);
        })

        Column({ space: 4 }) {
          Text(this.ipHeadline())
            .fontSize(19)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.ipError ? p.danger : p.textPrimary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
            .copyOption(CopyOptions.LocalDevice)

          Text(this.locationSubtitle())
            .fontSize(12)
            .fontColor(p.textSecondary)
            .maxLines(1)
            .textOverflow({ overflow: TextOverflow.Ellipsis })
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      if (this.outboundCountry.length > 0 || this.outboundIpType.length > 0 || this.outboundIsp.length > 0 || this.outboundTrustScore >= 0) {
        Row({ space: 6 }) {
          if (this.outboundCountry.length > 0) {
            Text(this.outboundCountry)
              .fontSize(11)
              .fontColor(p.primary)
              .backgroundColor(p.chipBg)
              .borderRadius(DesignTokens.RADIUS_SM)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          }
          if (this.outboundIpType.length > 0) {
            Text(this.outboundIpType)
              .fontSize(11)
              .fontColor(p.textPrimary)
              .backgroundColor(p.chipBg)
              .borderRadius(DesignTokens.RADIUS_SM)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          }
          if (this.outboundTrustScore >= 0) {
            Text(`信任度 ${this.outboundTrustScore}`)
              .fontSize(11)
              .fontColor(this.outboundTrustScore >= 70 ? p.success : p.textPrimary)
              .backgroundColor(p.chipBg)
              .borderRadius(DesignTokens.RADIUS_SM)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
          }
          if (this.outboundIsp.length > 0) {
            Text(this.outboundIsp)
              .fontSize(11)
              .fontColor(p.textSecondary)
              .backgroundColor(p.chipBg)
              .borderRadius(DesignTokens.RADIUS_SM)
              .padding({ left: 8, right: 8, top: 3, bottom: 3 })
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
              .layoutWeight(1)
          }
        }
        .width('100%')
        .transition(TransitionEffect.OPACITY.animation({ duration: 200, curve: Curve.EaseOut }))
      }
    }
    .width('100%')
    .padding(16)
    .borderRadius(DesignTokens.RADIUS_XL)
    .backgroundColor(p.cardBg)
    .border({ width: 1, color: p.divider })
    .animation({ duration: 220, curve: Curve.FastOutSlowIn })
  }

  @Builder
  TrafficSpeedCard(p: ThemePalette) {
    LiveTrafficCard({
      primaryColor: p.primary,
      successColor: p.success,
      textPrimaryColor: p.textPrimary,
      textSecondaryColor: p.textSecondary,
      surfaceVariantColor: p.surfaceVariant,
      cardBgColor: p.cardBg,
      dividerColor: p.divider,
      vpnRunning: this.vpnRunning
    })
  }

  @Builder
  ModeSegmentItem(mode: ProxyMode, label: string, desc: string, p: ThemePalette) {
    Stack({ alignContent: Alignment.Center }) {
      if (this.currentMode === mode) {
        Column()
          .width('100%')
          .height('100%')
          .borderRadius(DesignTokens.RADIUS_MD)
          .backgroundColor(p.primary)
          .geometryTransition('dashboard_mode_pill', { follow: false })
          .transition(TransitionEffect.OPACITY.animation({ duration: 150 }))
          .renderGroup(true)
      } else {
        Column()
          .width('100%')
          .height('100%')
          .borderRadius(DesignTokens.RADIUS_MD)
          .backgroundColor(p.chipBg)
      }
      Column({ space: 2 }) {
        Text(label)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.currentMode === mode ? p.onPrimary : p.textPrimary)
          .maxLines(1)
        Text(desc)
          .fontSize(10)
          .fontColor(this.currentMode === mode ? p.onPrimary : p.textSecondary)
          .opacity(0.85)
          .maxLines(1)
      }
      .padding({ top: 10, bottom: 10 })
    }
    .layoutWeight(1)
    .height(56)
    .onClick(() => {
      this.handleSwitchMode(mode);
    })
  }

  @Builder
  OutboundModeCard(p: ThemePalette) {
    Column({ space: 10 }) {
      Row() {
        Text('出站模式')
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(p.textSecondary)
        Blank()
        Text(this.currentMode)
          .fontSize(12)
          .fontColor(p.primary)
      }
      .width('100%')

      Row({ space: 8 }) {
        this.ModeSegmentItem(ProxyMode.Rule, '规则', '按分流规则', p)
        this.ModeSegmentItem(ProxyMode.Global, '全局', '全部走代理', p)
        this.ModeSegmentItem(ProxyMode.Direct, '直连', '全部直连', p)
      }
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .borderRadius(DesignTokens.RADIUS_XL)
    .backgroundColor(p.cardBg)
    .border({ width: 1, color: p.divider })
  }

  @Builder
  QuickAccessRow(p: ThemePalette) {
    Row({ space: 12 }) {
      Column({ space: 6 }) {
        Text('当前策略组')
          .fontSize(12)
          .fontColor(p.textSecondary)
        Text(this.mainGroupNow.length > 0 ? this.mainGroupNow : (this.mainGroupName.length > 0 ? this.mainGroupName : '点击选节点'))
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(p.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Row({ space: 2 }) {
          Text(this.mainGroupName.length > 0 ? this.mainGroupName : '代理页面')
            .fontSize(11)
            .fontColor(p.primary)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(12)
            .fontColor([p.primary])
        }
      }
      .layoutWeight(1)
      .constraintSize({ minHeight: 96 })
      .justifyContent(FlexAlign.SpaceBetween)
      .alignItems(HorizontalAlign.Start)
      .padding(16)
      .borderRadius(DesignTokens.RADIUS_LG)
      .backgroundColor(p.cardBg)
      .border({ width: 1, color: p.divider })
      .scale({ x: this.quickPressed === 0 ? 0.95 : 1, y: this.quickPressed === 0 ? 0.95 : 1 })
      .animation({ duration: 150, curve: Curve.FastOutSlowIn })
      .onTouch((ev: TouchEvent) => {
        if (ev.type === TouchType.Down) {
          this.quickPressed = 0;
        } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
          this.quickPressed = -1;
        }
      })
      .onClick(() => {
        this.onJumpToTab(1);
      })

      Column({ space: 6 }) {
        Text('活跃连接')
          .fontSize(12)
          .fontColor(p.textSecondary)
        QuickConnCountText({ textColor: p.textPrimary })
        Row({ space: 2 }) {
          Text('查看详情')
            .fontSize(11)
            .fontColor(p.primary)
          SymbolGlyph($r('sys.symbol.chevron_right'))
            .fontSize(12)
            .fontColor([p.primary])
        }
      }
      .layoutWeight(1)
      .constraintSize({ minHeight: 96 })
      .justifyContent(FlexAlign.SpaceBetween)
      .alignItems(HorizontalAlign.Start)
      .padding(16)
      .borderRadius(DesignTokens.RADIUS_LG)
      .backgroundColor(p.cardBg)
      .border({ width: 1, color: p.divider })
      .scale({ x: this.quickPressed === 1 ? 0.95 : 1, y: this.quickPressed === 1 ? 0.95 : 1 })
      .animation({ duration: 150, curve: Curve.FastOutSlowIn })
      .onTouch((ev: TouchEvent) => {
        if (ev.type === TouchType.Down) {
          this.quickPressed = 1;
        } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
          this.quickPressed = -1;
        }
      })
      .onClick(() => {
        this.onOpenPage('connections');
      })
    }
    .width('100%')
  }

  @Builder
  QuickTogglesCard(p: ThemePalette) {
    Column({ space: 12 }) {
      Row() {
        Column({ space: 2 }) {
          Text('IPv6 栈')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(p.textPrimary)
          Text('开启后允许 IPv6 流量与 DNS 解析')
            .fontSize(11)
            .fontColor(p.textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        Blank()
        Toggle({ type: ToggleType.Switch, isOn: this.ipv6Enabled })
          .selectedColor(p.primary)
          .onChange((isOn: boolean) => {
            if (isOn !== this.ipv6Enabled) {
              this.handleToggleIpv6(isOn);
            }
          })
      }
      .width('100%')

      Divider().color(p.divider)

      Row() {
        Column({ space: 2 }) {
          Text('仅统计代理流量')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(p.textPrimary)
          Text('仪表盘速率仅统计非直连流量')
            .fontSize(11)
            .fontColor(p.textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        Blank()
        Toggle({ type: ToggleType.Switch, isOn: this.onlyProxyTraffic })
          .selectedColor(p.primary)
          .onChange((isOn: boolean) => {
            if (isOn !== this.onlyProxyTraffic) {
              this.handleToggleOnlyProxy(isOn);
            }
          })
      }
      .width('100%')
    }
    .width('100%')
    .padding(16)
    .borderRadius(DesignTokens.RADIUS_XL)
    .backgroundColor(p.cardBg)
    .border({ width: 1, color: p.divider })
  }

  build() {
    Scroll() {
      Column({ space: 12 }) {
        Row() {
          Text('仪表盘')
            .fontSize(26)
            .fontWeight(FontWeight.Bold)
            .fontColor(this.palette().textPrimary)
          Blank()
          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.doc_plaintext'))
              .fontSize(15)
              .fontColor([this.palette().primary])
            Text('日志')
              .fontSize(13)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().primary)
          }
          .constraintSize({ minHeight: 36 })
          .backgroundColor(this.palette().chipBg)
          .borderRadius(DesignTokens.RADIUS_PILL)
          .padding({ left: 13, right: 13, top: 7, bottom: 7 })
          .scale({ x: this.logBtnPressed ? 0.93 : 1, y: this.logBtnPressed ? 0.93 : 1 })
          .animation({ duration: 130, curve: Curve.FastOutSlowIn })
          .onTouch((ev: TouchEvent) => {
            if (ev.type === TouchType.Down) {
              this.logBtnPressed = true;
            } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
              this.logBtnPressed = false;
            }
          })
          .onClick(() => {
            this.onOpenPage('logs');
          })
        }
        .width('100%')
        .padding({ top: 6, bottom: 4 })

        this.HeroStatusCard(this.palette())
        this.OutboundNetworkCard(this.palette())
        this.TrafficSpeedCard(this.palette())
        this.OutboundModeCard(this.palette())
        this.QuickAccessRow(this.palette())
        this.QuickTogglesCard(this.palette())
      }
      .width('100%')
      .constraintSize({ maxWidth: this.isWide ? 820 : 640 })
      .padding({ left: 16, right: 16, bottom: 28 })
    }
    .width('100%')
    .height('100%')
    .align(Alignment.Top)
    .scrollBar(BarState.Off)
    .backgroundColor(this.palette().pageBg)
  }
}

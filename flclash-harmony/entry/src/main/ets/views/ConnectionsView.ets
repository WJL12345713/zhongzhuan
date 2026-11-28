import { ConnectionInfo } from 'proxy_core';
import { DesignTokens, EmptyStateCard, ListDataSource, SubPageHeader } from '../components/DesignComponents';
import { FlClashController } from '../service/FlClashController';
import { ThemePalette, ThemeService } from '../service/ThemeService';
import { formatBytes } from '../utils/FormatUtils';

@Reusable
@Component
struct ConnectionRowItem {
  @Prop item: ConnectionInfo;
  @Prop showClose: boolean = true;
  @Prop palette: ThemePalette;
  onCloseOne: () => void = () => {};

  aboutToReuse(params: Record<string, Object>): void {
    if (params['item']) {
      this.item = params['item'] as ConnectionInfo;
    }
    if (params['showClose'] !== undefined) {
      this.showClose = params['showClose'] as boolean;
    }
    if (params['palette']) {
      this.palette = params['palette'] as ThemePalette;
    }
    if (params['onCloseOne']) {
      this.onCloseOne = params['onCloseOne'] as () => void;
    }
  }

  build() {
    Row({ space: 10 }) {
      Column({ space: 4 }) {
        Text(`${this.item.metadata.host || this.item.metadata.destinationIP}:${this.item.metadata.destinationPort}`)
          .fontSize(14)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette.textPrimary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(`${this.item.metadata.network.toUpperCase()} · ${this.item.rule}${this.item.rulePayload ? '(' + this.item.rulePayload + ')' : ''}`)
          .fontSize(12)
          .fontColor(this.palette.textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
        Text(`${(this.item.chains || []).join(' → ')} · ↑${formatBytes(this.item.upload)} ↓${formatBytes(this.item.download)}`)
          .fontSize(12)
          .fontColor(this.palette.primary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
      }
      .alignItems(HorizontalAlign.Start)
      .layoutWeight(1)

      if (this.showClose) {
        Text('断开')
          .fontSize(12)
          .fontColor(this.palette.danger)
          .backgroundColor(this.palette.chipBg)
          .borderRadius(DesignTokens.RADIUS_PILL)
          .constraintSize({ minHeight: 30 })
          .padding({ left: 11, right: 11, top: 6, bottom: 6 })
          .onClick(() => {
            this.onCloseOne();
          })
      }
    }
    .width('100%')
    .padding(12)
    .borderRadius(DesignTokens.RADIUS_LG)
    .backgroundColor(this.palette.cardBg)
    .border({ width: 1, color: this.palette.divider })
  }
}

@Component
export struct ConnectionsView {
  onBack: () => void = () => {};

  @StorageProp('themeId') themeId: string = 'indigo';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('pureBlack') pureBlack: boolean = false;
  @StorageProp('appForeground') @Watch('onForegroundChanged') appForeground: boolean = true;

  @State activeTab: number = 0;
  @State keyword: string = '';
  @State connectionsCount: number = 0;
  @State requestsCount: number = 0;
  @State displayCount: number = 0;

  private connections: ConnectionInfo[] = [];
  private requests: ConnectionInfo[] = [];
  private dataSource: ListDataSource<ConnectionInfo> = new ListDataSource<ConnectionInfo>();
  private controller: FlClashController = FlClashController.get();
  private timerId: number = -1;
  private isRefreshing: boolean = false;

  aboutToAppear(): void {
    this.refresh();
    this.startPolling();
  }

  aboutToDisappear(): void {
    this.stopPolling();
  }

  onForegroundChanged(): void {
    if (this.appForeground) {
      this.refresh();
      this.startPolling();
    } else {
      this.stopPolling();
    }
  }

  private startPolling(): void {
    if (!this.appForeground || this.timerId >= 0) {
      return;
    }
    this.timerId = setInterval(() => {
      this.refresh();
    }, 3000);
  }

  private stopPolling(): void {
    if (this.timerId >= 0) {
      clearInterval(this.timerId);
      this.timerId = -1;
    }
  }

  private palette(): ThemePalette {
    return ThemeService.getPalette(this.themeId, this.isDark, this.pureBlack);
  }

  private toast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2000 });
    } catch (_) {}
  }

  private async refresh(): Promise<void> {
    if (this.isRefreshing) {
      return;
    }
    this.isRefreshing = true;
    try {
      if (this.activeTab === 0) {
        this.connections = await this.controller.getConnections();
        this.connectionsCount = this.connections.length;
      } else {
        this.requests = await this.controller.getRequests();
        this.requestsCount = this.requests.length;
      }
      this.rebuildDisplayList();
    } catch (_) {
      // ignore
    } finally {
      this.isRefreshing = false;
    }
  }

  private rebuildDisplayList(): void {
    const raw = this.activeTab === 0 ? this.connections : this.requests;
    const kw = this.keyword.trim().toLowerCase();
    let filtered: ConnectionInfo[];
    if (kw.length === 0) {
      filtered = raw;
    } else {
      filtered = raw.filter((item: ConnectionInfo) => {
        const host = (item.metadata.host || item.metadata.destinationIP || '').toLowerCase();
        const chains = (item.chains || []).join(' ').toLowerCase();
        const rule = (item.rule || '').toLowerCase();
        return host.indexOf(kw) >= 0 || chains.indexOf(kw) >= 0 || rule.indexOf(kw) >= 0;
      });
    }
    this.displayCount = filtered.length;
    this.dataSource.replaceAll(filtered);
  }

  private async handleClearAll(): Promise<void> {
    try {
      if (this.activeTab === 0) {
        await this.controller.clearConnections();
        this.connections = [];
        this.connectionsCount = 0;
      } else {
        await this.controller.clearRequests();
        this.requests = [];
        this.requestsCount = 0;
      }
      this.rebuildDisplayList();
    } catch (_) {
      this.toast('清空失败');
    }
  }

  private async handleCloseOne(id: string): Promise<void> {
    try {
      await this.controller.closeConnection(id);
      await this.refresh();
    } catch (_) {
      this.toast('断开连接失败');
    }
  }

  @Builder
  HeaderTrailing() {
    Row({ space: 4 }) {
      SymbolGlyph($r('sys.symbol.trash'))
        .fontSize(14)
        .fontColor([this.palette().danger])
      Text('清空')
        .fontSize(13)
        .fontColor(this.palette().danger)
    }
    .backgroundColor(this.palette().chipBg)
    .borderRadius(DesignTokens.RADIUS_PILL)
    .padding({ left: 12, right: 12, top: 7, bottom: 7 })
    .onClick(() => {
      this.handleClearAll();
    })
  }

  build() {
    Column({ space: 10 }) {
      SubPageHeader({
        title: '连接与请求',
        primaryColor: this.palette().primary,
        textPrimaryColor: this.palette().textPrimary,
        chipBgColor: this.palette().chipBg,
        onBack: this.onBack,
        trailing: () => {
          this.HeaderTrailing();
        }
      })

      Row({ space: 8 }) {
        Button(`活跃连接 (${this.connectionsCount})`)
          .layoutWeight(1)
          .constraintSize({ minHeight: 38 })
          .fontSize(13)
          .fontColor(this.activeTab === 0 ? this.palette().onPrimary : this.palette().textPrimary)
          .backgroundColor(this.activeTab === 0 ? this.palette().primary : this.palette().chipBg)
          .borderRadius(DesignTokens.RADIUS_MD)
          .onClick(() => {
            this.activeTab = 0;
            this.rebuildDisplayList();
            this.refresh();
          })

        Button(`请求记录 (${this.requestsCount})`)
          .layoutWeight(1)
          .constraintSize({ minHeight: 38 })
          .fontSize(13)
          .fontColor(this.activeTab === 1 ? this.palette().onPrimary : this.palette().textPrimary)
          .backgroundColor(this.activeTab === 1 ? this.palette().primary : this.palette().chipBg)
          .borderRadius(DesignTokens.RADIUS_MD)
          .onClick(() => {
            this.activeTab = 1;
            this.rebuildDisplayList();
            this.refresh();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16 })

      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(15)
          .fontColor([this.palette().textSecondary])
        TextInput({ text: this.keyword, placeholder: '过滤域名、IP、规则或策略链...' })
          .layoutWeight(1)
          .height(36)
          .fontSize(13)
          .fontColor(this.palette().textPrimary)
          .placeholderColor(this.palette().textSecondary)
          .backgroundColor('#00000000')
          .padding({ left: 0, right: 0 })
          .onChange((val: string) => {
            this.keyword = val;
            this.rebuildDisplayList();
          })
        if (this.keyword.length > 0) {
          SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
            .fontSize(15)
            .fontColor([this.palette().textSecondary])
            .onClick(() => {
              this.keyword = '';
              this.rebuildDisplayList();
            })
        }
      }
      .height(40)
      .backgroundColor(this.palette().cardBg)
      .borderRadius(DesignTokens.RADIUS_PILL)
      .border({ width: 1, color: this.palette().divider })
      .padding({ left: 14, right: 14 })
      .margin({ left: 16, right: 16 })

      if (this.displayCount === 0) {
        Column() {
          EmptyStateCard({
            symbol: $r('sys.symbol.link'),
            title: '暂无连接数据',
            subtitle: '代理运行并产生网络请求后将在此实时显示',
            primaryColor: this.palette().primary,
            onPrimaryColor: this.palette().onPrimary,
            textPrimaryColor: this.palette().textPrimary,
            textSecondaryColor: this.palette().textSecondary,
            chipBgColor: this.palette().chipBg
          })
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        List({ space: 8 }) {
          LazyForEach(this.dataSource, (item: ConnectionInfo) => {
            ListItem() {
              ConnectionRowItem({
                item: item,
                showClose: this.activeTab === 0,
                palette: this.palette(),
                onCloseOne: () => {
                  this.handleCloseOne(item.id);
                }
              })
            }
          }, (item: ConnectionInfo) => item.id)
        }
        .cachedCount(8)
        .layoutWeight(1)
        .width('100%')
        .constraintSize({ maxWidth: 820 })
        .padding({ left: 16, right: 16, bottom: 20 })
        .scrollBar(BarState.Off)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().pageBg)
  }
}

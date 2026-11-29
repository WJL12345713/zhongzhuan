import { common } from '@kit.AbilityKit';
import { pasteboard } from '@kit.BasicServicesKit';
import { DiagLog, LogInfo, LogLevel } from 'proxy_core';
import { DesignTokens, EmptyStateCard, ListDataSource, SubPageHeader } from '../components/DesignComponents';
import { FlClashController } from '../service/FlClashController';
import { ThemePalette, ThemeService } from '../service/ThemeService';

interface LogRowEntry {
  seq: number;
  info: LogInfo;
}

@Reusable
@Component
struct LogRowItem {
  @Prop levelText: string = 'INFO';
  @Prop payload: string = '';
  @Prop levelColorHex: string = '#6750A4';
  @Prop cardBgColor: string = '#FFFFFF';
  @Prop textPrimaryColor: string = '#181B20';

  aboutToReuse(params: Record<string, Object>): void {
    if (params['levelText']) {
      this.levelText = params['levelText'] as string;
    }
    if (params['payload']) {
      this.payload = params['payload'] as string;
    }
    if (params['levelColorHex']) {
      this.levelColorHex = params['levelColorHex'] as string;
    }
    if (params['cardBgColor']) {
      this.cardBgColor = params['cardBgColor'] as string;
    }
    if (params['textPrimaryColor']) {
      this.textPrimaryColor = params['textPrimaryColor'] as string;
    }
  }

  build() {
    Column({ space: 3 }) {
      Text(this.levelText)
        .fontSize(12)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.levelColorHex)
      Text(this.payload)
        .fontSize(13)
        .fontColor(this.textPrimaryColor)
    }
    .alignItems(HorizontalAlign.Start)
    .width('100%')
    .padding(10)
    .borderRadius(DesignTokens.RADIUS_MD)
    .backgroundColor(this.cardBgColor)
  }
}

@Component
export struct LogsView {
  onBack: () => void = () => {};

  @StorageProp('themeId') themeId: string = 'indigo';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('pureBlack') pureBlack: boolean = false;
  @StorageProp('appForeground') @Watch('onForegroundChanged') appForeground: boolean = true;

  @State displayCount: number = 0;
  @State paused: boolean = false;
  @State filterLevel: string = 'all';
  @State keyword: string = '';
  @State showDiagSheet: boolean = false;
  @State diagLines: string[] = [];

  private logs: LogRowEntry[] = [];
  private dataSource: ListDataSource<LogRowEntry> = new ListDataSource<LogRowEntry>();
  private controller: FlClashController = FlClashController.get();
  private nextSeq: number = 1;
  private disposed: boolean = false;
  private rebuildTimerId: number = -1;

  aboutToAppear(): void {
    this.disposed = false;
    if (this.appForeground) {
      this.startLogStream();
    }
  }

  aboutToDisappear(): void {
    this.disposed = true;
    if (this.rebuildTimerId >= 0) {
      clearTimeout(this.rebuildTimerId);
      this.rebuildTimerId = -1;
    }
    this.controller.stopLogs();
  }

  onForegroundChanged(): void {
    if (this.disposed) {
      return;
    }
    if (this.appForeground) {
      this.startLogStream();
    } else {
      this.controller.stopLogs();
    }
  }

  private startLogStream(): void {
    this.controller.startLogs((info: LogInfo) => {
      if (this.disposed) {
        this.controller.stopLogs();
        return;
      }
      if (this.paused) {
        return;
      }
      this.logs.unshift({ seq: this.nextSeq++, info });
      if (this.logs.length > 300) {
        this.logs.pop();
      }
      this.scheduleLogRebuild();
    }).then(() => {
      if (this.disposed || !this.appForeground) {
        this.controller.stopLogs();
      }
    }).catch(() => {});
  }

  private scheduleLogRebuild(): void {
    if (this.rebuildTimerId >= 0) {
      return;
    }
    this.rebuildTimerId = setTimeout(() => {
      this.rebuildTimerId = -1;
      if (!this.disposed) {
        this.rebuildDisplayLogs();
      }
    }, 120);
  }

  private palette(): ThemePalette {
    return ThemeService.getPalette(this.themeId, this.isDark, this.pureBlack);
  }

  private rebuildDisplayLogs(): void {
    const kw = this.keyword.trim().toLowerCase();
    let filtered: LogRowEntry[];
    if (this.filterLevel === 'all' && kw.length === 0) {
      filtered = this.logs.slice();
    } else {
      filtered = this.logs.filter((entry: LogRowEntry) => {
        if (this.filterLevel !== 'all' && entry.info.logLevel !== this.filterLevel) {
          return false;
        }
        if (kw.length > 0 && entry.info.payload.toLowerCase().indexOf(kw) < 0) {
          return false;
        }
        return true;
      });
    }
    this.displayCount = filtered.length;
    this.dataSource.replaceAll(filtered);
  }

  private levelColor(level: LogLevel, p: ThemePalette): string {
    if (level === LogLevel.Error) {
      return p.danger;
    }
    if (level === LogLevel.Warning) {
      return p.warning;
    }
    if (level === LogLevel.Debug) {
      return p.textSecondary;
    }
    return p.primary;
  }

  private levels(): string[] {
    return ['all', 'info', 'warning', 'error', 'debug'];
  }

  private async openDiagSheet(): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.Context;
    this.diagLines = await DiagLog.readTail(ctx, 120);
    this.showDiagSheet = true;
  }

  private async refreshDiag(): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.Context;
    this.diagLines = await DiagLog.readTail(ctx, 120);
  }

  private async clearDiag(): Promise<void> {
    const ctx = this.getUIContext().getHostContext() as common.Context;
    await DiagLog.clear(ctx);
    this.diagLines = [];
  }

  private copyDiag(): void {
    const content = this.diagLines.join('\n');
    if (content.length === 0) {
      return;
    }
    try {
      const data = pasteboard.createData(pasteboard.MIMETYPE_TEXT_PLAIN, content);
      pasteboard.getSystemPasteboard().setData(data).then(() => {
        this.getUIContext().getPromptAction().showToast({ message: '已复制诊断轨迹', duration: 1600 });
      }).catch(() => {});
    } catch (_) {}
  }

  @Builder
  DiagSheetBuilder() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Text('VPN 诊断轨迹')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().textPrimary)
          .layoutWeight(1)

        Text('刷新')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().primary)
          .backgroundColor(this.palette().chipBg)
          .borderRadius(DesignTokens.RADIUS_PILL)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .onClick(() => {
            this.refreshDiag();
          })

        Text('复制')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().onPrimary)
          .backgroundColor(this.palette().primary)
          .borderRadius(DesignTokens.RADIUS_PILL)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .onClick(() => {
            this.copyDiag();
          })

        Text('清空')
          .fontSize(12)
          .fontColor(this.palette().danger)
          .backgroundColor(this.palette().chipBg)
          .borderRadius(DesignTokens.RADIUS_PILL)
          .padding({ left: 10, right: 10, top: 6, bottom: 6 })
          .onClick(() => {
            this.clearDiag();
          })
      }
      .width('100%')

      if (this.diagLines.length === 0) {
        Column() {
          Text('暂无状态轨迹记录，开启代理或在后台切换后会自动记录关键事件。')
            .fontSize(13)
            .fontColor(this.palette().textSecondary)
            .textAlign(TextAlign.Center)
        }
        .layoutWeight(1)
        .width('100%')
        .justifyContent(FlexAlign.Center)
      } else {
        Scroll() {
          Text(this.diagLines.join('\n'))
            .fontSize(11)
            .fontColor(this.palette().textPrimary)
            .copyOption(CopyOptions.LocalDevice)
            .width('100%')
        }
        .layoutWeight(1)
        .width('100%')
        .align(Alignment.TopStart)
        .padding(12)
        .borderRadius(DesignTokens.RADIUS_MD)
        .backgroundColor(this.palette().cardBg)
      }
    }
    .width('100%')
    .height('100%')
    .padding(16)
    .backgroundColor(this.palette().pageBg)
  }

  @Builder
  HeaderTrailing() {
    Row({ space: 8 }) {
      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.doc_plaintext'))
          .fontSize(13)
          .fontColor([this.palette().primary])
        Text('轨迹')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().primary)
      }
      .backgroundColor(this.palette().chipBg)
      .borderRadius(DesignTokens.RADIUS_PILL)
      .padding({ left: 10, right: 10, top: 7, bottom: 7 })
      .onClick(() => {
        this.openDiagSheet();
      })

      Row({ space: 4 }) {
        SymbolGlyph(this.paused ? $r('sys.symbol.play_fill') : $r('sys.symbol.pause_fill'))
          .fontSize(13)
          .fontColor([this.palette().primary])
        Text(this.paused ? '继续' : '暂停')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().primary)
      }
      .backgroundColor(this.palette().chipBg)
      .borderRadius(DesignTokens.RADIUS_PILL)
      .padding({ left: 11, right: 11, top: 7, bottom: 7 })
      .onClick(() => {
        this.paused = !this.paused;
      })

      Row({ space: 4 }) {
        SymbolGlyph($r('sys.symbol.trash'))
          .fontSize(13)
          .fontColor([this.palette().danger])
        Text('清空')
          .fontSize(12)
          .fontColor(this.palette().danger)
      }
      .backgroundColor(this.palette().chipBg)
      .borderRadius(DesignTokens.RADIUS_PILL)
      .padding({ left: 11, right: 11, top: 7, bottom: 7 })
      .onClick(() => {
        this.logs = [];
        this.displayCount = 0;
        this.dataSource.replaceAll([]);
      })
    }
  }

  build() {
    Column({ space: 10 }) {
      SubPageHeader({
        title: '运行日志',
        primaryColor: this.palette().primary,
        textPrimaryColor: this.palette().textPrimary,
        chipBgColor: this.palette().chipBg,
        onBack: this.onBack,
        trailing: () => {
          this.HeaderTrailing();
        }
      })

      Scroll() {
        Row({ space: 8 }) {
          ForEach(this.levels(), (lv: string) => {
            Text(lv === 'all' ? '全部' : lv.toUpperCase())
              .fontSize(12)
              .fontWeight(this.filterLevel === lv ? FontWeight.Medium : FontWeight.Normal)
              .fontColor(this.filterLevel === lv ? this.palette().onPrimary : this.palette().textPrimary)
              .backgroundColor(this.filterLevel === lv ? this.palette().primary : this.palette().chipBg)
              .borderRadius(DesignTokens.RADIUS_PILL)
              .padding({ left: 14, right: 14, top: 6, bottom: 6 })
              .onClick(() => {
                this.filterLevel = lv;
                this.rebuildDisplayLogs();
              })
          }, (lv: string) => lv)
        }
        .padding({ left: 16, right: 16 })
      }
      .scrollable(ScrollDirection.Horizontal)
      .scrollBar(BarState.Off)
      .width('100%')

      Row({ space: 8 }) {
        SymbolGlyph($r('sys.symbol.magnifyingglass'))
          .fontSize(15)
          .fontColor([this.palette().textSecondary])
        TextInput({ text: this.keyword, placeholder: '筛选日志关键字...' })
          .layoutWeight(1)
          .height(36)
          .fontSize(13)
          .fontColor(this.palette().textPrimary)
          .placeholderColor(this.palette().textSecondary)
          .backgroundColor('#00000000')
          .padding({ left: 0, right: 0 })
          .onChange((val: string) => {
            this.keyword = val;
            this.rebuildDisplayLogs();
          })
        if (this.keyword.length > 0) {
          SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
            .fontSize(15)
            .fontColor([this.palette().textSecondary])
            .onClick(() => {
              this.keyword = '';
              this.rebuildDisplayLogs();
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
            symbol: $r('sys.symbol.doc_plaintext_fill'),
            title: '暂无日志输出',
            subtitle: '启动代理内核后将在此实时显示运行日志',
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
        List({ space: 6 }) {
          LazyForEach(this.dataSource, (entry: LogRowEntry) => {
            ListItem() {
              LogRowItem({
                levelText: entry.info.logLevel.toUpperCase(),
                payload: entry.info.payload,
                levelColorHex: this.levelColor(entry.info.logLevel, this.palette()),
                cardBgColor: this.palette().cardBg,
                textPrimaryColor: this.palette().textPrimary
              })
            }
          }, (entry: LogRowEntry) => `${entry.seq}`)
        }
        .cachedCount(10)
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
    .bindSheet($$this.showDiagSheet, this.DiagSheetBuilder(), {
      height: SheetSize.LARGE,
      dragBar: true,
      backgroundColor: this.palette().pageBg
    })
  }
}

import { Provider } from 'proxy_core';
import { DesignTokens, EmptyStateCard, SubPageHeader } from '../components/DesignComponents';
import { FlClashController } from '../service/FlClashController';
import { ThemePalette, ThemeService } from '../service/ThemeService';
import { formatDateTime } from '../utils/FormatUtils';

interface GeoEntry {
  key: string;
  label: string;
  fileName: string;
}

@Component
export struct ResourcesView {
  onBack: () => void = () => {};

  @StorageProp('themeId') themeId: string = 'indigo';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('pureBlack') pureBlack: boolean = false;

  @State providers: Provider[] = [];
  @State busyKey: string = '';

  private controller: FlClashController = FlClashController.get();

  aboutToAppear(): void {
    this.loadProviders();
  }

  private palette(): ThemePalette {
    return ThemeService.getPalette(this.themeId, this.isDark, this.pureBlack);
  }

  private async loadProviders(): Promise<void> {
    try {
      this.providers = await this.controller.getProviders();
    } catch (_) {
      this.providers = [];
    }
  }

  private geoEntries(): GeoEntry[] {
    return [
      { key: 'GeoIp', label: 'GeoIP (geoip.dat)', fileName: 'GeoIP.dat' },
      { key: 'GeoSite', label: 'GeoSite (geosite.dat)', fileName: 'GeoSite.dat' },
      { key: 'MMDB', label: 'GeoIP Metadb (geoip.metadb)', fileName: 'geoip.metadb' },
      { key: 'ASN', label: 'ASN 数据库 (ASN.mmdb)', fileName: 'ASN.mmdb' }
    ];
  }

  private async handleUpdateProvider(p: Provider): Promise<void> {
    if (this.busyKey.length > 0) {
      return;
    }
    this.busyKey = p.name;
    try {
      const msg = await this.controller.updateProvider(p);
      await this.loadProviders();
      this.toast(msg && msg.length > 0 ? msg : `${p.name} 更新完成`);
    } catch (error) {
      const err = error as Error;
      this.toast(`更新失败: ${err.message}`);
    } finally {
      this.busyKey = '';
    }
  }

  private async handleUpdateGeo(entry: GeoEntry): Promise<void> {
    if (this.busyKey.length > 0) {
      return;
    }
    this.busyKey = entry.key;
    try {
      const msg = await this.controller.updateGeoData(entry.fileName, entry.key);
      this.toast(msg && msg.length > 0 ? msg : `${entry.label} 已触发更新`);
    } catch (error) {
      const err = error as Error;
      this.toast(`更新失败: ${err.message}`);
    } finally {
      this.busyKey = '';
    }
  }

  private toast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2200 });
    } catch (_) {
      // ignore
    }
  }

  @Builder
  HeaderTrailing() {
    Row({ space: 4 }) {
      SymbolGlyph($r('sys.symbol.arrow_clockwise'))
        .fontSize(14)
        .fontColor([this.palette().primary])
      Text('刷新')
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().primary)
    }
    .backgroundColor(this.palette().chipBg)
    .borderRadius(DesignTokens.RADIUS_PILL)
    .padding({ left: 12, right: 12, top: 7, bottom: 7 })
    .onClick(() => {
      this.loadProviders();
    })
  }

  build() {
    Column({ space: 10 }) {
      SubPageHeader({
        title: '外部资源与 Geo',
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
          Text('Geo 数据库')
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().primary)
            .width('100%')
            .padding({ left: 6 })

          Column() {
            ForEach(this.geoEntries(), (entry: GeoEntry, idx: number) => {
              Column() {
                Row({ space: 10 }) {
                  Text(entry.label)
                    .fontSize(14)
                    .fontColor(this.palette().textPrimary)
                    .layoutWeight(1)
                  Row({ space: 4 }) {
                    if (this.busyKey === entry.key) {
                      LoadingProgress().width(13).height(13).color(this.palette().primary)
                    } else {
                      SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                        .fontSize(13)
                        .fontColor([this.palette().primary])
                    }
                    Text(this.busyKey === entry.key ? '更新中' : '更新')
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette().primary)
                  }
                  .backgroundColor(this.palette().chipBg)
                  .borderRadius(DesignTokens.RADIUS_PILL)
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .onClick(() => {
                    this.handleUpdateGeo(entry);
                  })
                }
                .width('100%')
                .constraintSize({ minHeight: 52 })
                .padding({ left: 16, right: 16, top: 10, bottom: 10 })

                if (idx < this.geoEntries().length - 1) {
                  Divider().color(this.palette().divider).margin({ left: 16, right: 16 })
                }
              }
            }, (entry: GeoEntry) => entry.key)
          }
          .width('100%')
          .borderRadius(DesignTokens.RADIUS_XL)
          .backgroundColor(this.palette().cardBg)
          .border({ width: 1, color: this.palette().divider })

          Text(`外部 Provider (${this.providers.length})`)
            .fontSize(13)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().primary)
            .width('100%')
            .padding({ left: 6 })

          if (this.providers.length === 0) {
            Column() {
              EmptyStateCard({
                symbol: $r('sys.symbol.externaldrive_fill'),
                title: '无外部 Provider',
                subtitle: '当前激活配置不包含外部 Proxy 或 Rule Provider',
                primaryColor: this.palette().primary,
                onPrimaryColor: this.palette().onPrimary,
                textPrimaryColor: this.palette().textPrimary,
                textSecondaryColor: this.palette().textSecondary,
                chipBgColor: this.palette().chipBg
              })
            }
            .width('100%')
            .borderRadius(DesignTokens.RADIUS_XL)
            .backgroundColor(this.palette().cardBg)
            .border({ width: 1, color: this.palette().divider })
          } else {
            Column({ space: 8 }) {
              ForEach(this.providers, (p: Provider) => {
                Row({ space: 10 }) {
                  Column({ space: 3 }) {
                    Text(`${p.name} (${p.type})`)
                      .fontSize(14)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette().textPrimary)
                      Text(`${p['vehicle-type']} · 更新于 ${formatDateTime(p['update-at'])}`)
                      .fontSize(12)
                      .fontColor(this.palette().textSecondary)
                  }
                  .alignItems(HorizontalAlign.Start)
                  .layoutWeight(1)

                  Row({ space: 4 }) {
                    if (this.busyKey === p.name) {
                      LoadingProgress().width(13).height(13).color(this.palette().primary)
                    } else {
                      SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                        .fontSize(13)
                        .fontColor([this.palette().primary])
                    }
                    Text(this.busyKey === p.name ? '更新中' : '更新')
                      .fontSize(12)
                      .fontWeight(FontWeight.Medium)
                      .fontColor(this.palette().primary)
                  }
                  .backgroundColor(this.palette().chipBg)
                  .borderRadius(DesignTokens.RADIUS_PILL)
                  .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                  .onClick(() => {
                    this.handleUpdateProvider(p);
                  })
                }
                .width('100%')
                .padding(14)
                .borderRadius(DesignTokens.RADIUS_LG)
                .backgroundColor(this.palette().cardBg)
                .border({ width: 1, color: this.palette().divider })
              }, (p: Provider) => `${p.name}_${p['update-at']}`)
            }
            .width('100%')
          }
        }
        .padding({ left: 16, right: 16, bottom: 24 })
      }
      .layoutWeight(1)
      .width('100%')
      .scrollBar(BarState.Off)
    }
    .width('100%')
    .height('100%')
    .backgroundColor(this.palette().pageBg)
  }
}

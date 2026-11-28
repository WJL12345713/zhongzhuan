import { bundleManager } from '@kit.AbilityKit';
import { DesignTokens } from '../components/DesignComponents';
import { ThemePalette, ThemeService } from '../service/ThemeService';

interface ToolMenuItem {
  id: string;
  title: string;
  subtitle: string;
  symbol: Resource;
}

@Component
export struct ToolsView {
  @Prop isWide: boolean = false;
  onOpenPage: (pageName: string) => void = () => {};

  @StorageProp('themeId') themeId: string = 'indigo';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('pureBlack') pureBlack: boolean = false;
  @State pressedItemId: string = '';
  @State appVersion: string = '1.1.0';

  aboutToAppear(): void {
    try {
      const info = bundleManager.getBundleInfoForSelfSync(bundleManager.BundleFlag.GET_BUNDLE_INFO_DEFAULT);
      if (info.versionName && info.versionName.length > 0) {
        this.appVersion = info.versionName;
      }
    } catch (_) {
      // keep fallback version
    }
  }

  private palette(): ThemePalette {
    return ThemeService.getPalette(this.themeId, this.isDark, this.pureBlack);
  }

  private monitorItems(): ToolMenuItem[] {
    return [
      {
        id: 'connections',
        title: '连接与请求',
        subtitle: '查看活跃连接、请求记录与一键断开',
        symbol: $r('sys.symbol.link')
      },
      {
        id: 'logs',
        title: '运行日志',
        subtitle: '实时查看 mihomo 内核与调试日志',
        symbol: $r('sys.symbol.doc_plaintext_fill')
      },
      {
        id: 'resources',
        title: '外部资源与 Geo',
        subtitle: '更新 Proxy/Rule Provider 与 Geo 数据库',
        symbol: $r('sys.symbol.externaldrive_fill')
      }
    ];
  }

  private settingItems(): ToolMenuItem[] {
    return [
      {
        id: 'theme',
        title: '外观与主题',
        subtitle: '主题色板、深色模式与纯黑背景',
        symbol: $r('sys.symbol.paintpalette_fill')
      },
      {
        id: 'config_settings',
        title: '基本与网络配置',
        subtitle: '端口、IPv6、TUN 协议栈、DNS 覆写',
        symbol: $r('sys.symbol.gearshape_fill')
      },
      {
        id: 'global_rules',
        title: '全局自定义规则',
        subtitle: '跨订阅生效的直连、代理与屏蔽规则',
        symbol: $r('sys.symbol.slider_horizontal_2')
      },
      {
        id: 'access_control',
        title: '分应用代理',
        subtitle: '按鸿蒙应用包名配置白名单或黑名单',
        symbol: $r('sys.symbol.checkmark_shield_fill')
      },
      {
        id: 'backup_sync',
        title: '配置备份与同步',
        subtitle: '本地导出恢复与 WebDAV 云端同步',
        symbol: $r('sys.symbol.icloud_badge_arrow_2_circlepath')
      },
      {
        id: 'about',
        title: '关于',
        subtitle: `当前版本 v${this.appVersion} · 内核与开源说明`,
        symbol: $r('sys.symbol.info_circle_fill')
      }
    ];
  }

  @Builder
  SectionCard(title: string, items: ToolMenuItem[], p: ThemePalette) {
    Column({ space: 8 }) {
      Text(title)
        .fontSize(13)
        .fontWeight(FontWeight.Medium)
        .fontColor(p.primary)
        .width('100%')
        .padding({ left: 8 })

      Column() {
        ForEach(items, (item: ToolMenuItem, idx: number) => {
          Column() {
            Row({ space: 12 }) {
              Stack({ alignContent: Alignment.Center }) {
                SymbolGlyph(item.symbol)
                  .fontSize(18)
                  .fontColor([p.primary])
              }
              .width(36)
              .height(36)
              .borderRadius(DesignTokens.RADIUS_MD)
              .backgroundColor(p.chipBg)

              Column({ space: 2 }) {
                Text(item.title)
                  .fontSize(15)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(p.textPrimary)
                Text(item.subtitle)
                  .fontSize(12)
                  .fontColor(p.textSecondary)
                  .maxLines(1)
                  .textOverflow({ overflow: TextOverflow.Ellipsis })
              }
              .alignItems(HorizontalAlign.Start)
              .layoutWeight(1)

              SymbolGlyph($r('sys.symbol.chevron_right'))
                .fontSize(16)
                .fontColor([p.textSecondary])
            }
            .width('100%')
            .constraintSize({ minHeight: 58 })
            .padding({ left: 14, right: 14, top: 10, bottom: 10 })
            .borderRadius(DesignTokens.RADIUS_MD)
            .backgroundColor(this.pressedItemId === item.id ? p.chipBg : '#00000000')
            .scale({ x: this.pressedItemId === item.id ? 0.98 : 1, y: this.pressedItemId === item.id ? 0.98 : 1 })
            .animation({ duration: 140, curve: Curve.FastOutSlowIn })
            .onTouch((ev: TouchEvent) => {
              if (ev.type === TouchType.Down) {
                this.pressedItemId = item.id;
              } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
                this.pressedItemId = '';
              }
            })
            .onClick(() => {
              this.onOpenPage(item.id);
            })

            if (idx < items.length - 1) {
              Divider().color(p.divider).margin({ left: 62, right: 14 })
            }
          }
        }, (item: ToolMenuItem) => item.id)
      }
      .width('100%')
      .padding(4)
      .borderRadius(DesignTokens.RADIUS_XL)
      .backgroundColor(p.cardBg)
      .border({ width: 1, color: p.divider })
    }
    .width('100%')
  }

  build() {
    Scroll() {
      Column({ space: 16 }) {
        Text('工具')
          .fontSize(26)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().textPrimary)
          .width('100%')
          .padding({ top: 6 })

        this.SectionCard('监控与数据', this.monitorItems(), this.palette())
        this.SectionCard('设置与个性化', this.settingItems(), this.palette())
      }
      .transition(
        TransitionEffect.OPACITY
          .combine(TransitionEffect.translate({ y: 10 }))
          .animation({ duration: 240, curve: Curve.EaseOut })
      )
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

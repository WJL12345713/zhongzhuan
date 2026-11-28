import { curves } from '@kit.ArkUI';
import { EmptyStateCard, SubPageHeader } from '../components/DesignComponents';
import { FlClashController } from '../service/FlClashController';
import { ThemePalette, ThemeService } from '../service/ThemeService';
import { DashboardView } from '../views/DashboardView';
import { ProxiesView } from '../views/ProxiesView';
import { ProfilesView } from '../views/ProfilesView';
import { ToolsView } from '../views/ToolsView';
import { ConnectionsView } from '../views/ConnectionsView';
import { LogsView } from '../views/LogsView';
import { ResourcesView } from '../views/ResourcesView';
import { ConfigSettingsView } from '../views/ConfigSettingsView';
import { AccessControlView } from '../views/AccessControlView';
import { ThemeView } from '../views/ThemeView';
import { AboutView } from '../views/AboutView';
import { BackupSyncView } from '../views/BackupSyncView';
import { GlobalRulesView } from '../views/GlobalRulesView';
import { ProfileEditorView } from '../views/ProfileEditorView';

interface EditorNavParam {
  profileId: string;
}

@Entry
@Component
struct Index {
  @StorageProp('topInset') topInset: number = 0;
  @StorageProp('bottomInset') bottomInset: number = 0;
  @StorageProp('isWideScreen') isWideScreen: boolean = false;
  @StorageProp('themeId') themeId: string = 'indigo';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('pureBlack') pureBlack: boolean = false;
  @StorageLink('pendingImportUrl') @Watch('onPendingUrlChanged') pendingImportUrl: string = '';

  @State currentTab: number = 0;
  @State pressedTab: number = -1;
  private tabsController: TabsController = new TabsController();
  private navStack: NavPathStack = new NavPathStack();
  private lastProxyRefreshMs: number = 0;

  aboutToAppear(): void {
    this.onPendingUrlChanged();
  }

  onPendingUrlChanged(): void {
    if (this.pendingImportUrl.length > 0) {
      this.switchTab(2);
    }
  }

  private switchTab(idx: number): void {
    if (this.currentTab === idx) {
      return;
    }
    this.getUIContext().animateTo({
      curve: curves.springMotion(0.32, 0.78)
    }, () => {
      this.currentTab = idx;
      this.tabsController.changeIndex(idx);
    });
    FlClashController.get().setDashboardActive(idx === 0 && this.navStack.size() === 0);
    if (idx === 1) {
      const now = Date.now();
      if (now - this.lastProxyRefreshMs > 15000) {
        this.lastProxyRefreshMs = now;
        setTimeout(() => {
          FlClashController.get().refreshProxyGroups().catch(() => {});
        }, 320);
      }
    }
  }

  private palette(): ThemePalette {
    return ThemeService.getPalette(this.themeId, this.isDark, this.pureBlack);
  }

  private openSubPage(name: string, param?: EditorNavParam): void {
    FlClashController.get().setDashboardActive(false);
    this.navStack.pushPath({ name: name, param: param });
  }

  @Builder
  SubPageBuilder(name: string, param: Object) {
    NavDestination() {
      Column() {
        if (name === 'connections') {
          ConnectionsView({ onBack: () => { this.navStack.pop(); } })
        } else if (name === 'logs') {
          LogsView({ onBack: () => { this.navStack.pop(); } })
        } else if (name === 'resources') {
          ResourcesView({ onBack: () => { this.navStack.pop(); } })
        } else if (name === 'config_settings') {
          ConfigSettingsView({ onBack: () => { this.navStack.pop(); } })
        } else if (name === 'access_control') {
          AccessControlView({ onBack: () => { this.navStack.pop(); } })
        } else if (name === 'theme') {
          ThemeView({ onBack: () => { this.navStack.pop(); } })
        } else if (name === 'about') {
          AboutView({ onBack: () => { this.navStack.pop(); } })
        } else if (name === 'backup_sync') {
          BackupSyncView({ onBack: () => { this.navStack.pop(); } })
        } else if (name === 'global_rules') {
          GlobalRulesView({ onBack: () => { this.navStack.pop(); } })
        } else if (name === 'profile_editor') {
          ProfileEditorView({
            profileId: (param as EditorNavParam)?.profileId ?? '',
            onBack: () => { this.navStack.pop(); }
          })
        } else {
          Column() {
            SubPageHeader({
              title: '页面未找到',
              primaryColor: this.palette().primary,
              textPrimaryColor: this.palette().textPrimary,
              chipBgColor: this.palette().chipBg,
              onBack: () => { this.navStack.pop(); }
            })
            Column() {
              EmptyStateCard({
                symbol: $r('sys.symbol.info_circle_fill'),
                title: '未知页面',
                subtitle: '当前请求的页面路径不存在',
                actionLabel: '返回',
                primaryColor: this.palette().primary,
                onPrimaryColor: this.palette().onPrimary,
                textPrimaryColor: this.palette().textPrimary,
                textSecondaryColor: this.palette().textSecondary,
                chipBgColor: this.palette().chipBg,
                onAction: () => { this.navStack.pop(); }
              })
            }
            .layoutWeight(1)
            .width('100%')
            .justifyContent(FlexAlign.Center)
          }
          .width('100%')
          .height('100%')
        }
      }
      .width('100%')
      .height('100%')
      .padding({ top: this.topInset, bottom: this.bottomInset })
      .backgroundColor(this.palette().pageBg)
    }
    .hideTitleBar(true)
    .onDisAppear(() => {
      FlClashController.get().setDashboardActive(this.currentTab === 0 && this.navStack.size() === 0);
    })
  }

  @Builder
  MainTabContent() {
    Tabs({ barPosition: BarPosition.End, controller: this.tabsController, index: this.currentTab }) {
      TabContent() {
        DashboardView({
          isWide: this.isWideScreen,
          onJumpToTab: (idx: number) => {
            this.switchTab(idx);
          },
          onOpenPage: (name: string) => {
            this.openSubPage(name);
          }
        })
      }

      TabContent() {
        ProxiesView({
          isWide: this.isWideScreen,
          onJumpToTab: (idx: number) => {
            this.switchTab(idx);
          }
        })
      }

      TabContent() {
        ProfilesView({
          isWide: this.isWideScreen,
          onOpenEditor: (id: string) => {
            const p: EditorNavParam = { profileId: id };
            this.openSubPage('profile_editor', p);
          }
        })
      }

      TabContent() {
        ToolsView({
          isWide: this.isWideScreen,
          onOpenPage: (name: string) => {
            this.openSubPage(name);
          }
        })
      }
    }
    .barHeight(0)
    .scrollable(false)
    .animationDuration(300)
    .animationMode(AnimationMode.ACTION_FIRST)
    .layoutWeight(1)
    .width('100%')
  }

  @Builder
  BottomNavItem(idx: number, label: string, symbol: Resource, p: ThemePalette) {
    Column({ space: 4 }) {
      Stack({ alignContent: Alignment.Center }) {
        if (this.currentTab === idx) {
          Column()
            .width(60)
            .height(32)
            .borderRadius(16)
            .backgroundColor(p.primaryContainer)
            .geometryTransition('bottom_nav_pill', { follow: false })
            .transition(TransitionEffect.OPACITY.animation({ duration: 150 }))
            .renderGroup(true)
        }
        SymbolGlyph(symbol)
          .fontSize(20)
          .fontColor([this.currentTab === idx ? p.onPrimaryContainer : p.textSecondary])
          .symbolEffect(
            new ScaleSymbolEffect(EffectScope.WHOLE, EffectDirection.UP),
            this.currentTab === idx
          )
      }
      .width(60)
      .height(32)

      Text(label)
        .fontSize(11)
        .fontWeight(this.currentTab === idx ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.currentTab === idx ? p.primary : p.textSecondary)
    }
    .layoutWeight(1)
    .padding({ top: 7, bottom: 6 })
    .scale({ x: this.pressedTab === idx ? 0.88 : 1, y: this.pressedTab === idx ? 0.88 : 1 })
    .animation({ duration: 130, curve: Curve.FastOutSlowIn })
    .onTouch((ev: TouchEvent) => {
      if (ev.type === TouchType.Down) {
        this.pressedTab = idx;
      } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
        this.pressedTab = -1;
      }
    })
    .onClick(() => {
      this.switchTab(idx);
    })
  }

  @Builder
  BottomNavBar(p: ThemePalette) {
    Row() {
      this.BottomNavItem(0, '仪表盘', $r('sys.symbol.house_fill'), p)
      this.BottomNavItem(1, '代理', $r('sys.symbol.list_bullet_square_fill'), p)
      this.BottomNavItem(2, '配置', $r('sys.symbol.folder_fill'), p)
      this.BottomNavItem(3, '工具', $r('sys.symbol.square_fill_grid_2x2'), p)
    }
    .width('100%')
    .padding({ bottom: this.bottomInset })
    .backgroundColor(p.surfaceBg)
    .border({ width: { top: 1 }, color: p.divider })
  }

  @Builder
  SideRailItem(idx: number, label: string, symbol: Resource, p: ThemePalette) {
    Stack({ alignContent: Alignment.Start }) {
      if (this.currentTab === idx) {
        Column()
          .width('100%')
          .height(44)
          .borderRadius(16)
          .backgroundColor(p.primaryContainer)
          .geometryTransition('side_nav_pill', { follow: false })
          .transition(TransitionEffect.OPACITY.animation({ duration: 150 }))
          .renderGroup(true)
      }
      Row({ space: 10 }) {
        SymbolGlyph(symbol)
          .fontSize(18)
          .fontColor([this.currentTab === idx ? p.onPrimaryContainer : p.textSecondary])
          .symbolEffect(
            new ScaleSymbolEffect(EffectScope.WHOLE, EffectDirection.UP),
            this.currentTab === idx
          )
        Text(label)
          .fontSize(14)
          .fontWeight(this.currentTab === idx ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.currentTab === idx ? p.onPrimaryContainer : p.textPrimary)
      }
      .width('100%')
      .height(44)
      .padding({ left: 14, right: 14 })
    }
    .width('100%')
    .onClick(() => {
      this.switchTab(idx);
    })
  }

  @Builder
  SideRail(p: ThemePalette) {
    Column({ space: 10 }) {
      Text('FlClash')
        .fontSize(18)
        .fontWeight(FontWeight.Bold)
        .fontColor(p.primary)
        .padding({ top: 12, bottom: 10 })

      this.SideRailItem(0, '仪表盘', $r('sys.symbol.house_fill'), p)
      this.SideRailItem(1, '代理', $r('sys.symbol.list_bullet_square_fill'), p)
      this.SideRailItem(2, '配置', $r('sys.symbol.folder_fill'), p)
      this.SideRailItem(3, '工具', $r('sys.symbol.square_fill_grid_2x2'), p)
    }
    .width(168)
    .height('100%')
    .padding({ left: 12, right: 12, top: this.topInset, bottom: this.bottomInset })
    .backgroundColor(p.surfaceBg)
    .border({ width: { right: 1 }, color: p.divider })
  }

  build() {
    Navigation(this.navStack) {
      if (this.isWideScreen) {
        Row() {
          this.SideRail(this.palette())
          Column() {
            this.MainTabContent()
          }
          .layoutWeight(1)
          .height('100%')
          .padding({ top: this.topInset, bottom: this.bottomInset })
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.palette().pageBg)
      } else {
        Column() {
          Column() {
            this.MainTabContent()
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ top: this.topInset })

          this.BottomNavBar(this.palette())
        }
        .width('100%')
        .height('100%')
        .backgroundColor(this.palette().pageBg)
      }
    }
    .hideTitleBar(true)
    .mode(NavigationMode.Stack)
    .navDestination(this.SubPageBuilder)
    .width('100%')
    .height('100%')
  }
}

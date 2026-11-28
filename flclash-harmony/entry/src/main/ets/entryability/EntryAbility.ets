import { AbilityConstant, Configuration, ConfigurationConstant, UIAbility, Want } from '@kit.AbilityKit';
import { display, window } from '@kit.ArkUI';
import { BusinessError } from '@kit.BasicServicesKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { FlClashController } from '../service/FlClashController';
import { ThemeService } from '../service/ThemeService';
import { SettingsStore } from '../service/SettingsStore';
import { BackgroundKeepAlive } from '../service/BackgroundKeepAlive';

const DOMAIN: number = 0x0000;
const TAG: string = 'FlClash.Entry';

export default class EntryAbility extends UIAbility {
  private mainWindow: window.Window | undefined = undefined;
  private onSizeChange = (winSize: window.Size): void => {
    this.updateWidthBreakpoint(winSize.width);
  };

  onCreate(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, 'EntryAbility onCreate');
    const systemDark = this.context.config.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate('systemDark', systemDark);
    this.captureWantUri(want);
    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (error) {
      const err = error as BusinessError;
      hilog.warn(DOMAIN, TAG, `setColorMode ignored: ${err.code}`);
    }
    BackgroundKeepAlive.init(this.context);
    FlClashController.get().bootstrap(this.context).catch((err: Error) => {
      hilog.error(DOMAIN, TAG, `bootstrap failed: ${err.message}`);
    });
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    this.captureWantUri(want);
  }

  onForeground(): void {
    FlClashController.get().setAppForeground(true);
  }

  onBackground(): void {
    FlClashController.get().setAppForeground(false);
  }

  private captureWantUri(want: Want): void {
    const uri = want.uri;
    if (uri && uri.length > 0) {
      AppStorage.setOrCreate('pendingImportUrl', uri);
    }
    const rawAction = want.parameters?.['widgetAction'];
    const widgetAction = rawAction !== undefined && rawAction !== null ? String(rawAction) : '';
    if (widgetAction === 'toggleVpn') {
      AppStorage.setOrCreate('pendingWidgetAction', widgetAction);
      FlClashController.get().consumePendingWidgetAction().catch(() => {});
    }
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    const systemDark = newConfig.colorMode === ConfigurationConstant.ColorMode.COLOR_MODE_DARK;
    AppStorage.setOrCreate('systemDark', systemDark);
    const settings = SettingsStore.cached();
    const isDark = ThemeService.resolveDark(settings.themeMode, systemDark);
    AppStorage.setOrCreate('isDark', isDark);
    ThemeService.applySystemBars(this.context, ThemeService.getPalette(settings.themeId, isDark, settings.pureBlack), isDark);
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err: BusinessError) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, `loadContent failed: ${err.code} ${err.message}`);
      }
    });

    windowStage.getMainWindow((err: BusinessError, win: window.Window) => {
      if (err.code) {
        return;
      }
      this.mainWindow = win;
      this.setupWindow(win);
      try {
        win.on('windowSizeChange', this.onSizeChange);
      } catch (_) {
        // ignore listener failure
      }
    });
  }

  private async setupWindow(win: window.Window): Promise<void> {
    try {
      await win.setWindowLayoutFullScreen(true);
      const props = win.getWindowProperties();
      this.updateWidthBreakpoint(props.windowRect.width);
      const density = display.getDefaultDisplaySync().densityPixels;
      const safeDensity = density > 0 ? density : 3;
      const sysAvoid = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_SYSTEM);
      const navAvoid = win.getWindowAvoidArea(window.AvoidAreaType.TYPE_NAVIGATION_INDICATOR);
      AppStorage.setOrCreate('topInset', Math.round(sysAvoid.topRect.height / safeDensity));
      AppStorage.setOrCreate('bottomInset', Math.round(navAvoid.bottomRect.height / safeDensity));
      const settings = SettingsStore.cached();
      const systemDark = AppStorage.get<boolean>('systemDark') ?? false;
      const isDark = ThemeService.resolveDark(settings.themeMode, systemDark);
      const palette = ThemeService.getPalette(settings.themeId, isDark, settings.pureBlack);
      try {
        win.setWindowBackgroundColor(palette.pageBg);
      } catch (_) {
        // ignore if unsupported
      }
      AppStorage.setOrCreate('isDark', isDark);
      await ThemeService.applySystemBars(
        this.context,
        palette,
        isDark
      );
    } catch (error) {
      const err = error as Error;
      hilog.warn(DOMAIN, TAG, `setupWindow warning: ${err.message}`);
    }
  }

  private updateWidthBreakpoint(pxWidth: number): void {
    try {
      const density = display.getDefaultDisplaySync().densityPixels;
      const safeDensity = density > 0 ? density : 3;
      const vpWidth = pxWidth / safeDensity;
      AppStorage.setOrCreate('isWideScreen', vpWidth >= 600);
    } catch (_) {
      AppStorage.setOrCreate('isWideScreen', false);
    }
  }

  onWindowStageDestroy(): void {
    try {
      this.mainWindow?.off('windowSizeChange', this.onSizeChange);
    } catch (_) {
      // ignore
    }
    this.mainWindow = undefined;
  }

  onDestroy(): void {
    FlClashController.get().dispose();
    BackgroundKeepAlive.dispose();
  }
}

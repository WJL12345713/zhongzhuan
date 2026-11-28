import { common } from '@kit.AbilityKit';
import { curves } from '@kit.ArkUI';
import { formatErrorMessage, Proxy, ProxyGroup, ProxyType } from 'proxy_core';
import { DesignTokens, EmptyStateCard, ListDataSource } from '../components/DesignComponents';
import { FlClashController } from '../service/FlClashController';
import { SettingsStore } from '../service/SettingsStore';
import { ThemePalette, ThemeService } from '../service/ThemeService';
import { delayColorHex, formatDateTimeWithSeconds } from '../utils/FormatUtils';

function formatNodeDelayText(d: number): string {
  if (d === -2) {
    return '超时';
  }
  if (d < 0) {
    return '';
  }
  return `${d} ms`;
}

function createEmptyProxy(): Proxy {
  return {
    name: '',
    type: ProxyType.Direct,
    display: '',
    latency: -1
  } as Proxy;
}

@Component
struct GroupChainSubtitle {
  @Prop groupName: string = '';
  @Prop groupType: string = '';
  @Prop fallbackNow: string = '';
  @StorageProp('proxySelectedRev') @Watch('syncLabel') selectedRev: number = 0;
  @StorageProp('themeId') themeId: string = 'indigo';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('pureBlack') pureBlack: boolean = false;
  @State label: string = '';

  aboutToAppear(): void {
    this.syncLabel();
  }

  syncLabel(): void {
    const map = AppStorage.get<Record<string, string>>('proxySelectedMap');
    const groups = AppStorage.get<ProxyGroup[]>('cachedProxyGroups') ?? [];
    const first = (map && map[this.groupName]) ? map[this.groupName] : this.fallbackNow;
    if (!first || first.length === 0) {
      this.label = '--';
      return;
    }
    const chain: string[] = [first];
    let cursor = first;
    for (let depth = 0; depth < 4; depth++) {
      let nextVal = '';
      for (let i = 0; i < groups.length; i++) {
        if (groups[i].name === cursor) {
          nextVal = (map && map[cursor]) ? map[cursor] : (groups[i].now ?? '');
          break;
        }
      }
      if (nextVal.length === 0 || nextVal === cursor) {
        break;
      }
      chain.push(nextVal);
      cursor = nextVal;
    }
    this.label = chain.join(' → ');
  }

  build() {
    Text(`${this.groupType} · ${this.label.length > 0 ? this.label : (this.fallbackNow || '--')}`)
      .fontSize(12)
      .fontColor(ThemeService.getPalette(this.themeId, this.isDark, this.pureBlack).textSecondary)
      .maxLines(1)
      .textOverflow({ overflow: TextOverflow.Ellipsis })
  }
}

@Component
struct GroupTabPill {
  @Prop groupName: string = '';
  @Prop count: number = 0;
  @StorageProp('activeProxyGroupName') activeGroupName: string = '';
  @StorageProp('themeId') themeId: string = 'indigo';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('pureBlack') pureBlack: boolean = false;
  @State pressed: boolean = false;
  onSelect: () => void = () => {};

  private palette(): ThemePalette {
    return ThemeService.getPalette(this.themeId, this.isDark, this.pureBlack);
  }

  build() {
    Stack({ alignContent: Alignment.Center }) {
      if (this.activeGroupName === this.groupName) {
        Column()
          .width('100%')
          .height('100%')
          .borderRadius(DesignTokens.RADIUS_PILL)
          .backgroundColor(this.palette().primary)
          .geometryTransition('proxy_group_pill', { follow: false })
          .transition(TransitionEffect.OPACITY.animation({ duration: 150 }))
          .renderGroup(true)
      } else {
        Column()
          .width('100%')
          .height('100%')
          .borderRadius(DesignTokens.RADIUS_PILL)
          .backgroundColor(this.palette().chipBg)
      }

      Text(`${this.groupName} (${this.count})`)
        .fontSize(13)
        .fontWeight(this.activeGroupName === this.groupName ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(this.activeGroupName === this.groupName ? this.palette().onPrimary : this.palette().textPrimary)
        .padding({ left: 14, right: 14, top: 7, bottom: 7 })
    }
    .constraintSize({ minHeight: 34 })
    .height(34)
    .scale({ x: this.pressed ? 0.92 : 1, y: this.pressed ? 0.92 : 1 })
    .animation({ duration: 140, curve: Curve.FastOutSlowIn })
    .onTouch((ev: TouchEvent) => {
      if (ev.type === TouchType.Down) {
        this.pressed = true;
      } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
        this.pressed = false;
      }
    })
    .onClick(() => {
      this.onSelect();
    })
  }
}

@Reusable
@Component
struct ProxyNodeCard {
  @Prop groupName: string = '';
  @Prop proxy: Proxy = createEmptyProxy();
  @StorageProp('themeId') themeId: string = 'indigo';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('pureBlack') pureBlack: boolean = false;
  @StorageProp('proxiesCompact') compact: boolean = false;
  @StorageProp('proxySelectedRev') @Watch('syncSelectionAnimated') selectedRev: number = 0;
  @StorageProp('proxyDelaysRev') @Watch('syncDelayAnimated') delaysRev: number = 0;

  @State isSelected: boolean = false;
  @State delay: number = -1;
  @State pressed: boolean = false;
  @State cardScale: number = 1;

  onSelect: () => void = () => {};
  onTestDelay: () => void = () => {};
  private scaleTimerId: number = -1;

  private clearScaleTimer(): void {
    if (this.scaleTimerId >= 0) {
      clearTimeout(this.scaleTimerId);
      this.scaleTimerId = -1;
    }
  }

  aboutToAppear(): void {
    this.syncSelection(false);
    this.syncDelay(false);
  }

  aboutToDisappear(): void {
    this.clearScaleTimer();
  }

  aboutToReuse(params: Record<string, Object>): void {
    this.clearScaleTimer();
    if (params['groupName'] !== undefined) {
      this.groupName = params['groupName'] as string;
    }
    if (params['proxy'] !== undefined) {
      this.proxy = params['proxy'] as Proxy;
    }
    if (params['onSelect'] !== undefined) {
      this.onSelect = params['onSelect'] as () => void;
    }
    if (params['onTestDelay'] !== undefined) {
      this.onTestDelay = params['onTestDelay'] as () => void;
    }
    this.pressed = false;
    this.cardScale = 1;
    this.syncSelection(false);
    this.syncDelay(false);
  }

  syncSelectionAnimated(): void {
    this.syncSelection(true);
  }

  syncDelayAnimated(): void {
    this.syncDelay(true);
  }

  syncSelection(animate: boolean = true): void {
    const map = AppStorage.get<Record<string, string>>('proxySelectedMap');
    const cur = map ? (map[this.groupName] ?? '') : '';
    const nextSel = cur.length > 0 && cur === this.proxy.name;
    if (nextSel !== this.isSelected) {
      this.clearScaleTimer();
      if (!animate) {
        this.isSelected = nextSel;
        this.cardScale = 1;
        return;
      }
      try {
        this.getUIContext().animateTo({ curve: curves.springMotion(0.28, 0.72) }, () => {
          this.isSelected = nextSel;
          this.cardScale = nextSel ? 1.02 : 1;
        });
      } catch (_) {
        this.isSelected = nextSel;
        this.cardScale = 1;
        return;
      }
      if (nextSel) {
        this.scaleTimerId = setTimeout(() => {
          this.scaleTimerId = -1;
          try {
            this.getUIContext().animateTo({ curve: curves.springMotion(0.30, 0.78) }, () => {
              this.cardScale = 1;
            });
          } catch (_) {
            this.cardScale = 1;
          }
        }, 120);
      }
    }
  }

  syncDelay(animate: boolean = true): void {
    const map = AppStorage.get<Record<string, number>>('proxyDelayMap');
    const val = map ? map[this.proxy.name] : undefined;
    const nextDelay = val !== undefined ? val : (this.proxy.latency ?? -1);
    if (nextDelay !== this.delay) {
      if (!animate) {
        this.delay = nextDelay;
        return;
      }
      this.getUIContext().animateTo({ curve: curves.springMotion(0.30, 0.80) }, () => {
        this.delay = nextDelay;
      });
    }
  }

  private palette(): ThemePalette {
    return ThemeService.getPalette(this.themeId, this.isDark, this.pureBlack);
  }

  build() {
    Column({ space: this.compact ? 4 : 8 }) {
      Row({ space: 6 }) {
        if (this.isSelected) {
          Text('●')
            .fontSize(9)
            .fontColor(this.palette().primary)
            .transition(TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.3, y: 0.3 })))
        }
        Text(this.proxy.name)
          .fontSize(this.compact ? 14 : 15)
          .fontWeight(this.isSelected ? FontWeight.Medium : FontWeight.Normal)
          .fontColor(this.isSelected ? this.palette().primary : this.palette().textPrimary)
          .maxLines(this.compact ? 1 : 2)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)

      Row() {
        Text(this.proxy.type)
          .fontSize(12)
          .fontColor(this.palette().textSecondary)
          .maxLines(1)
          .textOverflow({ overflow: TextOverflow.Ellipsis })
          .layoutWeight(1)

        if (this.delay === 0) {
          Row({ space: 3 }) {
            LoadingProgress()
              .width(12)
              .height(12)
              .color(this.palette().primary)
            Text('测速')
              .fontSize(12)
              .fontColor(this.palette().primary)
          }
          .transition(TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.75, y: 0.75 })))
        } else if (this.delay !== -1) {
          Text(formatNodeDelayText(this.delay))
            .fontSize(12)
            .fontWeight(FontWeight.Medium)
            .fontColor(delayColorHex(this.delay, this.palette().success, this.palette().warning, this.palette().danger, this.palette().textSecondary))
            .transition(TransitionEffect.OPACITY.combine(TransitionEffect.scale({ x: 0.75, y: 0.75 })))
        }
      }
      .width('100%')
    }
    .width('100%')
    .padding(this.compact ? 10 : 12)
    .borderRadius(16)
    .backgroundColor(this.isSelected ? this.palette().selectedBg : this.palette().cardBg)
    .border({
      width: this.isSelected ? 1.5 : 1,
      color: this.isSelected ? this.palette().selectedBorder : this.palette().divider
    })
    .scale({ x: this.pressed ? 0.93 : this.cardScale, y: this.pressed ? 0.93 : this.cardScale })
    .animation({ duration: 150, curve: Curve.FastOutSlowIn })
    .onTouch((ev: TouchEvent) => {
      if (ev.type === TouchType.Down) {
        this.pressed = true;
      } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
        this.pressed = false;
      }
    })
    .onClick(() => {
      this.onSelect();
    })
    .gesture(
      LongPressGesture()
        .onAction(() => {
          this.pressed = false;
          this.onTestDelay();
        })
    )
  }
}

@Component
export struct ProxiesView {
  @Prop @Watch('rebuildGroupCaches') isWide: boolean = false;
  onJumpToTab: (index: number) => void = () => {};
  @StorageProp('themeId') themeId: string = 'indigo';
  @StorageProp('isDark') isDark: boolean = false;
  @StorageProp('pureBlack') pureBlack: boolean = false;
  @StorageProp('proxiesRevision') @Watch('onProxiesUpdated') proxiesRevision: number = 0;
  @StorageProp('lastSubscriptionRefreshTime') lastSubscriptionRefreshTime: number = 0;
  @StorageProp('activeProfileUpdatedAt') activeProfileUpdatedAt: number = 0;
  @StorageProp('activeProfileId') activeProfileId: string = '';
  @StorageProp('activeProfileIsUrl') activeProfileIsUrl: boolean = false;

  @State groups: ProxyGroup[] = [];
  @State activeGroupName: string = '';
  @State activeGroupIndex: number = 0;
  @State @Watch('rebuildGroupCaches') searchKeyword: string = '';
  @State viewMode: 'tab' | 'list' = 'tab';
  @State sortMode: 'default' | 'delay' | 'name' = 'default';
  @State compactCards: boolean = false;
  @State hideTimeout: boolean = false;
  @State testingGroup: boolean = false;
  @State expandedGroups: string[] = [];
  @State delayOverrides: Record<string, number> = {};
  @State selectedByGroup: Record<string, string> = {};
  @State @Watch('rebuildGroupCaches') sortRevision: number = 0;
  @State testBtnPressed: boolean = false;
  @State showStyleSheet: boolean = false;
  @State refreshing: boolean = false;
  @State refreshPressed: boolean = false;
  @State stylePressed: boolean = false;
  @State groupRowsMap: Record<string, Proxy[][]> = {};

  private groupDataSources: Record<string, ListDataSource<Proxy>> = {};
  private testGeneration: number = 0;
  private controller: FlClashController = FlClashController.get();
  private swiperController: SwiperController = new SwiperController();
  private groupTabScroller: ListScroller = new ListScroller();

  aboutToAppear(): void {
    const s = SettingsStore.cached();
    this.viewMode = s.proxiesViewMode;
    this.sortMode = s.proxiesSort;
    this.compactCards = s.proxiesCompact;
    this.hideTimeout = s.hideTimeoutProxies;
    AppStorage.setOrCreate('proxiesCompact', s.proxiesCompact);
    this.onProxiesUpdated();
    this.controller.refreshProxyGroups().catch(() => {});
  }

  onProxiesUpdated(): void {
    const list = this.controller.getCachedProxyGroups();
    this.groups = list;
    const synced: Record<string, string> = {};
    for (let i = 0; i < list.length; i++) {
      synced[list[i].name] = list[i].now ?? '';
    }
    this.selectedByGroup = synced;
    AppStorage.setOrCreate('proxySelectedMap', synced);
    const prevSelRev = AppStorage.get<number>('proxySelectedRev') ?? 0;
    AppStorage.setOrCreate('proxySelectedRev', prevSelRev + 1);

    if (list.length === 0) {
      this.activeGroupName = '';
      this.activeGroupIndex = 0;
      this.groupRowsMap = {};
      AppStorage.setOrCreate('activeProxyGroupName', '');
      return;
    }
    let foundIdx = -1;
    for (let i = 0; i < list.length; i++) {
      if (list[i].name === this.activeGroupName) {
        foundIdx = i;
        break;
      }
    }
    if (foundIdx < 0) {
      foundIdx = 0;
      this.activeGroupName = list[0].name;
    }
    this.activeGroupIndex = foundIdx;
    AppStorage.setOrCreate('activeProxyGroupName', this.activeGroupName);
    if (this.expandedGroups.length === 0) {
      const defaults: string[] = [list[0].name];
      if (list.length > 1) {
        defaults.push(list[1].name);
      }
      this.expandedGroups = defaults;
    }
    this.rebuildGroupCaches();
  }

  private getGroupDataSource(groupName: string): ListDataSource<Proxy> {
    let ds = this.groupDataSources[groupName];
    if (!ds) {
      ds = new ListDataSource<Proxy>();
      this.groupDataSources[groupName] = ds;
    }
    return ds;
  }

  rebuildGroupCaches(): void {
    const cols = this.isWide ? 3 : 2;
    const nextRows: Record<string, Proxy[][]> = {};
    for (let i = 0; i < this.groups.length; i++) {
      const g = this.groups[i];
      const filtered = this.filterAndSort(g.proxies);
      this.getGroupDataSource(g.name).replaceAll(filtered);
      nextRows[g.name] = this.chunkProxies(filtered, cols);
    }
    this.groupRowsMap = nextRows;
  }

  private palette(): ThemePalette {
    return ThemeService.getPalette(this.themeId, this.isDark, this.pureBlack);
  }

  private copySelectedMap(): Record<string, string> {
    const next: Record<string, string> = {};
    const keys = Object.keys(this.selectedByGroup);
    for (let i = 0; i < keys.length; i++) {
      next[keys[i]] = this.selectedByGroup[keys[i]];
    }
    return next;
  }

  private copyDelayMap(): Record<string, number> {
    const next: Record<string, number> = {};
    const keys = Object.keys(this.delayOverrides);
    for (let i = 0; i < keys.length; i++) {
      next[keys[i]] = this.delayOverrides[keys[i]];
    }
    return next;
  }

  private pushDelayMapToStorage(next: Record<string, number>): void {
    this.delayOverrides = next;
    AppStorage.setOrCreate('proxyDelayMap', next);
    const prev = AppStorage.get<number>('proxyDelaysRev') ?? 0;
    AppStorage.setOrCreate('proxyDelaysRev', prev + 1);
  }

  private pushSelectedMapToStorage(next: Record<string, string>): void {
    this.selectedByGroup = next;
    AppStorage.setOrCreate('proxySelectedMap', next);
    const prev = AppStorage.get<number>('proxySelectedRev') ?? 0;
    AppStorage.setOrCreate('proxySelectedRev', prev + 1);
  }

  private selectGroupByIndex(idx: number, syncSwiper: boolean): void {
    if (idx < 0 || idx >= this.groups.length) {
      return;
    }
    const name = this.groups[idx].name;
    this.getUIContext().animateTo({
      curve: curves.springMotion(0.32, 0.78)
    }, () => {
      this.activeGroupIndex = idx;
      this.activeGroupName = name;
      AppStorage.setOrCreate('activeProxyGroupName', name);
    });
    if (syncSwiper) {
      this.swiperController.changeIndex(idx, true);
    }
    try {
      this.groupTabScroller.scrollToIndex(idx, true, ScrollAlign.CENTER);
    } catch (_) {
      // ignore if list not mounted
    }
  }

  private setActiveGroupByName(groupName: string): void {
    for (let i = 0; i < this.groups.length; i++) {
      if (this.groups[i].name === groupName) {
        this.selectGroupByIndex(i, true);
        return;
      }
    }
  }

  private selectedNameOf(group: ProxyGroup): string {
    const val = this.selectedByGroup[group.name];
    if (val !== undefined && val.length > 0) {
      return val;
    }
    return group.now ?? '';
  }

  private findGroupByName(name: string): ProxyGroup | undefined {
    for (let i = 0; i < this.groups.length; i++) {
      if (this.groups[i].name === name) {
        return this.groups[i];
      }
    }
    return undefined;
  }

  private isGroupName(name: string): boolean {
    return this.findGroupByName(name) !== undefined;
  }

  private resolveChainLabel(group: ProxyGroup): string {
    const first = this.selectedNameOf(group);
    if (first.length === 0) {
      return '--';
    }
    const chain: string[] = [first];
    let cursor = first;
    for (let depth = 0; depth < 4; depth++) {
      const sub = this.findGroupByName(cursor);
      if (!sub) {
        break;
      }
      const nextName = this.selectedNameOf(sub);
      if (nextName.length === 0 || nextName === cursor) {
        break;
      }
      chain.push(nextName);
      cursor = nextName;
    }
    return chain.join(' → ');
  }

  private currentGroup(): ProxyGroup | undefined {
    for (let i = 0; i < this.groups.length; i++) {
      if (this.groups[i].name === this.activeGroupName) {
        return this.groups[i];
      }
    }
    return this.groups.length > 0 ? this.groups[0] : undefined;
  }

  private filteredCountOf(group: ProxyGroup): number {
    const rows = this.groupRowsMap[group.name];
    if (!rows) {
      return group.proxies.length;
    }
    let total = 0;
    for (let i = 0; i < rows.length; i++) {
      total += rows[i].length;
    }
    return total;
  }

  private delayOf(proxy: Proxy): number {
    const overrideVal = this.delayOverrides[proxy.name];
    if (overrideVal !== undefined) {
      return overrideVal;
    }
    return proxy.latency ?? -1;
  }

  private filterAndSort(proxies: Proxy[]): Proxy[] {
    const kw = this.searchKeyword.trim().toLowerCase();
    const filtered: Proxy[] = [];
    for (let i = 0; i < proxies.length; i++) {
      const p = proxies[i];
      if (kw.length > 0 && p.name.toLowerCase().indexOf(kw) < 0 && p.type.toLowerCase().indexOf(kw) < 0) {
        continue;
      }
      const d = this.delayOf(p);
      if (this.hideTimeout && (d === 0 || d === -2)) {
        continue;
      }
      filtered.push(p);
    }
    if (this.sortMode === 'name') {
      filtered.sort((a: Proxy, b: Proxy) => a.name.localeCompare(b.name));
    } else if (this.sortMode === 'delay') {
      filtered.sort((a: Proxy, b: Proxy) => {
        const da = this.delayOf(a);
        const db = this.delayOf(b);
        const normA = da > 0 ? da : 999999;
        const normB = db > 0 ? db : 999999;
        return normA - normB;
      });
    }
    return filtered;
  }

  private chunkProxies(list: Proxy[], cols: number): Proxy[][] {
    const rows: Proxy[][] = [];
    const safeCols = cols > 0 ? cols : 2;
    for (let i = 0; i < list.length; i += safeCols) {
      const row: Proxy[] = [];
      for (let j = 0; j < safeCols && i + j < list.length; j++) {
        row.push(list[i + j]);
      }
      rows.push(row);
    }
    return rows;
  }

  private async handleSelectProxy(group: ProxyGroup, proxy: Proxy): Promise<void> {
    if (group.type !== ProxyType.Selector) {
      if (this.isGroupName(proxy.name)) {
        this.setActiveGroupByName(proxy.name);
        if (this.viewMode === 'list' && !this.isExpanded(proxy.name)) {
          this.toggleExpand(proxy.name);
        }
        return;
      }
      this.toast(`${group.type} 分组为自动策略，无法手动切换`);
      return;
    }

    const prev = this.selectedNameOf(group);
    const optimistic = this.copySelectedMap();
    optimistic[group.name] = proxy.name;
    this.pushSelectedMapToStorage(optimistic);

    try {
      await this.controller.selectProxy(group.name, proxy.name);
      this.toast(`已切换至 ${proxy.name}`);
    } catch (error) {
      const rollback = this.copySelectedMap();
      rollback[group.name] = prev;
      this.pushSelectedMapToStorage(rollback);
      this.toast(formatErrorMessage(error as Object, '切换节点失败'));
    }
  }

  private async handleTestSingle(proxy: Proxy): Promise<void> {
    const next = this.copyDelayMap();
    next[proxy.name] = 0;
    this.pushDelayMapToStorage(next);
    try {
      const d = await this.controller.testSingleDelay(proxy.name);
      const updated = this.copyDelayMap();
      updated[proxy.name] = d > 0 ? d : -2;
      this.pushDelayMapToStorage(updated);
      if (this.sortMode === 'delay') {
        this.sortRevision++;
      }
    } catch (_) {
      const updated = this.copyDelayMap();
      updated[proxy.name] = -2;
      this.pushDelayMapToStorage(updated);
    }
  }

  private async handleTestGroup(group: ProxyGroup): Promise<void> {
    if (this.testingGroup || group.proxies.length === 0) {
      return;
    }
    this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.80) }, () => {
      this.testingGroup = true;
    });
    const gen = ++this.testGeneration;
    const names = group.proxies.map((p: Proxy) => p.name);

    const loadingMap = this.copyDelayMap();
    for (let i = 0; i < names.length; i++) {
      loadingMap[names[i]] = 0;
    }
    this.pushDelayMapToStorage(loadingMap);

    try {
      await this.controller.testGroupDelays(names, (partialMap: Map<string, number>) => {
        if (gen !== this.testGeneration) {
          return;
        }
        const merged = this.copyDelayMap();
        partialMap.forEach((val: number, k: string) => {
          merged[k] = val > 0 ? val : -2;
        });
        this.pushDelayMapToStorage(merged);
      });
      if (gen === this.testGeneration && (this.sortMode === 'delay' || this.hideTimeout)) {
        this.getUIContext().animateTo({ curve: curves.springMotion(0.35, 0.85) }, () => {
          this.sortRevision++;
        });
      }
    } catch (error) {
      this.toast(`测速失败: ${formatErrorMessage(error as Object, '测速异常')}`);
    } finally {
      if (gen === this.testGeneration) {
        this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.80) }, () => {
          this.testingGroup = false;
        });
      }
    }
  }

  private async persistProxyStyle(): Promise<void> {
    try {
      const context = this.getUIContext().getHostContext() as common.Context;
      const settings = SettingsStore.cached();
      settings.proxiesViewMode = this.viewMode;
      settings.proxiesSort = this.sortMode;
      settings.proxiesCompact = this.compactCards;
      settings.hideTimeoutProxies = this.hideTimeout;
      AppStorage.setOrCreate('proxiesCompact', this.compactCards);
      await SettingsStore.save(context, settings);
    } catch (_) {
      // ignore storage save failures
    }
  }

  private isExpanded(name: string): boolean {
    return this.expandedGroups.indexOf(name) >= 0;
  }

  private toggleExpand(name: string): void {
    const idx = this.expandedGroups.indexOf(name);
    const next = this.expandedGroups.slice();
    if (idx >= 0) {
      next.splice(idx, 1);
    } else {
      next.push(name);
    }
    this.getUIContext().animateTo({ curve: curves.springMotion(0.34, 0.82) }, () => {
      this.expandedGroups = next;
    });
  }

  @Builder
  StyleSheetBuilder() {
    Column({ space: 16 }) {
      Column({ space: 8 }) {
        Text('视图模式')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textSecondary)
          .width('100%')

        Row({ space: 8 }) {
          Button('分组标签页')
            .layoutWeight(1)
            .constraintSize({ minHeight: 40 })
            .fontSize(13)
            .fontColor(this.viewMode === 'tab' ? this.palette().onPrimary : this.palette().textPrimary)
            .backgroundColor(this.viewMode === 'tab' ? this.palette().primary : this.palette().chipBg)
            .borderRadius(DesignTokens.RADIUS_MD)
            .onClick(() => {
              this.getUIContext().animateTo({ curve: curves.springMotion(0.34, 0.82) }, () => {
                this.viewMode = 'tab';
              });
              this.persistProxyStyle();
            })

          Button('列表展开')
            .layoutWeight(1)
            .constraintSize({ minHeight: 40 })
            .fontSize(13)
            .fontColor(this.viewMode === 'list' ? this.palette().onPrimary : this.palette().textPrimary)
            .backgroundColor(this.viewMode === 'list' ? this.palette().primary : this.palette().chipBg)
            .borderRadius(DesignTokens.RADIUS_MD)
            .onClick(() => {
              this.getUIContext().animateTo({ curve: curves.springMotion(0.34, 0.82) }, () => {
                this.viewMode = 'list';
              });
              this.persistProxyStyle();
            })
        }
        .width('100%')
      }

      Column({ space: 8 }) {
        Text('节点排序')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textSecondary)
          .width('100%')

        Row({ space: 8 }) {
          Button('默认')
            .layoutWeight(1)
            .constraintSize({ minHeight: 40 })
            .fontSize(13)
            .fontColor(this.sortMode === 'default' ? this.palette().onPrimary : this.palette().textPrimary)
            .backgroundColor(this.sortMode === 'default' ? this.palette().primary : this.palette().chipBg)
            .borderRadius(DesignTokens.RADIUS_MD)
            .onClick(() => {
              this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.82) }, () => {
                this.sortMode = 'default';
                this.sortRevision++;
              });
              this.persistProxyStyle();
            })

          Button('延迟升序')
            .layoutWeight(1)
            .constraintSize({ minHeight: 40 })
            .fontSize(13)
            .fontColor(this.sortMode === 'delay' ? this.palette().onPrimary : this.palette().textPrimary)
            .backgroundColor(this.sortMode === 'delay' ? this.palette().primary : this.palette().chipBg)
            .borderRadius(DesignTokens.RADIUS_MD)
            .onClick(() => {
              this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.82) }, () => {
                this.sortMode = 'delay';
                this.sortRevision++;
              });
              this.persistProxyStyle();
            })

          Button('名称')
            .layoutWeight(1)
            .constraintSize({ minHeight: 40 })
            .fontSize(13)
            .fontColor(this.sortMode === 'name' ? this.palette().onPrimary : this.palette().textPrimary)
            .backgroundColor(this.sortMode === 'name' ? this.palette().primary : this.palette().chipBg)
            .borderRadius(DesignTokens.RADIUS_MD)
            .onClick(() => {
              this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.82) }, () => {
                this.sortMode = 'name';
                this.sortRevision++;
              });
              this.persistProxyStyle();
            })
        }
        .width('100%')
      }

      Column({ space: 8 }) {
        Text('卡片密度')
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().textSecondary)
          .width('100%')

        Row({ space: 8 }) {
          Button('标准卡片')
            .layoutWeight(1)
            .constraintSize({ minHeight: 40 })
            .fontSize(13)
            .fontColor(!this.compactCards ? this.palette().onPrimary : this.palette().textPrimary)
            .backgroundColor(!this.compactCards ? this.palette().primary : this.palette().chipBg)
            .borderRadius(DesignTokens.RADIUS_MD)
            .onClick(() => {
              this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.82) }, () => {
                this.compactCards = false;
              });
              this.persistProxyStyle();
            })

          Button('紧凑布局')
            .layoutWeight(1)
            .constraintSize({ minHeight: 40 })
            .fontSize(13)
            .fontColor(this.compactCards ? this.palette().onPrimary : this.palette().textPrimary)
            .backgroundColor(this.compactCards ? this.palette().primary : this.palette().chipBg)
            .borderRadius(DesignTokens.RADIUS_MD)
            .onClick(() => {
              this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.82) }, () => {
                this.compactCards = true;
              });
              this.persistProxyStyle();
            })
        }
        .width('100%')
      }

      Row() {
        Column({ space: 2 }) {
          Text('隐藏超时节点')
            .fontSize(14)
            .fontWeight(FontWeight.Medium)
            .fontColor(this.palette().textPrimary)
          Text('自动过滤测速失败或超时的节点')
            .fontSize(11)
            .fontColor(this.palette().textSecondary)
        }
        .alignItems(HorizontalAlign.Start)
        .layoutWeight(1)

        Toggle({ type: ToggleType.Switch, isOn: this.hideTimeout })
          .selectedColor(this.palette().primary)
          .onChange((isOn: boolean) => {
            if (isOn !== this.hideTimeout) {
              this.getUIContext().animateTo({ curve: curves.springMotion(0.32, 0.82) }, () => {
                this.hideTimeout = isOn;
                this.sortRevision++;
              });
              this.persistProxyStyle();
            }
          })
      }
      .width('100%')
      .padding({ top: 4 })
    }
    .width('100%')
    .padding({ left: 20, right: 20, top: 8, bottom: 28 })
  }

  private latestSubRefreshMs(): number {
    return this.activeProfileUpdatedAt > 0 ? this.activeProfileUpdatedAt : this.lastSubscriptionRefreshTime;
  }

  private async handleRefresh(): Promise<void> {
    if (this.refreshing) {
      return;
    }
    this.refreshing = true;
    try {
      if (this.activeProfileIsUrl && this.activeProfileId.length > 0) {
        await this.controller.updateProfile(this.activeProfileId);
        this.onProxiesUpdated();
        this.toast(this.groups.length > 0
          ? `已更新订阅并加载 ${this.groups.length} 个策略组`
          : '订阅已更新');
      } else {
        const list = await this.controller.refreshProxyGroups(true);
        this.onProxiesUpdated();
        if (list.length > 0) {
          this.toast(`已刷新 ${list.length} 个策略组`);
        } else {
          this.toast('暂无策略组，请先在“配置”页激活订阅');
        }
      }
    } catch (error) {
      this.toast(formatErrorMessage(error as Object, '刷新失败'));
    } finally {
      this.refreshing = false;
    }
  }

  private toast(msg: string): void {
    try {
      this.getUIContext().getPromptAction().showToast({ message: msg, duration: 2000 });
    } catch (_) {
      // ignore
    }
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Column({ space: 10 }) {
        Row({ space: 10 }) {
          Column({ space: 3 }) {
            Row({ space: 8 }) {
              Text('代理')
                .fontSize(26)
                .fontWeight(FontWeight.Bold)
                .fontColor(this.palette().textPrimary)
              if (this.groups.length > 0) {
                Text(`${this.groups.length} 组`)
                  .fontSize(13)
                  .fontWeight(FontWeight.Medium)
                  .fontColor(this.palette().textSecondary)
                  .backgroundColor(this.palette().chipBg)
                  .borderRadius(DesignTokens.RADIUS_PILL)
                  .padding({ left: 10, right: 10, top: 3, bottom: 3 })
              }
            }
            .alignItems(VerticalAlign.Center)

            Text(this.latestSubRefreshMs() > 0
              ? `订阅更新于 ${formatDateTimeWithSeconds(this.latestSubRefreshMs())}`
              : '订阅暂未更新')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().textSecondary)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)

          Row({ space: 5 }) {
            SymbolGlyph($r('sys.symbol.slider_horizontal_2'))
              .fontSize(16)
              .fontColor([this.palette().primary])
            Text('样式')
              .fontSize(14)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().primary)
          }
          .constraintSize({ minHeight: 38 })
          .backgroundColor(this.palette().chipBg)
          .borderRadius(DesignTokens.RADIUS_PILL)
          .padding({ left: 14, right: 14, top: 7, bottom: 7 })
          .scale({ x: this.stylePressed ? 0.93 : 1, y: this.stylePressed ? 0.93 : 1 })
          .animation({ duration: 130, curve: Curve.FastOutSlowIn })
          .onTouch((ev: TouchEvent) => {
            if (ev.type === TouchType.Down) {
              this.stylePressed = true;
            } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
              this.stylePressed = false;
            }
          })
          .onClick(() => {
            this.showStyleSheet = true;
          })
        }
        .width('100%')
        .alignItems(VerticalAlign.Center)
        .padding({ left: 16, right: 16, top: 6 })

        Row({ space: 8 }) {
          SymbolGlyph($r('sys.symbol.magnifyingglass'))
            .fontSize(16)
            .fontColor([this.palette().textSecondary])
          TextInput({ text: this.searchKeyword, placeholder: '搜索节点名或协议...' })
            .layoutWeight(1)
            .height(38)
            .fontSize(14)
            .fontColor(this.palette().textPrimary)
            .placeholderColor(this.palette().textSecondary)
            .backgroundColor('#00000000')
            .padding({ left: 0, right: 0 })
            .onChange((val: string) => {
              this.searchKeyword = val;
            })
          if (this.searchKeyword.length > 0) {
            SymbolGlyph($r('sys.symbol.xmark_circle_fill'))
              .fontSize(16)
              .fontColor([this.palette().textSecondary])
              .onClick(() => {
                this.searchKeyword = '';
              })
          }
        }
        .height(42)
        .backgroundColor(this.palette().cardBg)
        .borderRadius(DesignTokens.RADIUS_PILL)
        .border({ width: 1, color: this.palette().divider })
        .padding({ left: 14, right: 14 })
        .margin({ left: 16, right: 16 })

        if (this.groups.length === 0) {
          Column() {
            EmptyStateCard({
              symbol: $r('sys.symbol.list_bullet_square_fill'),
              title: '暂无策略组',
              subtitle: '请先在“配置”页导入并激活订阅，再点击下方按钮刷新节点',
              actionLabel: '前往配置',
              primaryColor: this.palette().primary,
              onPrimaryColor: this.palette().onPrimary,
              textPrimaryColor: this.palette().textPrimary,
              textSecondaryColor: this.palette().textSecondary,
              chipBgColor: this.palette().chipBg,
              onAction: () => {
                this.onJumpToTab(2);
              }
            })
          }
          .layoutWeight(1)
          .width('100%')
          .padding({ bottom: 72 })
          .justifyContent(FlexAlign.Center)
        } else if (this.viewMode === 'tab') {
          List({ scroller: this.groupTabScroller, space: 8 }) {
            ForEach(this.groups, (group: ProxyGroup, idx: number) => {
              ListItem() {
                GroupTabPill({
                  groupName: group.name,
                  count: group.proxies.length,
                  onSelect: () => {
                    this.selectGroupByIndex(idx, true);
                  }
                })
              }
            }, (group: ProxyGroup) => group.name)
          }
          .listDirection(Axis.Horizontal)
          .scrollBar(BarState.Off)
          .height(38)
          .width('100%')
          .contentStartOffset(16)
          .contentEndOffset(16)

          if (this.currentGroup() !== undefined) {
            Row({ space: 8 }) {
              Text(this.currentGroup()!.type)
                .fontSize(12)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().primary)
                .backgroundColor(this.palette().chipBg)
                .borderRadius(DesignTokens.RADIUS_SM)
                .padding({ left: 8, right: 8, top: 3, bottom: 3 })

              Text(`当前: ${this.resolveChainLabel(this.currentGroup()!)}`)
                .fontSize(14)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().textPrimary)
                .maxLines(1)
                .textOverflow({ overflow: TextOverflow.Ellipsis })
                .layoutWeight(1)

              Text(`${this.filteredCountOf(this.currentGroup()!)} 节点`)
                .fontSize(13)
                .fontColor(this.palette().textSecondary)
            }
            .width('100%')
            .backgroundColor(this.palette().cardBg)
            .borderRadius(DesignTokens.RADIUS_MD)
            .border({ width: 1, color: this.palette().divider })
            .padding({ left: 12, right: 12, top: 9, bottom: 9 })
            .margin({ left: 16, right: 16 })
          }

          Swiper(this.swiperController) {
            ForEach(this.groups, (group: ProxyGroup) => {
              if ((this.groupRowsMap[group.name]?.length ?? 0) === 0) {
                Column() {
                  EmptyStateCard({
                    symbol: $r('sys.symbol.magnifyingglass'),
                    title: '没有匹配的节点',
                    subtitle: this.searchKeyword.trim().length > 0
                      ? '尝试调整关键词或清空搜索条件'
                      : '当前已开启“隐藏超时节点”，可调整筛选或重新测速',
                    actionLabel: this.searchKeyword.trim().length > 0 ? '清空搜索' : '',
                    primaryColor: this.palette().primary,
                    onPrimaryColor: this.palette().onPrimary,
                    textPrimaryColor: this.palette().textPrimary,
                    textSecondaryColor: this.palette().textSecondary,
                    chipBgColor: this.palette().chipBg,
                    onAction: () => {
                      this.searchKeyword = '';
                    }
                  })
                }
                .width('100%')
                .height('100%')
                .padding({ bottom: 72 })
                .justifyContent(FlexAlign.Center)
              } else {
                Grid() {
                  LazyForEach(this.getGroupDataSource(group.name), (proxy: Proxy) => {
                    GridItem() {
                      ProxyNodeCard({
                        groupName: group.name,
                        proxy: proxy,
                        onSelect: () => {
                          this.handleSelectProxy(group, proxy);
                        },
                        onTestDelay: () => {
                          this.handleTestSingle(proxy);
                        }
                      })
                    }
                  }, (proxy: Proxy) => `${group.name}_${proxy.name}`)
                }
                .columnsTemplate(this.isWide ? '1fr 1fr 1fr' : '1fr 1fr')
                .columnsGap(10)
                .rowsGap(10)
                .cachedCount(12)
                .padding({ left: 16, right: 16, bottom: 86 })
                .width('100%')
                .height('100%')
                .scrollBar(BarState.Off)
              }
            }, (group: ProxyGroup) => group.name)
          }
          .index(this.activeGroupIndex)
          .loop(false)
          .indicator(false)
          .cachedCount(1)
          .duration(320)
          .curve(curves.springMotion(0.35, 0.88))
          .effectMode(EdgeEffect.Spring)
          .nestedScroll(SwiperNestedScrollMode.SELF_FIRST)
          .onChange((idx: number) => {
            this.selectGroupByIndex(idx, false);
          })
          .layoutWeight(1)
          .width('100%')
        } else {
          List({ space: 10 }) {
            ForEach(this.groups, (group: ProxyGroup) => {
              ListItem() {
                Column({ space: 10 }) {
                  Row({ space: 10 }) {
                    Column({ space: 2 }) {
                      Row({ space: 6 }) {
                        Text(group.name)
                          .fontSize(15)
                          .fontWeight(FontWeight.Medium)
                          .fontColor(this.palette().textPrimary)
                        Text(`${group.proxies.length}`)
                          .fontSize(11)
                          .fontColor(this.palette().textSecondary)
                          .backgroundColor(this.palette().chipBg)
                          .borderRadius(DesignTokens.RADIUS_PILL)
                          .padding({ left: 6, right: 6, top: 2, bottom: 2 })
                      }
                      GroupChainSubtitle({
                        groupName: group.name,
                        groupType: group.type,
                        fallbackNow: group.now
                      })
                    }
                    .alignItems(HorizontalAlign.Start)
                    .layoutWeight(1)

                    Row({ space: 4 }) {
                      SymbolGlyph($r('sys.symbol.bolt_fill'))
                        .fontSize(13)
                        .fontColor([this.palette().primary])
                      Text('测速')
                        .fontSize(13)
                        .fontWeight(FontWeight.Medium)
                        .fontColor(this.palette().primary)
                    }
                    .constraintSize({ minHeight: 32 })
                    .backgroundColor(this.palette().chipBg)
                    .borderRadius(DesignTokens.RADIUS_PILL)
                    .padding({ left: 11, right: 11, top: 5, bottom: 5 })
                    .onClick(() => {
                      this.handleTestGroup(group);
                    })

                    SymbolGlyph($r('sys.symbol.chevron_down'))
                      .fontSize(16)
                      .fontColor([this.palette().textSecondary])
                      .rotate({ angle: this.isExpanded(group.name) ? 180 : 0 })
                      .animation({ duration: 240, curve: Curve.FastOutSlowIn })
                  }
                  .width('100%')
                  .onClick(() => {
                    this.toggleExpand(group.name);
                  })

                  if (this.isExpanded(group.name)) {
                    if ((this.groupRowsMap[group.name]?.length ?? 0) === 0) {
                      Text('当前策略组下无匹配节点')
                        .fontSize(12)
                        .fontColor(this.palette().textSecondary)
                        .padding({ top: 6, bottom: 6 })
                    } else {
                      Column({ space: 8 }) {
                        ForEach(
                          this.groupRowsMap[group.name] ?? [],
                          (rowItems: Proxy[], rowIdx: number) => {
                            Row({ space: 8 }) {
                              ForEach(rowItems, (proxy: Proxy) => {
                                Column() {
                                  ProxyNodeCard({
                                    groupName: group.name,
                                    proxy: proxy,
                                    onSelect: () => {
                                      this.handleSelectProxy(group, proxy);
                                    },
                                    onTestDelay: () => {
                                      this.handleTestSingle(proxy);
                                    }
                                  })
                                }
                                .layoutWeight(1)
                              }, (proxy: Proxy) => `${group.name}_${proxy.name}`)

                              if (rowItems.length < (this.isWide ? 3 : 2)) {
                                Blank().layoutWeight((this.isWide ? 3 : 2) - rowItems.length)
                              }
                            }
                            .width('100%')
                          },
                          (rowItems: Proxy[], rowIdx: number) => `${group.name}_row_${rowIdx}_${rowItems.length}`
                        )
                      }
                      .width('100%')
                      .transition(
                        TransitionEffect.OPACITY
                          .combine(TransitionEffect.translate({ y: -12 }))
                          .animation({ duration: 240, curve: Curve.FastOutSlowIn })
                      )
                    }
                  }
                }
                .width('100%')
                .padding(14)
                .borderRadius(18)
                .backgroundColor(this.palette().cardBg)
                .border({ width: 1, color: this.palette().divider })
              }
            }, (group: ProxyGroup) => group.name)
          }
          .cachedCount(4)
          .layoutWeight(1)
          .width('100%')
          .padding({ left: 16, right: 16, bottom: 86 })
          .scrollBar(BarState.Off)
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette().pageBg)

      Row({ space: 10 }) {
        Button({ type: ButtonType.Capsule }) {
          Row({ space: 7 }) {
            if (this.refreshing) {
              LoadingProgress()
                .width(17)
                .height(17)
                .color(this.groups.length === 0 || this.viewMode === 'list' ? this.palette().onPrimary : this.palette().primary)
            } else {
              SymbolGlyph($r('sys.symbol.arrow_clockwise'))
                .fontSize(17)
                .fontColor([this.groups.length === 0 || this.viewMode === 'list' ? this.palette().onPrimary : this.palette().primary])
            }
            Text(this.refreshing ? '刷新中...' : '刷新')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.groups.length === 0 || this.viewMode === 'list' ? this.palette().onPrimary : this.palette().primary)
          }
          .justifyContent(FlexAlign.Center)
          .padding({ left: 16, right: 16 })
        }
        .layoutWeight(1)
        .constraintSize({ minHeight: 48 })
        .backgroundColor(this.groups.length === 0 || this.viewMode === 'list' ? this.palette().primary : this.palette().cardBg)
        .border({
          width: this.groups.length === 0 || this.viewMode === 'list' ? 0 : 1,
          color: this.palette().divider
        })
        .shadow({ radius: 12, color: '#22000000', offsetY: 4 })
        .scale({ x: this.refreshPressed ? 0.95 : 1, y: this.refreshPressed ? 0.95 : 1 })
        .animation({ duration: 140, curve: Curve.FastOutSlowIn })
        .onTouch((ev: TouchEvent) => {
          if (ev.type === TouchType.Down) {
            this.refreshPressed = true;
          } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
            this.refreshPressed = false;
          }
        })
        .onClick(() => {
          this.handleRefresh();
        })

        if (this.groups.length > 0 && this.viewMode === 'tab' && this.currentGroup() !== undefined) {
          Button({ type: ButtonType.Capsule }) {
            Row({ space: 7 }) {
              if (this.testingGroup) {
                LoadingProgress()
                  .width(17)
                  .height(17)
                  .color(this.palette().onPrimary)
              } else {
                SymbolGlyph($r('sys.symbol.bolt_fill'))
                  .fontSize(17)
                  .fontColor([this.palette().onPrimary])
              }
              Text(this.testingGroup ? '测速中...' : '测速')
                .fontSize(15)
                .fontWeight(FontWeight.Medium)
                .fontColor(this.palette().onPrimary)
            }
            .justifyContent(FlexAlign.Center)
            .padding({ left: 16, right: 16 })
          }
          .layoutWeight(1)
          .constraintSize({ minHeight: 48 })
          .backgroundColor(this.palette().primary)
          .shadow({ radius: 12, color: '#28000000', offsetY: 4 })
          .scale({ x: this.testBtnPressed ? 0.95 : 1, y: this.testBtnPressed ? 0.95 : 1 })
          .animation({ duration: 140, curve: Curve.FastOutSlowIn })
          .onTouch((ev: TouchEvent) => {
            if (ev.type === TouchType.Down) {
              this.testBtnPressed = true;
            } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
              this.testBtnPressed = false;
            }
          })
          .onClick(() => {
            const target = this.currentGroup();
            if (target) {
              this.handleTestGroup(target);
            }
          })
        }
      }
      .width('100%')
      .constraintSize({ maxWidth: this.isWide ? 560 : 640 })
      .padding({ left: 16, right: 16, bottom: 16 })
      .renderGroup(true)
    }
    .width('100%')
    .height('100%')
    .bindSheet($$this.showStyleSheet, this.StyleSheetBuilder(), {
      detents: [SheetSize.MEDIUM],
      dragBar: true,
      showClose: true,
      backgroundColor: this.palette().surfaceBg,
      title: { title: '代理视图与排序' },
      onDisappear: () => {
        this.showStyleSheet = false;
      }
    })
  }
}

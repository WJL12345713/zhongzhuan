export class DesignTokens {
  static readonly RADIUS_XS: number = 4;
  static readonly RADIUS_SM: number = 8;
  static readonly RADIUS_MD: number = 12;
  static readonly RADIUS_LG: number = 16;
  static readonly RADIUS_XL: number = 20;
  static readonly RADIUS_PILL: number = 999;
}

export class ListDataSource<T> implements IDataSource {
  private items: T[] = [];
  private listeners: DataChangeListener[] = [];

  totalCount(): number {
    return this.items.length;
  }

  getData(index: number): T {
    return this.items[index];
  }

  replaceAll(next: T[]): void {
    this.items = next;
    for (let i = 0; i < this.listeners.length; i++) {
      this.listeners[i].onDataReloaded();
    }
  }

  registerDataChangeListener(listener: DataChangeListener): void {
    if (this.listeners.indexOf(listener) < 0) {
      this.listeners.push(listener);
    }
  }

  unregisterDataChangeListener(listener: DataChangeListener): void {
    const idx = this.listeners.indexOf(listener);
    if (idx >= 0) {
      this.listeners.splice(idx, 1);
    }
  }
}

@Builder
function emptyTrailingBuilder(): void {}

@Component
export struct SubPageHeader {
  @Prop title: string = '';
  @Prop primaryColor: string = '#6750A4';
  @Prop textPrimaryColor: string = '#181B20';
  @Prop chipBgColor: string = '#EEF2F7';
  onBack: () => void = () => {};
  @BuilderParam trailing: () => void = emptyTrailingBuilder;

  @State backPressed: boolean = false;

  build() {
    Row({ space: 10 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph($r('sys.symbol.chevron_left'))
          .fontSize(20)
          .fontColor([this.textPrimaryColor])
      }
      .width(40)
      .height(40)
      .borderRadius(DesignTokens.RADIUS_PILL)
      .backgroundColor(this.chipBgColor)
      .scale({ x: this.backPressed ? 0.90 : 1, y: this.backPressed ? 0.90 : 1 })
      .animation({ duration: 140, curve: Curve.FastOutSlowIn })
      .onTouch((ev: TouchEvent) => {
        if (ev.type === TouchType.Down) {
          this.backPressed = true;
        } else if (ev.type === TouchType.Up || ev.type === TouchType.Cancel) {
          this.backPressed = false;
        }
      })
      .onClick(() => {
        this.onBack();
      })

      Text(this.title)
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.textPrimaryColor)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)

      this.trailing()
    }
    .width('100%')
    .constraintSize({ minHeight: 56 })
    .padding({ left: 16, right: 16, top: 8, bottom: 6 })
    .alignItems(VerticalAlign.Center)
  }
}

@Component
export struct EmptyStateCard {
  @Prop symbol: Resource = $r('sys.symbol.doc_plaintext');
  @Prop title: string = '';
  @Prop subtitle: string = '';
  @Prop actionLabel: string = '';
  @Prop primaryColor: string = '#6750A4';
  @Prop onPrimaryColor: string = '#FFFFFF';
  @Prop textPrimaryColor: string = '#181B20';
  @Prop textSecondaryColor: string = '#64748B';
  @Prop chipBgColor: string = '#EEF2F7';
  onAction: () => void = () => {};

  build() {
    Column({ space: 12 }) {
      Stack({ alignContent: Alignment.Center }) {
        SymbolGlyph(this.symbol)
          .fontSize(28)
          .fontColor([this.primaryColor])
      }
      .width(64)
      .height(64)
      .borderRadius(DesignTokens.RADIUS_XL)
      .backgroundColor(this.chipBgColor)

      Text(this.title)
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.textPrimaryColor)
        .textAlign(TextAlign.Center)

      if (this.subtitle.length > 0) {
        Text(this.subtitle)
          .fontSize(13)
          .fontColor(this.textSecondaryColor)
          .textAlign(TextAlign.Center)
          .padding({ left: 24, right: 24 })
      }

      if (this.actionLabel.length > 0) {
        Button(this.actionLabel)
          .constraintSize({ minHeight: 40 })
          .fontSize(13)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.onPrimaryColor)
          .backgroundColor(this.primaryColor)
          .borderRadius(DesignTokens.RADIUS_PILL)
          .padding({ left: 20, right: 20, top: 8, bottom: 8 })
          .margin({ top: 4 })
          .onClick(() => {
            this.onAction();
          })
      }
    }
    .width('100%')
    .padding(24)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }
}

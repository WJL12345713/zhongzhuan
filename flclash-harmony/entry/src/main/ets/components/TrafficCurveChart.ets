import { FlClashController, TrafficPoint } from '../service/FlClashController';
import { formatSpeed } from '../utils/FormatUtils';

const WINDOW_CAPACITY: number = 30;
const MIN_SCALE_BPS: number = 8 * 1024;
const NICE_STEPS_BPS: number[] = [
  8 * 1024,
  16 * 1024,
  32 * 1024,
  64 * 1024,
  128 * 1024,
  256 * 1024,
  512 * 1024,
  1024 * 1024,
  2 * 1024 * 1024,
  5 * 1024 * 1024,
  10 * 1024 * 1024,
  20 * 1024 * 1024,
  50 * 1024 * 1024,
  100 * 1024 * 1024,
  200 * 1024 * 1024,
  500 * 1024 * 1024,
  1024 * 1024 * 1024
];

interface ChartPoint {
  x: number;
  y: number;
}

interface CurvePaths {
  linePath: Path2D;
  areaPath: Path2D;
  lastPoint: ChartPoint;
}

function hexWithAlpha(hex: string, alpha: number): string {
  const clean = hex.startsWith('#') ? hex.slice(1) : hex;
  let r = 103;
  let g = 80;
  let b = 164;
  if (clean.length === 6) {
    r = parseInt(clean.slice(0, 2), 16);
    g = parseInt(clean.slice(2, 4), 16);
    b = parseInt(clean.slice(4, 6), 16);
  } else if (clean.length === 8) {
    r = parseInt(clean.slice(2, 4), 16);
    g = parseInt(clean.slice(4, 6), 16);
    b = parseInt(clean.slice(6, 8), 16);
  }
  const safeAlpha = Math.max(0, Math.min(1, alpha));
  return `rgba(${r}, ${g}, ${b}, ${safeAlpha.toFixed(3)})`;
}

function resolveNiceScaleMax(rawPeak: number): number {
  const target = rawPeak * 1.15;
  if (target <= MIN_SCALE_BPS) {
    return MIN_SCALE_BPS;
  }
  for (let i = 0; i < NICE_STEPS_BPS.length; i++) {
    if (NICE_STEPS_BPS[i] >= target) {
      return NICE_STEPS_BPS[i];
    }
  }
  const mb = 1024 * 1024;
  return Math.ceil(target / (100 * mb)) * (100 * mb);
}

function clampValue(v: number, minV: number, maxV: number): number {
  if (v < minV) {
    return minV;
  }
  if (v > maxV) {
    return maxV;
  }
  return v;
}

/**
 * 使用单调夹紧三次贝塞尔（Fritsch-Carlson 思想）生成平滑路径，
 * 确保曲线在波峰/波谷与零基线处无过冲失真。
 */
function buildSmoothCurvePaths(
  points: ChartPoint[],
  baseY: number,
  topY: number
): CurvePaths {
  const linePath = new Path2D();
  const areaPath = new Path2D();
  const count = points.length;
  if (count === 0) {
    return { linePath, areaPath, lastPoint: { x: 0, y: baseY } };
  }

  linePath.moveTo(points[0].x, points[0].y);
  areaPath.moveTo(points[0].x, baseY);
  areaPath.lineTo(points[0].x, points[0].y);

  if (count === 1) {
    areaPath.lineTo(points[0].x, baseY);
    areaPath.closePath();
    return { linePath, areaPath, lastPoint: points[0] };
  }

  // 计算各段斜率 d[i]
  const slopes: number[] = [];
  for (let i = 0; i < count - 1; i++) {
    const dx = points[i + 1].x - points[i].x;
    slopes.push(dx > 0.0001 ? (points[i + 1].y - points[i].y) / dx : 0);
  }

  // 计算各节点夹紧切线斜率 m[i]
  const tangents: number[] = [];
  tangents.push(slopes[0]);
  for (let i = 1; i < count - 1; i++) {
    const prevS = slopes[i - 1];
    const nextS = slopes[i];
    if (prevS === 0 || nextS === 0 || (prevS > 0 && nextS < 0) || (prevS < 0 && nextS > 0)) {
      tangents.push(0);
    } else {
      const avg = (prevS + nextS) * 0.5;
      const limit = 2.5 * Math.min(Math.abs(prevS), Math.abs(nextS));
      if (Math.abs(avg) > limit) {
        tangents.push(avg > 0 ? limit : -limit);
      } else {
        tangents.push(avg);
      }
    }
  }
  tangents.push(slopes[slopes.length - 1]);

  for (let i = 0; i < count - 1; i++) {
    const p0 = points[i];
    const p1 = points[i + 1];
    const dx = p1.x - p0.x;
    const third = dx / 3;
    const cp1x = p0.x + third;
    const cp1y = clampValue(p0.y + tangents[i] * third, topY, baseY);
    const cp2x = p1.x - third;
    const cp2y = clampValue(p1.y - tangents[i + 1] * third, topY, baseY);
    linePath.bezierCurveTo(cp1x, cp1y, cp2x, cp2y, p1.x, p1.y);
    areaPath.bezierCurveTo(cp1x, cp1y, cp2x, cp2y, p1.x, p1.y);
  }

  const last = points[count - 1];
  areaPath.lineTo(last.x, baseY);
  areaPath.closePath();
  return { linePath, areaPath, lastPoint: last };
}

@Component
export struct TrafficCurveChart {
  @Prop @Watch('onStyleChanged') primaryColor: string = '#6750A4';
  @Prop @Watch('onStyleChanged') uploadColor: string = '#10B981';
  @Prop @Watch('onStyleChanged') gridColor: string = '#E2E8F0';
  @Prop @Watch('onStyleChanged') labelColor: string = '#64748B';
  @Prop @Watch('onDataChanged') vpnRunning: boolean = false;
  @StorageProp('trafficRevision') @Watch('onDataChanged') trafficRevision: number = 0;

  // 按华为 ArkUI Canvas 最佳实践：成员内仅初始化一次，开启抗锯齿
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);
  private controller: FlClashController = FlClashController.get();

  private canvasWidth: number = 0;
  private canvasHeight: number = 0;
  private canvasReady: boolean = false;
  private isVisible: boolean = true;
  private dirty: boolean = true;

  // 缓存 Path2D 与渐变对象，避免每帧重复实例化
  private cachedDownPaths: CurvePaths | undefined = undefined;
  private cachedUpPaths: CurvePaths | undefined = undefined;
  private cachedDownGrad: CanvasGradient | undefined = undefined;
  private cachedUpGrad: CanvasGradient | undefined = undefined;
  private cachedScaleMax: number = MIN_SCALE_BPS;
  private cachedHasTraffic: boolean = false;
  private cachedGradKey: string = '';

  onDataChanged(): void {
    this.dirty = true;
    if (this.canvasReady && this.isVisible) {
      this.rebuildGeometry();
      this.drawFrame();
    }
  }

  onStyleChanged(): void {
    this.cachedGradKey = '';
    this.dirty = true;
    if (this.canvasReady && this.isVisible) {
      this.rebuildGeometry();
      this.drawFrame();
    }
  }

  private ensureGradients(topY: number, baseY: number): void {
    const key = `${this.primaryColor}_${this.uploadColor}_${topY}_${baseY}`;
    if (this.cachedGradKey === key && this.cachedDownGrad && this.cachedUpGrad) {
      return;
    }
    const downGrad = this.ctx.createLinearGradient(0, topY, 0, baseY);
    downGrad.addColorStop(0.0, hexWithAlpha(this.primaryColor, 0.28));
    downGrad.addColorStop(0.75, hexWithAlpha(this.primaryColor, 0.06));
    downGrad.addColorStop(1.0, hexWithAlpha(this.primaryColor, 0.0));
    this.cachedDownGrad = downGrad;

    const upGrad = this.ctx.createLinearGradient(0, topY, 0, baseY);
    upGrad.addColorStop(0.0, hexWithAlpha(this.uploadColor, 0.20));
    upGrad.addColorStop(0.75, hexWithAlpha(this.uploadColor, 0.04));
    upGrad.addColorStop(1.0, hexWithAlpha(this.uploadColor, 0.0));
    this.cachedUpGrad = upGrad;

    this.cachedGradKey = key;
  }

  private rebuildGeometry(): void {
    if (this.canvasWidth <= 0 || this.canvasHeight <= 0) {
      return;
    }
    const padLeft = 4;
    const padRight = 6;
    const padTop = 14;
    const padBottom = 6;
    const drawW = Math.max(20, this.canvasWidth - padLeft - padRight);
    const baseY = this.canvasHeight - padBottom;
    const drawH = Math.max(20, baseY - padTop);

    const history: TrafficPoint[] = this.controller.getTrafficHistory();
    const recent = history.slice(-WINDOW_CAPACITY);

    // 固定 30 槽位右对齐，初始接入时从右向左推进
    const downs: number[] = [];
    const ups: number[] = [];
    const padCount = WINDOW_CAPACITY - recent.length;
    for (let i = 0; i < padCount; i++) {
      downs.push(0);
      ups.push(0);
    }
    let rawPeak = 0;
    for (let i = 0; i < recent.length; i++) {
      const d = recent[i].down > 0 ? recent[i].down : 0;
      const u = recent[i].up > 0 ? recent[i].up : 0;
      downs.push(d);
      ups.push(u);
      if (d > rawPeak) {
        rawPeak = d;
      }
      if (u > rawPeak) {
        rawPeak = u;
      }
    }

    this.cachedHasTraffic = rawPeak > 0;
    const scaleMax = resolveNiceScaleMax(rawPeak);
    this.cachedScaleMax = scaleMax;

    const downPts: ChartPoint[] = [];
    const upPts: ChartPoint[] = [];
    const stepX = drawW / (WINDOW_CAPACITY - 1);
    for (let i = 0; i < WINDOW_CAPACITY; i++) {
      const x = padLeft + i * stepX;
      const downY = baseY - (clampValue(downs[i], 0, scaleMax) / scaleMax) * drawH;
      const upY = baseY - (clampValue(ups[i], 0, scaleMax) / scaleMax) * drawH;
      downPts.push({ x, y: downY });
      upPts.push({ x, y: upY });
    }

    this.cachedDownPaths = buildSmoothCurvePaths(downPts, baseY, padTop);
    this.cachedUpPaths = buildSmoothCurvePaths(upPts, baseY, padTop);
    this.ensureGradients(padTop, baseY);
    this.dirty = false;
  }

  private drawFrame(): void {
    if (!this.canvasReady || this.canvasWidth <= 0 || this.canvasHeight <= 0) {
      return;
    }
    if (this.dirty || !this.cachedDownPaths || !this.cachedUpPaths) {
      this.rebuildGeometry();
    }

    const ctx = this.ctx;
    const w = this.canvasWidth;
    const h = this.canvasHeight;
    const padLeft = 4;
    const padRight = 6;
    const padTop = 14;
    const padBottom = 6;
    const baseY = h - padBottom;
    const midY = padTop + (baseY - padTop) * 0.5;
    const rightX = w - padRight;

    ctx.clearRect(0, 0, w, h);

    // 1. 绘制参考网格与刻度标尺
    ctx.save();
    ctx.strokeStyle = hexWithAlpha(this.gridColor, 0.75);
    ctx.lineWidth = 1;
    ctx.setLineDash([3, 3]);

    ctx.beginPath();
    ctx.moveTo(padLeft, padTop);
    ctx.lineTo(rightX, padTop);
    ctx.moveTo(padLeft, midY);
    ctx.lineTo(rightX, midY);
    ctx.stroke();

    ctx.setLineDash([]);
    ctx.strokeStyle = hexWithAlpha(this.gridColor, 0.9);
    ctx.beginPath();
    ctx.moveTo(padLeft, baseY);
    ctx.lineTo(rightX, baseY);
    ctx.stroke();

    // 标尺刻度文字（右上角显示上限与半刻度）
    ctx.font = '10vp sans-serif';
    ctx.fillStyle = hexWithAlpha(this.labelColor, 0.85);
    ctx.textAlign = 'right';
    ctx.textBaseline = 'bottom';
    ctx.fillText(formatSpeed(this.cachedScaleMax), rightX, padTop - 2);
    ctx.textBaseline = 'bottom';
    ctx.fillText(formatSpeed(this.cachedScaleMax * 0.5), rightX, midY - 2);
    ctx.restore();

    // 2. 上传面积填充与曲线（先画上传，后画下载，使下载曲线主色视觉置顶）
    if (this.cachedUpPaths) {
      ctx.save();
      if (this.cachedHasTraffic && this.cachedUpGrad) {
        ctx.fillStyle = this.cachedUpGrad;
        ctx.fill(this.cachedUpPaths.areaPath);
      }
      ctx.strokeStyle = this.uploadColor;
      ctx.lineWidth = 1.8;
      ctx.lineCap = 'round';
      ctx.lineJoin = 'round';
      ctx.globalAlpha = this.cachedHasTraffic ? 0.9 : 0.45;
      ctx.stroke(this.cachedUpPaths.linePath);
      ctx.restore();
    }

    // 3. 下载面积填充与曲线
    if (this.cachedDownPaths) {
      ctx.save();
      if (this.cachedHasTraffic && this.cachedDownGrad) {
        ctx.fillStyle = this.cachedDownGrad;
        ctx.fill(this.cachedDownPaths.areaPath);
      }
      ctx.strokeStyle = this.primaryColor;
      ctx.lineWidth = 2.4;
      ctx.lineCap = 'round';
      ctx.lineJoin = 'round';
      ctx.globalAlpha = this.cachedHasTraffic ? 1.0 : 0.55;
      ctx.stroke(this.cachedDownPaths.linePath);
      ctx.restore();
    }

    // 4. 运行中且有实时流速时，在右端最新位置绘制呼吸锚点
    if (this.vpnRunning) {
      if (this.cachedUpPaths) {
        this.drawEndMarker(ctx, this.cachedUpPaths.lastPoint, this.uploadColor, 2.5);
      }
      if (this.cachedDownPaths) {
        this.drawEndMarker(ctx, this.cachedDownPaths.lastPoint, this.primaryColor, 3.2);
      }
    }
  }

  private drawEndMarker(
    ctx: CanvasRenderingContext2D,
    pt: ChartPoint,
    color: string,
    radius: number
  ): void {
    ctx.save();
    ctx.fillStyle = hexWithAlpha(color, 0.22);
    ctx.beginPath();
    ctx.arc(pt.x, pt.y, radius + 3.5, 0, Math.PI * 2);
    ctx.fill();

    ctx.fillStyle = color;
    ctx.beginPath();
    ctx.arc(pt.x, pt.y, radius, 0, Math.PI * 2);
    ctx.fill();
    ctx.restore();
  }

  build() {
    Canvas(this.ctx)
      .width('100%')
      .height('100%')
      .onReady(() => {
        this.canvasReady = true;
        if (this.ctx.width > 0 && this.ctx.height > 0) {
          this.canvasWidth = this.ctx.width;
          this.canvasHeight = this.ctx.height;
        }
        this.rebuildGeometry();
        this.drawFrame();
      })
      .onAreaChange((_oldVal: Area, newVal: Area) => {
        const nextW = typeof newVal.width === 'number' ? newVal.width : this.ctx.width;
        const nextH = typeof newVal.height === 'number' ? newVal.height : this.ctx.height;
        if (nextW > 0 && nextH > 0 && (nextW !== this.canvasWidth || nextH !== this.canvasHeight)) {
          this.canvasWidth = nextW;
          this.canvasHeight = nextH;
          this.cachedGradKey = '';
          this.dirty = true;
          if (this.canvasReady && this.isVisible) {
            this.rebuildGeometry();
            this.drawFrame();
          }
        }
      })
      .onVisibleAreaChange([0.0, 0.1], (visible: boolean, ratio: number) => {
        const nextVisible = visible && ratio > 0;
        if (nextVisible !== this.isVisible) {
          this.isVisible = nextVisible;
          if (this.isVisible && this.dirty && this.canvasReady) {
            this.rebuildGeometry();
            this.drawFrame();
          }
        }
      })
  }
}

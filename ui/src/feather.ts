// 羽化：用渐变遮罩模拟「整块高斯模糊」，代替 `filter: blur()`。
//
// nsh 0.8.1 的 macOS 后端只把 `filter: blur()` 烤进图片像素，普通 View 上的 blur 会被忽略
//（凝实芯因此在 Mac 上成了硬边黑块）；`mask-image` 每个 View 只认第一张渐变。
// 矩形的高斯模糊可以拆成「横向剖面 × 纵向剖面」，所以两层嵌套的 View 各带一张线性渐变遮罩就能还原：
// 外层横向、内层纵向。SwiftUI 的 `.blur(radius:)` 按标准差算，这里同样取 σ = radius。

/** 羽化向外延伸到 3σ（再往外不到 0.2%）。 */
export const FEATHER_REACH = 3;

/** 剖面上取样的位置（以 σ 为单位，相对边缘）；中间线性插值。 */
const SAMPLES = [-3, -2.25, -1.75, -1.25, -0.75, -0.25, 0.25, 0.75, 1.25, 1.75, 2.25, 3];

/** 标准正态分布的累积函数（Abramowitz–Stegun 7.1.26，误差 < 1.5e-7）。 */
export function normalCDF(z: number): number {
  const x = Math.abs(z) / Math.SQRT2;
  const t = 1 / (1 + 0.3275911 * x);
  const poly = t * (0.254829592 + t * (-0.284496736 + t * (1.421413741 + t * (-1.453152027 + t * 1.061405429))));
  const erf = 1 - poly * Math.exp(-x * x);
  return z >= 0 ? (1 + erf) / 2 : (1 - erf) / 2;
}

/**
 * 长 `length` 的实心段被 σ = `sigma` 模糊后的不透明度剖面，作为渐变色标（像素位置）。
 * 剖面盒子比实心段两端各多 `FEATHER_REACH * sigma`：位置 0 是盒子起点，实心段从 `reach` 开始。
 */
export function featherStops(length: number, sigma: number): { offset: number; alpha: number }[] {
  const solid = Math.max(0, length);
  if (sigma <= 0) return [{ offset: 0, alpha: 1 }, { offset: solid, alpha: 1 }];
  const reach = FEATHER_REACH * sigma;
  const alphaAt = (x: number) => normalCDF((x - reach) / sigma) - normalCDF((x - reach - solid) / sigma);
  const positions = [
    ...SAMPLES.map((k) => reach + k * sigma),
    ...SAMPLES.map((k) => reach + solid + k * sigma),
  ].sort((a, b) => a - b);
  const stops: { offset: number; alpha: number }[] = [];
  for (const x of positions) {
    if (stops.length > 0 && x - stops[stops.length - 1].offset < 0.5) continue;
    stops.push({ offset: x, alpha: alphaAt(x) });
  }
  return stops;
}

/** 剖面写成 `mask-image` 的线性渐变（`to right` 或 `to bottom`）。 */
export function featherMask(direction: "to right" | "to bottom", length: number, sigma: number): string {
  const stops = featherStops(length, sigma)
    .map((s) => `rgba(0, 0, 0, ${Math.min(1, Math.max(0, s.alpha)).toFixed(4)}) ${s.offset.toFixed(2)}px`)
    .join(", ");
  return `linear-gradient(${direction}, ${stops})`;
}

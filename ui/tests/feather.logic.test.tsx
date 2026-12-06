// 羽化剖面（feather.ts）：两端趋于 0、边缘处为 0.5、中间实心为 1，单调，色标落在盒子里。

import { expect, test } from "nsh/test";
import { FEATHER_REACH, featherMask, featherStops, normalCDF } from "../src/feather";

const near = (a: number, b: number, eps = 1e-3) => Math.abs(a - b) < eps;

test("normalCDF matches known values", () => {
  expect(near(normalCDF(0), 0.5, 1e-6)).toBe(true);
  expect(near(normalCDF(1), 0.841345)).toBe(true);
  expect(near(normalCDF(-1), 0.158655)).toBe(true);
  expect(near(normalCDF(3), 0.99865)).toBe(true);
});

test("a long segment: 0 at the box ends, 0.5 at its edges, solid inside, symmetric", () => {
  const sigma = 14;
  const length = 600;
  const reach = FEATHER_REACH * sigma;
  const stops = featherStops(length, sigma);
  expect(stops[0].offset).toBe(0);
  expect(near(stops[stops.length - 1].offset, length + reach * 2, 1e-6)).toBe(true);
  expect(stops[0].alpha < 0.002).toBe(true);
  expect(stops[stops.length - 1].alpha < 0.002).toBe(true);
  const max = Math.max(...stops.map((s) => s.alpha));
  expect(near(max, 1, 2e-3)).toBe(true); // 3σ 处 Φ(3) ≈ 0.99865
  for (let i = 0; i < stops.length; i++) {
    expect(near(stops[i].alpha, stops[stops.length - 1 - i].alpha, 1e-6)).toBe(true);
    if (i > 0) expect(stops[i].offset > stops[i - 1].offset).toBe(true);
  }
  // 边缘（实心段起点）的不透明度是 0.5：取样点 ±0.25σ 在它两侧对称。
  const around = stops.filter((s) => Math.abs(s.offset - reach) <= sigma * 0.25 + 1e-6);
  expect(around.length).toBe(2);
  expect(near((around[0].alpha + around[1].alpha) / 2, 0.5, 1e-3)).toBe(true);
});

test("a short segment never reaches full opacity and its stops stay increasing", () => {
  const stops = featherStops(10, 14);
  expect(Math.max(...stops.map((s) => s.alpha)) < 0.5).toBe(true);
  for (let i = 1; i < stops.length; i++) expect(stops[i].offset > stops[i - 1].offset).toBe(true);
});

test("the mask is a pixel-stop linear gradient without calc()", () => {
  const mask = featherMask("to bottom", 300, 14);
  expect(mask.startsWith("linear-gradient(to bottom, rgba(0, 0, 0, ")).toBe(true);
  expect(mask.includes("calc(")).toBe(false);
  expect(mask.endsWith("px)")).toBe(true);
});

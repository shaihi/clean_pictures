import React from "react";
import { AbsoluteFill, interpolate, useCurrentFrame } from "remotion";
import { Burst, COLOR, FONT, Slam, clamp, ease } from "./parts.jsx";
import { timeline, within } from "./time.js";

// From the README: what the app deleted in the first two large years it cleaned.
const YEARS = [{ deleted: 943, of: 2342 }, { deleted: 2785, of: 5424 }];
const TOTAL = YEARS.reduce((sum, year) => sum + year.deleted, 0);
const text = (number) => Math.round(number).toLocaleString("en-US");

export function Figures() {
  const frame = useCurrentFrame();
  const [total] = within("figures", timeline.total);
  if (frame >= total) {
    return (
      <AbsoluteFill>
        <Burst at={total} color={COLOR.yellow} count={44} reach={1100} />
        <Slam at={total} size={520} y={-70} tilt={-4} color={COLOR.yellow}>{text(TOTAL)}</Slam>
        <Slam at={total + 12} size={145} y={265} tilt={-4}>photos and videos gone</Slam>
      </AbsoluteFill>
    );
  }
  return (
    <AbsoluteFill style={{ fontFamily: FONT, color: "#fff", justifyContent: "center", padding: "0 200px", gap: 70 }}>
      <div style={{ fontWeight: 900, fontSize: 120, textTransform: "uppercase", opacity: ease(frame, 6) }}>Two real years of photos</div>
      {YEARS.map(({ deleted, of }, index) => {
        const share = interpolate(frame, [2 + index * 8, 32 + index * 8], [0, 1], clamp);
        return (
          <div key={of}>
            <div style={{ display: "flex", justifyContent: "space-between", alignItems: "baseline", fontWeight: 800, fontSize: 104, fontVariantNumeric: "tabular-nums" }}>
              <span style={{ color: COLOR.red }}>{text(deleted * share)} deleted</span>
              <span style={{ fontSize: 66, opacity: 0.75 }}>of {text(of)}</span>
            </div>
            <div style={{ height: 44, borderRadius: 22, background: "#ffffff26", overflow: "hidden" }}>
              <div style={{ width: `${(deleted / of) * share * 100}%`, height: "100%", borderRadius: 22, background: `linear-gradient(90deg, ${COLOR.pink}, ${COLOR.red})` }} />
            </div>
          </div>
        );
      })}
    </AbsoluteFill>
  );
}

import React from "react";
import { AbsoluteFill, useCurrentFrame } from "remotion";
import { Burst, COLOR, Print, Slam, Stamp, ease, pop } from "./parts.jsx";
import { timeline, within } from "./time.js";

const REASONS = [["dog-cropped", "cut off"], ["dog"], ["dog-dark", "too dark"], ["dog-moved", "camera moved"]];

/** Four shots of the same dog: three fall, the best one stays. */
export function Best() {
  const frame = useCurrentFrame();
  const [keep] = within("best", timeline.keep);
  const after = frame - keep;
  const grown = ease(after, 14);
  return (
    <AbsoluteFill>
      {REASONS.map(([name, reason], index) => {
        const arrive = pop(frame - index * 4, 11);
        const x = (index - 1.5) * 455;
        const best = !reason;
        const fall = best ? 0 : Math.max(0, after - index) ** 2 * 3.4;
        return (
          <Print key={name} name={name} width={430} height={330} x={best ? x * (1 - grown) : x} y={-110 + (1 - arrive) * -900 + fall} style={{ zIndex: best ? 2 : 1 }}
            turn={(index - 1.5) * 3 * (best ? 1 - grown : 1) + (best ? 0 : Math.max(0, after) * (index % 2 ? 2 : -2))} scale={best ? 1 + grown * 1.05 : 1} frameColor={best && after >= 0 ? COLOR.green : "#fdfdfb"}>
            {reason && frame >= 24 + index * 4 && after < 30 && <Reason>{reason}</Reason>}
          </Print>
        );
      })}
      <div style={{ position: "absolute", inset: 0, zIndex: 3 }}>
        <Burst at={keep} color={COLOR.green} reach={900} />
        <Stamp at={keep} color={COLOR.green} size={150} x={360} y={-370} tilt={9}>KEEP</Stamp>
        <Slam at={0} until={keep} size={170} y={350} tilt={-2}>Same dog. Four times.</Slam>
        <Slam at={keep} size={195} y={405} tilt={-2}>The best one stays</Slam>
      </div>
    </AbsoluteFill>
  );
}

function Reason({ children }) {
  return <div style={{ position: "absolute", left: "50%", bottom: -34, transform: "translateX(-50%)", background: COLOR.red, color: "#fff", borderRadius: 40, padding: "6px 28px", font: "700 40px 'Avenir Next Condensed'", whiteSpace: "nowrap" }}>{children}</div>;
}

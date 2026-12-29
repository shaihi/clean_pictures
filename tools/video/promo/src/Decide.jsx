import React from "react";
import { AbsoluteFill, Img, interpolate, staticFile, useCurrentFrame } from "remotion";
import { COLOR, Slam, clamp, ease } from "./parts.jsx";
import { decay, timeline, within } from "./time.js";

/** The app's real review page. Each key press on the beat brings the next group. */
export function Decide() {
  const frame = useCurrentFrame();
  const presses = within("decide", timeline.keys);
  const pressed = presses.filter((at) => at <= frame).length;
  const since = pressed ? frame - presses[pressed - 1] : 99;
  const down = since < 5;
  const file = pressed ? `page-${pressed}-${down ? "down" : "up"}` : "page-0";
  const arrive = ease(frame, 14);
  return (
    <AbsoluteFill style={{ perspective: 2200 }}>
      <div style={{
        position: "absolute", left: "50%", top: 24, width: 1330, marginLeft: -665, borderRadius: 22, overflow: "hidden", border: "2px solid #ffffff30", boxShadow: "0 50px 140px #000, 0 0 90px #ff2d6f55",
        transform: `translateY(${(1 - arrive) * 1100}px) rotateX(${interpolate(frame, [0, 144], [15, 5], clamp)}deg) rotateY(${interpolate(frame, [0, 144], [-9, 7], clamp)}deg) scale(${1 + 0.02 * decay(since, 6)})`,
      }}>
        <Img src={staticFile(`ui/${file}.png`)} style={{ width: "100%", display: "block" }} />
      </div>
      <AbsoluteFill style={{ background: "linear-gradient(transparent 68%, #000e 92%)" }} />
      <Slam at={0} until={48} size={250} y={400} tilt={-2}>You decide</Slam>
      <Slam at={48} until={96} size={170} y={410} tilt={2} color={COLOR.yellow}>One key. Next group.</Slam>
      <Slam at={96} size={118} y={425} tilt={-1}>Nothing goes without your OK</Slam>
    </AbsoluteFill>
  );
}

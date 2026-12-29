import React from "react";
import { AbsoluteFill, interpolate, random, useCurrentFrame } from "remotion";
import { Print, Slam, clamp } from "./parts.jsx";
import { decay, frameOf, timeline } from "./time.js";

const PHOTOS = [
  "dog", "sunset-1", "sunset-2", "dog-dark", "dog-moved", "dog-cropped", "sunset-3", "pizza-1", "pizza-2", "latte", "coffee-1", "coffee-2", "blurry-2",
  "kitten-1", "bridge-1", "bridge-3", "receipt", "fireworks-1", "fireworks-2", "blurry-1", "horse-2", "palms-2", "palms-3", "cake-1", "rainbow-1", "floor",
];
const SHOTS = timeline.shutters.map(frameOf);
const STOP = frameOf(timeline.enough);

/** Photos land on the table with every click of the shutter, faster and faster. */
export function Pile() {
  const frame = useCurrentFrame();
  if (frame >= STOP) {
    return <AbsoluteFill style={{ background: "#08080d" }}><Slam at={STOP} size={430} tilt={-5} color="#fff">Enough.</Slam></AbsoluteFill>;
  }
  const taken = SHOTS.filter((at) => at <= frame).length;
  const last = SHOTS[taken - 1];
  const closing = taken <= 14 ? decay(frame - last, 5) : 0;
  const counted = Math.round(interpolate(frame, [frameOf(48), STOP - 4], [27, 10000], clamp));
  return (
    <AbsoluteFill>
      <AbsoluteFill style={{ transform: `scale(${interpolate(frame, [0, STOP], [1.16, 0.86])}) rotate(${interpolate(frame, [0, STOP], [2, -3])}deg)` }}>
        {SHOTS.map((at, index) => {
          if (frame < at) return null;
          const landing = decay(frame - at, 5);
          const spread = Math.min(1, 0.22 + index / 16);
          const side = (name) => random(`pile-${name}${index}`) - 0.5;
          return <Print key={at} name={PHOTOS[index]} width={760} height={540} x={side("x") * 1300 * spread} y={side("y") * 620 * spread} turn={side("turn") * 34 * (0.5 + spread / 2) + landing * 12} scale={1 + landing * 0.7} />;
        })}
      </AbsoluteFill>
      <AbsoluteFill style={{ background: "linear-gradient(transparent 45%, #000d)" }} />
      <Shutters closed={closing} />
      <Slam at={0} until={48} size={150} y={360} tilt={-2}>You took the photo.</Slam>
      <Slam at={48} until={96} size={150} y={360} tilt={2}>Then you took it again.</Slam>
      <Slam at={96} until={120} size={170} y={360} tilt={-2}>And again.</Slam>
      <Slam at={120} until={144} size={210} y={350} tilt={2}>And again.</Slam>
      <Slam at={144} until={STOP} size={250} y={330} tilt={-3} color="#ffd60a"><span style={{ fontVariantNumeric: "tabular-nums" }}>{counted.toLocaleString("en-US")}</span> photos</Slam>
    </AbsoluteFill>
  );
}

/** Black blades that close from both sides for an instant. */
function Shutters({ closed }) {
  const height = `${closed * 26}%`;
  return (
    <AbsoluteFill>
      <div style={{ position: "absolute", top: 0, left: 0, right: 0, height, background: "#000" }} />
      <div style={{ position: "absolute", bottom: 0, left: 0, right: 0, height, background: "#000" }} />
    </AbsoluteFill>
  );
}

import React from "react";
import { AbsoluteFill, Img, interpolate, staticFile, useCurrentFrame } from "remotion";
import { Burst, COLOR, FONT, Slam, clamp, ease } from "./parts.jsx";
import { FPS } from "./time.js";

const START = 10; // the window is in place
const LANDED = START + 0.75 * FPS;
const LAST = 101; // of the pictures that app-shots takes of the flight, 30 a second

/** The app's real window: the finished year flies to the colorful stack, with confetti. */
export function Board() {
  const frame = useCurrentFrame();
  const picture = Math.min(LAST, Math.max(0, frame - START));
  return (
    <AbsoluteFill style={{ perspective: 2200 }}>
      <div style={{
        position: "absolute", left: "50%", top: 40, width: 1560, marginLeft: -780, borderRadius: 22, overflow: "hidden", border: "2px solid #ffffff30", boxShadow: "0 50px 140px #000, 0 0 110px #30d15866",
        transform: `translateY(${(1 - ease(frame, 10)) * 1100}px) rotateX(${interpolate(frame, [0, 96], [12, 3], clamp)}deg) rotateY(${interpolate(frame, [0, 96], [8, -6], clamp)}deg)`,
      }}>
        <Bar />
        <Img src={staticFile(`ui/flight-${String(picture).padStart(3, "0")}.png`)} style={{ width: "100%", display: "block" }} />
      </div>
      <AbsoluteFill style={{ background: "linear-gradient(transparent 62%, #000d 88%)" }} />
      <Burst at={LANDED} color={COLOR.green} count={36} reach={1100} />
      <Slam at={LANDED} until={62} size={250} y={340} tilt={-3} color={COLOR.yellow}>Year done!</Slam>
      <Slam at={62} size={200} y={350} tilt={2}>On to the next</Slam>
    </AbsoluteFill>
  );
}

function Bar() {
  return (
    <div style={{ height: 58, display: "flex", alignItems: "center", gap: 13, padding: "0 24px", background: "#2a2a2b", color: "#dcdce0", font: `700 28px ${FONT}` }}>
      {["#ff5f57", "#febc2e", "#28c840"].map((color) => <i key={color} style={{ width: 19, height: 19, borderRadius: "50%", background: color }} />)}
      <span style={{ marginLeft: 14 }}>Clean Pictures</span>
    </div>
  );
}

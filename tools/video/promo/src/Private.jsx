import React from "react";
import { AbsoluteFill, Img, interpolate, useCurrentFrame } from "remotion";
import { COLOR, Slam, clamp, photo, pop } from "./parts.jsx";
import { decay, timeline, within } from "./time.js";

const GRID = ["lake", "rose", "sphynx-1", "strawberries", "shore", "lovebirds", "sphynx-3", "castle", "rabbit", "mountains"];
const HIDDEN = new Set(["sphynx-1", "sphynx-3"]);

/** A light runs over the photos; the hairless cats are "naked", so they stay on the Mac. */
export function Private() {
  const frame = useCurrentFrame();
  const [lock] = within("private", timeline.lock);
  const line = interpolate(frame, [4, lock], [-5, 105], clamp);
  return (
    <AbsoluteFill>
      <div style={{ position: "absolute", left: 210, top: 70, width: 1500, height: 610, display: "grid", gridTemplateColumns: "repeat(5, 1fr)", gridTemplateRows: "1fr 1fr", gap: 18 }}>
        {GRID.map((name, index) => {
          const hidden = HIDDEN.has(name);
          const locked = hidden && frame >= lock;
          return (
            <div key={name} style={{ position: "relative", overflow: "hidden", borderRadius: 16, transform: `scale(${pop(frame - index * 0.6, 8) * (locked ? 1 + 0.12 * decay(frame - lock, 8) : 1)})`, border: locked ? `6px solid ${COLOR.yellow}` : "6px solid transparent" }}>
              <Img src={photo(name)} style={{ width: "100%", height: "100%", objectFit: "cover", display: "block", filter: locked ? "blur(22px) brightness(.6)" : "none", transform: "scale(1.15)" }} />
              {locked && <Padlock />}
            </div>
          );
        })}
        {frame < lock && <div style={{ position: "absolute", left: `${line}%`, top: -20, bottom: -20, width: 8, background: COLOR.yellow, borderRadius: 4, boxShadow: `0 0 60px 18px ${COLOR.yellow}` }} />}
      </div>
      <Slam at={0} until={48} size={135} y={300} tilt={0}>Private photos?</Slam>
      <Slam at={0} until={48} size={76} y={415} tilt={0} color={COLOR.yellow}>Your Mac looks for them first</Slam>
      <Slam at={48} size={135} y={300} tilt={0}>You check the list</Slam>
      <Slam at={48} size={76} y={415} tilt={0} color={COLOR.yellow}>before anything is sent to the AI</Slam>
    </AbsoluteFill>
  );
}

function Padlock() {
  return (
    <svg viewBox="0 0 100 110" style={{ position: "absolute", left: "50%", top: "50%", width: 120, transform: "translate(-50%, -50%)" }}>
      <path d="M28 50V32a22 22 0 0 1 44 0v18" fill="none" stroke="#fff" strokeWidth="11" />
      <rect x="14" y="48" width="72" height="54" rx="12" fill={COLOR.yellow} />
      <circle cx="50" cy="75" r="8" fill="#000" />
    </svg>
  );
}

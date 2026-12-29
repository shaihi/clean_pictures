import React from "react";
import { AbsoluteFill, interpolate, random, useCurrentFrame, useVideoConfig } from "remotion";
import { AppIcon } from "./Logo.jsx";
import { Burst, COLOR, Print, Slam, clamp } from "./parts.jsx";
import { beat, decay, frameOf, scenes, timeline, within } from "./time.js";

// The photos worth keeping rush past behind the name.
const KEPT = ["dog", "lovebirds", "sunset-1", "kittens", "lake", "rose", "fireworks-1", "rabbit", "mountains", "latte", "horse-1", "shore", "rainbow-1", "strawberries", "castle", "sphynx-3"];

export function Finale() {
  const frame = useCurrentFrame();
  const { durationInFrames } = useVideoConfig();
  const [last] = within("finale", timeline.lastChord);
  const pulse = beat(frame + frameOf(scenes.finale));
  const speed = frame < last ? frame * 1.6 : last * 1.6 + (frame - last) * 0.35;
  return (
    <AbsoluteFill style={{ opacity: interpolate(frame, [durationInFrames - 22, durationInFrames - 4], [1, 0], clamp) }}>
      {KEPT.map((name, index) => {
        const depth = ((index / KEPT.length) * 100 + speed) % 100;
        const near = depth / 100;
        const angle = index * 2.4 + random(`end${index}`) * 0.5;
        const far = 380 + near ** 2.2 * 1900;
        return <Print key={name} name={name} width={520} height={370} x={Math.cos(angle) * far * 1.15} y={Math.sin(angle) * far * 0.7} turn={(random(`t${index}`) - 0.5) * 30} scale={0.12 + near ** 2 * 1.5} style={{ opacity: Math.min(1, near * 4) * 0.85, zIndex: Math.round(depth) }} />;
      })}
      <div style={{ position: "absolute", inset: 0, zIndex: 200 }}>
        <AbsoluteFill style={{ background: "radial-gradient(62% 62% at 50% 50%, #08080df2 35%, #08080d99 70%, transparent)" }} />
        <Burst at={0} color={COLOR.pink} count={40} reach={1200} />
        <Burst at={last} color={COLOR.yellow} count={40} reach={1200} />
        <AppIcon size={300} y={-300} scale={1 + decay(frame, 7) + pulse * 0.07 + 0.2 * decay(frame - last, 10)} />
        <Slam at={0} size={230} y={-35} tilt={0} style={{ letterSpacing: -2 }}>Clean Pictures</Slam>
        <Slam at={24} size={96} y={125} tilt={0} color={COLOR.yellow}>Free and open source</Slam>
        <Slam at={48} size={62} y={222} tilt={0} style={{ textTransform: "none", letterSpacing: 0 }}>Runs on your own Claude, ChatGPT or Google account</Slam>
        <Slam at={last} size={84} y={360} tilt={0} style={{ textTransform: "none", letterSpacing: 0, background: "#fff", color: "#111", padding: "14px 46px", borderRadius: 24, textShadow: "none" }}>github.com/shaihi/clean_pictures</Slam>
        <Slam at={last + 12} size={42} y={468} tilt={0} style={{ textTransform: "none", letterSpacing: 0, opacity: 0.8 }}>For macOS 15 or later</Slam>
      </div>
    </AbsoluteFill>
  );
}

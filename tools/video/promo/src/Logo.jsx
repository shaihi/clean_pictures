import React from "react";
import { AbsoluteFill, Img, random, staticFile, useCurrentFrame } from "remotion";
import { Burst, COLOR, Print, Slam, ease } from "./parts.jsx";
import { beat, decay, frameOf, scenes } from "./time.js";

const FLYING = ["dog-dark", "sunset-2", "pizza-2", "blurry-1", "coffee-2", "receipt", "blurry-3", "cake-2", "dog-moved", "floor", "latte", "fireworks-3", "screenshot", "horse-2", "palms-1", "sunset-3", "bridge-2", "blurry-2"];

/** The drop: the pile blows apart and the app stands there. */
export function Logo() {
  const frame = useCurrentFrame();
  const pulse = beat(frame + frameOf(scenes.logo));
  return (
    <AbsoluteFill>
      {FLYING.map((name, index) => {
        const angle = (index / FLYING.length) * Math.PI * 2 + random(`fly${index}`);
        const far = ease(frame, 40) * (720 + random(`far${index}`) * 420) + frame * 4.5;
        return <Print key={name} name={name} width={460} height={340} x={Math.cos(angle) * far} y={Math.sin(angle) * far * 0.72} turn={frame * (random(`spin${index}`) - 0.5) * 22} scale={0.5 + ease(frame, 30) * 0.8} />;
      })}
      <Burst at={0} color={COLOR.orange} count={40} reach={1200} />
      <AppIcon size={400} y={-190} scale={1 + 1.8 * decay(frame, 7) + pulse * 0.06} />
      <Slam at={0} size={250} y={150} tilt={0} style={{ letterSpacing: -2 }}>Clean Pictures</Slam>
      <Slam at={48} size={92} y={330} tilt={0} color={COLOR.yellow}>AI cleans up your Apple Photos</Slam>
    </AbsoluteFill>
  );
}

export function AppIcon({ size, y = 0, scale = 1 }) {
  return (
    <AbsoluteFill style={{ alignItems: "center", justifyContent: "center" }}>
      <Img src={staticFile("icon.png")} style={{ width: size, height: size, transform: `translateY(${y}px) scale(${scale})`, filter: `drop-shadow(0 20px 70px ${COLOR.pink})` }} />
    </AbsoluteFill>
  );
}
